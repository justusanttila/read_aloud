import 'dart:math';
import 'dart:typed_data';

import 'frames.dart';
import 'speech_engine.dart';

/// A word with a vowel written long at the end of what is said in one breath,
/// as in "Nooooo!" and "Oh, pleeease...". One the sentence runs on after, as
/// in "soooo good", can't be told from its neighbours in the audio.
final _held = RegExp(
  r'(?<!\p{L})(\p{L}*?)(([aeiou])\3{2,})(\p{L}*)'
  '["”’\'»)]*\\s*(?:\$|(?:[.!?,;:…~〜～—―]|--)[\\s.!?,;:…~〜～—―-]*["”’\'»)]*)',
  caseSensitive: false,
  unicode: true,
);

/// "Mmmm" and "Hmmm", which are held like a vowel.
final _hum = RegExp(
  r'(?<![\p{L}-])[hn]?([mn])\1{2,}h?'
  '(["”’\'»)]*\\s*(?:\$|(?:[.!?,;:…~〜～—―]|--)[\\s.!?,;:…~〜～—―-]*["”’\'»)]*))',
  caseSensitive: false,
  unicode: true,
);
final _breath = RegExp('(?:[.!?,;:…—―]|--)["”’\'»)]*\\s+|[…—―]|--');
final _vowels = RegExp('[aeiouy]+', caseSensitive: false);
final _vowelsFirst = RegExp('^[aeiou]+', caseSensitive: false);
final _silentE = RegExp('[^aeiou]e\$', caseSensitive: false);

/// How much longer a vowel written with three letters is held, what each
/// letter more adds, and the most of it, in seconds.
const _hold = 0.25;
const _holdPerLetter = 0.1;
const _longestHold = 0.75;

/// The rest after a part that was read by itself, in seconds. Longer ones are
/// made where the marks in the text are known.
const _rest = 0.25;

/// Some text to be read in one go. In its last word a vowel or a hum is
/// written with [letters] letters, 0 for none, and [after] more vowels follow
/// that one.
typedef HeldPart = ({String text, int letters, int after});

/// [text] cut around what ends in a vowel written long, which is written there
/// as the model knows the word. For a voice that [readsSounds] only the words
/// are, and not "Mmmm" and "Kyaaaa", which it says well as they stand.
List<HeldPart> heldParts(String text, {bool readsSounds = false}) {
  final parts = <HeldPart>[];
  var from = 0;
  void add(int to) {
    final before = text.substring(from, to);
    if (before.trim().isNotEmpty) {
      parts.add((text: before, letters: 0, after: 0));
    }
  }

  final found = [
    for (final match in _held.allMatches(text))
      if (!readsSounds || !_isCry(match)) match,
    if (!readsSounds) ..._hum.allMatches(text),
  ]..sort((a, b) => a.start.compareTo(b.start));
  for (final match in found) {
    final breath = _breath
        .allMatches(text.substring(from, match.start))
        .lastOrNull;
    final start = from + (breath?.end ?? 0);
    add(start);
    if (match.pattern == _hum) {
      parts.add((
        text: '${text.substring(start, match.start)}Hm${match[2]}',
        letters: RegExp(
          '[mn]',
          caseSensitive: false,
        ).allMatches(match[0]!).length,
        after: 0,
      ));
      from = match.end;
      continue;
    }
    var written = match[2]!;
    var rest = match[4]!;
    if (match[3]!.toLowerCase() == 'a') {
      // "Kyah" came out as "car", while "Gwah" and "Ah" are clear.
      final isCry = _isCry(match);
      final ends = rest.isEmpty || rest.toLowerCase() == 'h';
      written = written[0];
      if (ends) rest = isCry ? '' : 'h';
    }
    final after = match[4]!.replaceFirst(_vowelsFirst, '');
    parts.add((
      text:
          '${text.substring(start, match.start)}${match[1]}$written$rest'
          '${match[0]!.substring((match[1]! + match[2]! + match[4]!).length)}',
      letters: match[2]!.length,
      after:
          _vowels.allMatches(after).length - (_silentE.hasMatch(after) ? 1 : 0),
    ));
    from = match.end;
  }
  add(text.length);
  return parts;
}

/// "Kyaaaa", and not "Yeees" or "Gwaaah".
bool _isCry(RegExpMatch match) =>
    match[1]!.toLowerCase().endsWith('y') && match[3]!.toLowerCase() == 'a';

/// Has [speak] read [text], and holds the vowels that are written long. The
/// models say such a word as another one, or no longer than usual.
Future<SpeechAudio?> speakHeld(
  String text,
  Future<SpeechAudio?> Function(String part) speak, {
  bool readsSounds = false,
}) async {
  final parts = heldParts(text, readsSounds: readsSounds);
  if (parts.every((part) => part.letters == 0)) return speak(text);
  final made = <SpeechAudio>[];
  for (final part in parts) {
    final audio = await speak(part.text);
    if (audio == null) continue;
    final spoken = withoutSilence(audio);
    made.add(
      part.letters == 0
          ? spoken
          : hold(spoken, letters: part.letters, after: part.after),
    );
  }
  if (made.isEmpty) return null;
  final rate = made.first.sampleRate;
  final rest = (_rest * rate).round();
  final samples = Float32List(
    made.fold(-rest, (length, audio) => length + audio.samples.length + rest),
  );
  var at = 0;
  for (final audio in made) {
    samples.setAll(at, audio.samples);
    at += audio.samples.length + rest;
  }
  return SpeechAudio(samples, rate);
}

/// Holds the last vowel in [audio], or the one [after] vowels before it, for
/// as long as one written with that many [letters]. The voice falls and fades
/// as it did, only slower.
///
/// The vowel is built anew from its own waves, one at a time, each between
/// the two of the voice that belong there. Repeating whole pieces of it is
/// heard as a stutter.
SpeechAudio hold(SpeechAudio audio, {required int letters, int after = 0}) {
  final samples = audio.samples;
  final rate = audio.sampleRate;
  final frame = rate ~/ 100;
  final levels = _voiced(samples, frame);
  final peaks = _peaks(levels);
  if (peaks.isEmpty) return audio;
  final peak = peaks[max(0, peaks.length - 1 - after)];

  bool isVowel(int at) => levels[at] > levels[peak] / 2;
  var first = peak;
  var last = peak;
  while (first > 0 && isVowel(first - 1)) {
    first--;
  }
  while (last + 1 < levels.length && isVowel(last + 1)) {
    last++;
  }
  final waves = _wavesIn(
    samples,
    rate,
    from: first * frame,
    to: (last + 1) * frame,
    middle: peak * frame + frame ~/ 2,
  );
  // Nothing in it sounds like a voice.
  if (waves.length < 4) return audio;
  final seconds = min(_hold + _holdPerLetter * (letters - 3), _longestHold);
  return SpeechAudio(
    _drawnOut(samples, rate, waves, (seconds * rate).round()),
    rate,
  );
}

/// Where each wave of the voice is between [from] and [to] in [samples],
/// found one after another from the [middle].
List<int> _wavesIn(
  Float32List samples,
  int rate, {
  required int from,
  required int to,
  required int middle,
}) {
  final usual = _waveLength(samples, rate, middle);
  if (usual == null) return const [];
  var start = max(0, middle - usual ~/ 2);
  for (var at = start; at < min(samples.length, start + usual); at++) {
    if (samples[at].abs() > samples[start].abs()) start = at;
  }

  Iterable<int> towards(int direction) sync* {
    var at = start;
    var length = usual;
    while (true) {
      var best = 0.0;
      int? found;
      for (var next = length * 17 ~/ 20; next <= length * 6 ~/ 5; next++) {
        final alike = _likeness(samples, at, at + direction * next, length);
        if (alike > best) {
          best = alike;
          found = next;
        }
      }
      if (found == null || best < 0.6) return;
      at += direction * found;
      if (at < from || at > to) return;
      yield at;
      // A voice doesn't leave its pitch that far within a vowel.
      length = ((length + found) ~/ 2).clamp(usual * 3 ~/ 4, usual * 3 ~/ 2);
    }
  }

  return [...towards(-1).toList().reversed, start, ...towards(1)];
}

/// How many samples one wave of the voice takes around [at], or null where
/// there is no voice.
int? _waveLength(Float32List samples, int rate, int at) {
  final shortest = rate ~/ 400;
  final likeness = [
    for (var length = shortest; length <= rate ~/ 60; length++)
      _likeness(samples, at - length ~/ 2, at + length - length ~/ 2, 600),
  ];
  final best = likeness.reduce(max);
  if (best < 0.5) return null;
  // Two waves are as much like the next two as one is like the next.
  for (var i = 1; i + 1 < likeness.length; i++) {
    if (likeness[i] > best - 0.08 &&
        likeness[i] >= likeness[i - 1] &&
        likeness[i] >= likeness[i + 1]) {
      return shortest + i;
    }
  }
  return shortest + likeness.indexOf(best);
}

/// How alike [samples] are within [reach] of [one] and of [other], at most 1.
double _likeness(Float32List samples, int one, int other, int reach) {
  if (min(one, other) < reach || max(one, other) + reach > samples.length) {
    return 0;
  }
  var both = 0.0;
  var first = 0.0;
  var second = 0.0;
  for (var i = -reach; i < reach; i++) {
    final a = samples[one + i];
    final b = samples[other + i];
    both += a * b;
    first += a * a;
    second += b * b;
  }
  return both / sqrt(first * second + 1e-9);
}

/// [samples] with what is from the first of [waves] to the last made to take
/// about [more] samples more.
Float32List _drawnOut(
  Float32List samples,
  int rate,
  List<int> waves,
  int more,
) {
  final start = waves.first;
  final length = waves.last - start;
  final pace = length / (length + more);
  // The same chances every time, so a sentence always sounds the same.
  final chance = Random(1);

  // Where each new wave goes, and which of the old ones it is made from: a
  // place between the one with that number and the next.
  final places = <(int, double)>[(start, 0)];
  var at = start.toDouble();
  var drift = 0.0;
  var old = 0;
  while (true) {
    // No voice keeps its pitch exactly.
    drift = drift * 0.9 + (chance.nextDouble() - 0.5) * 0.008;
    at += (waves[old + 1] - waves[old]) * (1 + drift);
    final from = start + (at - start) * pace;
    while (old + 2 < waves.length && waves[old + 1] <= from) {
      old++;
    }
    if (from >= waves.last) break;
    final share = (from - waves[old]) / (waves[old + 1] - waves[old]);
    places.add((at.round(), old + share));
  }
  places.add((at.round(), waves.length - 1));

  final longer = places.last.$1 - waves.last;
  final result = Float32List(samples.length + longer)
    ..setRange(0, start, samples)
    ..setRange(places.last.$1, samples.length + longer, samples, waves.last);
  final deep = _muffled(samples, rate, start, waves.last);
  double low(int at) => at >= 0 && at < deep.length ? deep[at] : 0;
  double high(int at) =>
      at >= 0 && at < samples.length ? samples[at] - deep[at] : 0;

  for (final (i, (place, source)) in places.indexed) {
    final one = min(source.floor(), waves.length - 2);
    final share = source - one;
    // The breath in a voice is never the same twice, and would whistle if it
    // came back with each wave. It is taken from any wave close by.
    final isEdge = i == 0 || i == places.length - 1;
    final breath = isEdge
        ? waves[source.round()]
        : waves[(one + chance.nextInt(5) - 2).clamp(0, waves.length - 1)];
    void add(int offset, int reach) {
      final fade = 0.5 + 0.5 * cos(pi * offset.abs() / reach);
      result[place + offset] +=
          fade *
          ((1 - share) * low(waves[one] + offset) +
              share * low(waves[one + 1] + offset) +
              high(breath + offset));
    }

    if (i > 0) {
      final reach = place - places[i - 1].$1;
      for (var offset = -reach; offset < 0; offset++) {
        add(offset, reach);
      }
    }
    if (i + 1 < places.length) {
      final reach = places[i + 1].$1 - place;
      for (var offset = 0; offset < reach; offset++) {
        add(offset, reach);
      }
    }
  }
  return result;
}

/// [samples] without what is above about 3 kHz, where a voice is more breath
/// than tone. Only right around [from] to [to].
Float32List _muffled(Float32List samples, int rate, int from, int to) {
  const reach = 12;
  final weights = [
    for (var i = -reach; i <= reach; i++)
      (i == 0
              ? 1.0
              : sin(2 * pi * 3000 * i / rate) / (2 * pi * 3000 * i / rate)) *
          (0.5 + 0.5 * cos(pi * i / (reach + 1))),
  ];
  final total = weights.reduce((a, b) => a + b);
  final result = Float32List(samples.length);
  final margin = rate ~/ 25;
  for (
    var at = max(reach, from - margin);
    at < min(samples.length - reach, to + margin);
    at++
  ) {
    var sum = 0.0;
    for (var i = -reach; i <= reach; i++) {
      sum += samples[at + i] * weights[i + reach];
    }
    result[at] = sum / total;
  }
  return result;
}

/// How loud each [frame] of [samples] is, 0 for a hiss such as an "s".
List<double> _voiced(Float32List samples, int frame) {
  final levels = <double>[];
  for (var at = 0; at + frame <= samples.length; at += frame) {
    var sum = 0.0;
    var hisses = false;
    // With its neighbours, as a low voice has hardly one wave in a frame.
    for (var part = at - frame; part <= at + frame; part += frame) {
      if (part < 0 || part + frame > samples.length) continue;
      var turns = 0;
      for (var i = part; i < part + frame; i++) {
        sum += samples[i] * samples[i];
        if (i > part && samples[i] >= 0 != samples[i - 1] >= 0) turns++;
      }
      hisses = hisses || turns > frame / 5;
    }
    levels.add(hisses ? 0 : sqrt(sum / (3 * frame)));
  }
  return levels;
}

/// The loudest places of [levels], one for each time it swells.
List<int> _peaks(List<double> levels) {
  final loudest = levels.fold(0.0, max);
  final peaks = <int>[];
  var top = 0;
  var bottom = 0;
  var rises = true;
  void found() {
    if (levels[top] > loudest / 5) peaks.add(top);
  }

  for (var at = 0; at < levels.length; at++) {
    if (rises) {
      if (levels[at] > levels[top]) top = at;
      if (levels[at] < levels[top] * 0.6) {
        found();
        rises = false;
        bottom = at;
      }
    } else {
      if (levels[at] < levels[bottom]) bottom = at;
      if (levels[at] > levels[bottom] * 1.7 && levels[at] > loudest / 10) {
        rises = true;
        top = at;
      }
    }
  }
  if (rises && levels.isNotEmpty) found();
  return peaks;
}
