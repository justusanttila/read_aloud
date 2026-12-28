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
final _breath = RegExp('(?:[.!?,;:…—―]|--)["”’\'»)]*\\s+|[…—―]|--');
final _vowels = RegExp('[aeiouy]+', caseSensitive: false);
final _vowelsFirst = RegExp('^[aeiou]+', caseSensitive: false);
final _silentE = RegExp('[^aeiou]e\$', caseSensitive: false);

/// How much longer a vowel written with three letters is held, what each
/// letter more adds, and the most of it, in seconds.
const _hold = 0.3;
const _holdPerLetter = 0.1;
const _longestHold = 0.9;

/// The rest after a part that was read by itself, in seconds. Longer ones are
/// made where the marks in the text are known.
const _rest = 0.25;

/// Some text to be read in one go. In its last word a vowel is written with
/// [letters] letters, 0 for none, and [after] more vowels follow that one.
typedef HeldPart = ({String text, int letters, int after});

/// [text] cut around what ends in a vowel written long, which is written there
/// as the model knows the word.
List<HeldPart> heldParts(String text) {
  final parts = <HeldPart>[];
  var from = 0;
  void add(int to) {
    final before = text.substring(from, to);
    if (before.trim().isNotEmpty) {
      parts.add((text: before, letters: 0, after: 0));
    }
  }

  for (final match in _held.allMatches(text)) {
    final breath = _breath
        .allMatches(text.substring(from, match.start))
        .lastOrNull;
    final start = from + (breath?.end ?? 0);
    add(start);
    var written = match[2]!;
    var rest = match[4]!;
    if (match[3]!.toLowerCase() == 'a') {
      // "Kyah" came out as "car", while "Gwah" and "Ah" are clear.
      final isCry = match[1]!.toLowerCase().endsWith('y');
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

/// Has [speak] read [text], and holds the vowels that are written long. The
/// models say such a word as another one, or no longer than usual.
Future<SpeechAudio?> speakHeld(
  String text,
  Future<SpeechAudio?> Function(String part) speak,
) async {
  final parts = heldParts(text);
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
  final start = first * frame;
  final length = (last + 1 - first) * frame;
  final seconds = min(_hold + _holdPerLetter * (letters - 3), _longestHold);
  final more = (seconds * rate).round();
  return SpeechAudio(
    lasting(
      samples,
      samples.length + more,
      rate,
      sourceOf: (to) => to < start
          ? to
          : to < start + length + more
          ? start + (to - start) * length ~/ (length + more)
          : to - more,
    ),
    rate,
  );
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
