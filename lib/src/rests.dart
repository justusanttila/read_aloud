import 'dart:math';
import 'dart:typed_data';

import 'english/plain_text.dart';
import 'english/sentences.dart';
import 'speech_engine.dart';

/// How long the voice rests at a mark, in seconds. The models rest about as
/// long at a comma as at a full stop or an ellipsis, so the longer ones are
/// made here.
enum Rest {
  comma(0),
  colon(0.32),
  dash(0.38),
  sentence(0.42),

  /// A wide gap between words, as in "Day 3    Noon    The gate".
  gap(0.42),

  /// An ellipsis the sentence goes on after.
  hesitation(0.5),
  ellipsis(0.7);

  const Rest(this.seconds);

  final double seconds;
}

/// What a line break adds to the rest at the mark before it.
const _paragraph = 0.25;

/// The rest between two parts of one sentence cut to fit the model.
const _cut = 0.2;

final _marks = RegExp(
  '(?<dots>\\.{2,}|…+)|(?<dash>[—―]|--|(?<=\\s)[–-](?=\\s))|(?<end>[.!?。！？]+)|(?<colon>[;:])|,',
);

/// Several spaces between two words of a line, or a wide one. After a mark
/// they only set apart what the mark already does.
final _gap = RegExp(
  '(?<=[\\p{L}\\p{N}][”"’\'»)\\]」』]*)'
  '(?:[^\\S\\r\\n]*[\\t\u2002\u2003\u3000][^\\S\\r\\n]*|[^\\S\\r\\n]{2,})'
  '(?=[“"‘\'«(\\[「『]*[\\p{L}\\p{N}])',
  unicode: true,
);
final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _closing = RegExp('[”"’\'»)\\]」』]*');
final _lowercase = RegExp(r'^[^\S\r\n]*\p{Ll}', unicode: true);

/// The marks in [text] and where each ends. One inside a word or a number,
/// or after an abbreviation, is none.
List<(int, Rest)> restsIn(String text) {
  final ends = {for (final sentence in splitSentences(text)) sentence.end};
  final rests = <(int, Rest)>[];
  for (final match in _marks.allMatches(text)) {
    final at = _closing.matchAsPrefix(text, match.end)!.end;
    final isDash = match.namedGroup('dash') != null;
    if (!isDash && at < text.length && text[at].trim().isNotEmpty) {
      if (match.namedGroup('dots') == null) continue;
    }
    final goesOn = _lowercase.hasMatch(text.substring(at));
    final Rest rest;
    if (match.namedGroup('dots') != null) {
      rest = goesOn ? Rest.hesitation : Rest.ellipsis;
    } else if (isDash) {
      rest = Rest.dash;
    } else if (match.namedGroup('end') case final mark?) {
      if (ends.contains(at)) {
        rest = Rest.sentence;
      } else if (mark.startsWith('.')) {
        continue;
      } else {
        // "What?" he asked.
        rest = Rest.comma;
      }
    } else {
      rest = match.namedGroup('colon') != null ? Rest.colon : Rest.comma;
    }
    rests.add((at, rest));
  }
  return rests;
}

/// Cuts the sentence at [sentence] at each wide gap in it. The models read a
/// gap like any other space, and don't always rest at a comma put there.
List<TextSentence> cutAtGaps(String text, TextSentence sentence) {
  final pieces = <TextSentence>[];
  var start = sentence.start;
  for (final gap in _gap.allMatches(sentence.of(text))) {
    pieces.add(TextSentence(start, sentence.start + gap.start));
    start = sentence.start + gap.end;
  }
  return [
    ...pieces,
    TextSentence(start, sentence.end, endsParagraph: sentence.endsParagraph),
  ];
}

/// Cuts the sentence at [sentence] after each ellipsis, dash, semicolon and
/// colon in it. The models run straight through many of them. Where they do
/// rest they clip the word before and hurry on, and silence put there sounds
/// like an abrupt stop; read by itself, the part ends as speech does.
List<TextSentence> cutAtPauses(String text, TextSentence sentence) {
  final pieces = <TextSentence>[];
  var start = sentence.start;
  for (final (at, rest) in restsIn(sentence.of(text))) {
    final end = sentence.start + at;
    if (end == sentence.end) break;
    if (rest == Rest.comma || rest == Rest.sentence) continue;
    // One before the first word has nothing to rest after.
    if (!_word.hasMatch(text.substring(start, end))) continue;
    pieces.add(TextSentence(start, end));
    start = end + (text.length - end - text.substring(end).trimLeft().length);
  }
  return [
    ...pieces,
    TextSentence(start, sentence.end, endsParagraph: sentence.endsParagraph),
  ];
}

final _lastDash = RegExp(r'\s*(?:[—―]|--|\s[–-])$');

/// [part] of a sentence with a comma for the dash it was cut at, so that the
/// voice stays up for what follows. It would break off at a dash.
String withoutLastDash(String part) => part.replaceFirst(_lastDash, ',');

/// How long the voice rests after [piece] of [text], which was read in one
/// go, in seconds.
double restAfter(
  String text,
  TextSentence piece, {
  required bool endsSentence,
}) {
  final last = restsIn(piece.of(text)).lastOrNull;
  var mark = last != null && last.$1 == piece.end - piece.start
      ? last.$2
      : null;
  if (mark == Rest.ellipsis && _lowercase.hasMatch(text.substring(piece.end))) {
    mark = Rest.hesitation;
  }
  // "Yes!" they shouted.
  if (!endsSentence && mark == Rest.sentence) mark = Rest.comma;
  final seconds = mark?.seconds ?? 0;
  if (_gap.matchAsPrefix(text, piece.end) != null) return Rest.gap.seconds;
  if (!endsSentence) return max(seconds, _cut);
  final rest = max(seconds, Rest.sentence.seconds);
  return piece.endsParagraph ? rest + _paragraph : rest;
}

/// Lengthens the rests inside [audio], which reads [text], to what the marks
/// there ask for, times [scale]. Rests are never shortened.
///
/// The models don't say when they read what, so each mark is matched to the
/// silence nearest to where it should come. A mark the voice ran straight
/// through is left as it is.
SpeechAudio stretchRests(SpeechAudio audio, String text, {double scale = 1}) {
  final marks = [
    for (final mark in restsIn(text))
      if (mark.$1 < text.length) mark,
  ];
  if (marks.every((mark) => mark.$2 == Rest.comma)) return audio;
  final rate = audio.sampleRate;
  final total = audio.samples.length;
  final silences = _silences(audio);
  // Counted in what is said: "130" takes as long as its three words.
  final length = plainText(text).length;

  final added = <(int, int)>[];
  var place = 0;
  var heard = 0;
  var next = 0;
  for (final (at, rest) in marks) {
    final said = plainText(text.substring(0, at)).length;
    // Counted from the last mark that was found, so that a word read slowly
    // doesn't put off all that follow.
    final pace = (total - heard) / max(1, length - place);
    final expected = heard + (said - place) * pace;
    final reach = 0.35 * rate + 0.3 * (expected - heard);
    int? best;
    var bestCost = double.infinity;
    for (var i = next; i < silences.length; i++) {
      final (:start, :end, middle: _) = silences[i];
      final off = ((start + end) / 2 - expected).abs();
      if (off > reach) continue;
      final cost = off - 2 * (end - start);
      if (cost < bestCost) {
        bestCost = cost;
        best = i;
      }
    }
    if (best == null) continue;
    final (:start, :end, :middle) = silences[best];
    final missing = (rest.seconds * scale * rate).round() - (end - start);
    if (missing > 0) added.add((middle, missing));
    place = said;
    heard = end;
    next = best + 1;
  }
  if (added.isEmpty) return audio;

  final samples = Float32List(
    added.fold(total, (length, rest) => length + rest.$2),
  );
  var from = 0;
  var to = 0;
  for (final (at, length) in [...added, (total, 0)]) {
    samples.setRange(to, to + at - from, audio.samples, from);
    to += at - from + length;
    from = at;
  }
  return SpeechAudio(samples, rate);
}

/// Cuts [audio], which reads the passage of [text] from [start] on, where the
/// sentences that end at [ends] do: in the middle of the silence nearest to
/// where each should come. Played on, the parts sound as they did before.
List<SpeechAudio> cutAtSentences(
  SpeechAudio audio,
  String text,
  int start,
  List<int> ends,
) {
  final samples = audio.samples;
  final silences = _silences(audio);
  int saidTo(int end) => plainText(text.substring(start, end)).length;
  final length = max(1, saidTo(ends.last));
  final parts = <SpeechAudio>[];
  var from = 0;
  var next = 0;
  var said = 0;
  for (final end in ends.take(ends.length - 1)) {
    final now = saidTo(end);
    // Counted from the last one, so that a sentence read slowly doesn't put
    // off those that follow.
    final expected =
        from + (samples.length - from) * (now - said) / max(1, length - said);
    final reach = 0.35 * audio.sampleRate + 0.3 * (expected - from);
    var best = expected.round();
    var bestCost = double.infinity;
    for (var i = next; i < silences.length; i++) {
      final (:start, :end, :middle) = silences[i];
      final off = (middle - expected).abs();
      final cost = off - 2 * (end - start);
      if (off > reach || cost >= bestCost) continue;
      (best, bestCost, next) = (middle, cost, i + 1);
    }
    best = best.clamp(from, samples.length);
    parts.add(
      SpeechAudio(
        Float32List.sublistView(samples, from, best),
        audio.sampleRate,
      ),
    );
    (from, said) = (best, now);
  }
  return [
    ...parts,
    SpeechAudio(Float32List.sublistView(samples, from), audio.sampleRate),
  ];
}

/// How long nothing at all is heard at a rest, in hundredths of a second. A
/// word has quiet moments too: the lips are shut for up to a tenth of a
/// second before a "p", and a soft "th" is hardly louder than a breath. A
/// rest put there would break the word in two.
const _silentFrames = 12;

/// The stretches inside [audio] where the voice rests, as sample positions,
/// with the middle of the silence in each.
List<({int start, int end, int middle})> _silences(SpeechAudio audio) {
  final samples = audio.samples;
  final frame = audio.sampleRate ~/ 100;
  final levels = [
    for (var at = 0; at + frame <= samples.length; at += frame)
      _loudest(samples, at, at + frame),
  ];
  final loudest = levels.fold(0.0, max);
  final silences = <({int start, int end, int middle})>[];
  for (var i = 0; i < levels.length; i++) {
    if (levels[i] >= loudest * 0.04) continue;
    final start = i;
    // The longest silence in it.
    var (from, to) = (i, i);
    var since = i;
    for (; i < levels.length && levels[i] < loudest * 0.04; i++) {
      if (levels[i] >= loudest * 0.01) {
        since = i + 1;
      } else if (i + 1 - since > to - from) {
        (from, to) = (since, i + 1);
      }
    }
    if (start == 0 || i == levels.length || to - from < _silentFrames) continue;
    silences.add((
      start: start * frame,
      end: i * frame,
      middle: (from + to) * frame ~/ 2,
    ));
  }
  return silences;
}

double _loudest(Float32List samples, int from, int to) {
  var loudest = 0.0;
  for (var i = from; i < to; i++) {
    loudest = max(loudest, samples[i].abs());
  }
  return loudest;
}
