import 'dart:math';
import 'dart:typed_data';

import 'speech_engine.dart';

/// Something several people say at once, by its place in the text.
class CrowdLine {
  const CrowdLine(this.start, this.end, this.voices, {this.note});

  final int start;
  final int end;

  /// How many voices say it: two in ""these"", three in """these""" and in
  /// any taller stack.
  final int voices;

  /// Where "(4 people)" beside the line or in it says how many they are.
  /// It isn't read: the voices tell.
  final ({int start, int end})? note;
}

const _mostVoices = 3;

/// Quotes in a row, with or without spaces between them.
final _stack = RegExp('[“”"«»「」『』](?:[^\\S\\r\\n]*[“”"«»「」『』])*');
final _space = RegExp(r'\s+');

const _counts = {
  'two': 2, 'both': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, //
  'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
  'several': 3, 'multiple': 3, 'many': 3, 'all': 3,
};

/// "(4)", "(x4)", "(4 people)", "(four voices in unison)" and the like.
/// Anything else in brackets is a part of the story.
final _note = () {
  final count = '(?<count>\\d{1,3}|${_counts.keys.join('|')})';
  const who =
      '(?:people|persons|speakers|voices|men|women|boys|girls|children)';
  const how = '(?:in unison|at once|together|simultaneously|at the same time)';
  return RegExp(
    '[(（]\\s*(?:'
    '[x×]?\\s*$count\\s*[x×]?'
    '|(?:(?:spoken|said) by |by |all )?${count.replaceAll('count', 'people')}'
    '\\s+(?:different )?$who(?: (?:speaking|talking|shouting))?(?: $how)?'
    '|(?:all )?(?<how>$how)'
    ')\\s*[)）]',
    caseSensitive: false,
  );
}();

/// How many people [note] tells of.
int _countIn(RegExpMatch note) {
  final count = note.namedGroup('count') ?? note.namedGroup('people');
  if (count == null) return _mostVoices;
  return int.tryParse(count) ?? _counts[count.toLowerCase()]!;
}

/// What several people say at once in [text]. Novels put """stacked
/// quotes""" around it, or usual ones with "(4 people)" beside them. A stack
/// that isn't closed by another in the same paragraph is a slip of the pen,
/// and none.
List<CrowdLine> crowdLinesIn(String text) {
  final lines = <CrowdLine>[];
  for (final paragraph in RegExp(r'[^\r\n]+').allMatches(text)) {
    final line = paragraph[0]!;
    final notes = [
      for (final note in _note.allMatches(line))
        if (_countIn(note) > 1) note,
    ];
    bool isText(int at) =>
        at >= 0 && at < line.length && line[at].trim().isNotEmpty;
    bool onlySpace(int from, int to) =>
        from <= to && line.substring(from, to).trim().isEmpty;
    ({int start, int inside, int quotes})? open;
    void closes(int start, int end, int quotes) {
      final opened = open;
      open = null;
      if (opened == null) return;
      // One that stands before the next line is told of there only when this
      // one has none.
      final note = notes
          .where(
            (note) =>
                onlySpace(note.end, start) && note.start >= opened.inside ||
                onlySpace(end, note.start) ||
                onlySpace(note.end, opened.start),
          )
          .firstOrNull;
      if (note == null && (opened.quotes < 2 || quotes < 2)) return;
      notes.remove(note);
      lines.add(
        CrowdLine(
          paragraph.start + opened.start,
          paragraph.start + end,
          min(
            note == null ? max(opened.quotes, quotes) : _countIn(note),
            _mostVoices,
          ),
          note: note == null
              ? null
              : (
                  start: paragraph.start + note.start,
                  end: paragraph.start + note.end,
                ),
        ),
      );
    }

    for (final match in _stack.allMatches(line)) {
      final stack = match[0]!;
      final quotes = stack.replaceAll(_space, '').length;
      void opens(int start, int quotes) =>
          open = (start: start, inside: match.end, quotes: quotes);
      final before =
          isText(match.start - 1) &&
          (open != null || !notes.any((note) => note.end == match.start));
      final after =
          isText(match.end) && !notes.any((note) => note.start == match.end);
      if (before && after) {
        // Between two speakers the first ones close and the rest open.
        final gap = _space.firstMatch(stack);
        if (gap == null) continue;
        closes(match.start, match.start + gap.start, gap.start);
        opens(match.start + gap.end, quotes - gap.start);
      } else if (after) {
        opens(match.start, quotes);
      } else if (before || open != null) {
        closes(match.start, match.end, quotes);
      }
    }
  }
  return lines;
}

/// The clearest voices of Kokoro and Phonon that sound least alike, for each
/// accent: American, then British.
const _crowds = [
  ['trevor', 'harper', 'easton', 'zoey'],
  ['am_michael', 'af_bella', 'am_fenrir', 'af_sarah'],
  ['bm_george', 'bf_emma', 'bm_fable', 'bf_isabella'],
  ['hugh', 'pippa', 'alfie', 'maeve'],
];

/// The voices among [voices] to read what several people say at once with,
/// in a text read by [narrator], who isn't among them.
List<String> crowdFor(List<SpeechVoice> voices, String narrator) {
  final others = [
    for (final voice in voices)
      if (voice.id != narrator) voice.id,
  ];
  final isBritish = voices.any(
    (voice) => voice.id == narrator && voice.name.contains('UK '),
  );
  final accents = isBritish || narrator.startsWith(RegExp('b[fm]_'))
      ? _crowds.reversed
      : _crowds;
  for (final crowd in accents) {
    final known = crowd.where(others.contains).take(_mostVoices).toList();
    if (known.length == _mostVoices) return known;
  }
  // Lists often go by sex or by age, so those far apart differ most.
  final count = min(others.length, _mostVoices);
  if (count < 2) return const [];
  return [
    for (var i = 0; i < count; i++)
      others[i * (others.length - 1) ~/ (count - 1)],
  ];
}

/// How long after the first voice each one comes in. Exactly together they
/// would sound like one strange voice, and much further apart nobody would
/// be understood.
const _late = [
  Duration.zero,
  Duration(milliseconds: 45),
  Duration(milliseconds: 25),
];

/// Mixes [voices], which say the same without silence around it, into one
/// sound about as loud as one of them. They are brought to the same length
/// first, or the slower ones would trail behind.
SpeechAudio together(List<SpeechAudio> voices) {
  if (voices.length == 1) return voices.single;
  final rate = voices.first.sampleRate;
  final lengths = [for (final voice in voices) voice.samples.length]..sort();
  final length = lengths[lengths.length ~/ 2];
  int late(int voice) =>
      _late[voice % _late.length].inMilliseconds * rate ~/ 1000;

  final mixed = Float32List(length + _late[1].inMilliseconds * rate ~/ 1000);
  final loudness = [for (final voice in voices) _loudness(voice.samples)];
  final usual = loudness.reduce((a, b) => a + b) / voices.length;
  for (final (i, voice) in voices.indexed) {
    if (loudness[i] == 0) continue;
    final samples = _lasting(voice.samples, length, rate);
    final gain = usual / loudness[i] / sqrt(voices.length);
    final from = late(i);
    for (var at = 0; at < samples.length; at++) {
      mixed[from + at] += samples[at] * gain;
    }
  }
  var peak = 0.0;
  for (final sample in mixed) {
    peak = max(peak, sample.abs());
  }
  if (peak > 0.95) {
    for (var at = 0; at < mixed.length; at++) {
      mixed[at] *= 0.95 / peak;
    }
  }
  return SpeechAudio(mixed, rate);
}

double _loudness(Float32List samples) {
  var sum = 0.0;
  for (final sample in samples) {
    sum += sample * sample;
  }
  return samples.isEmpty ? 0 : sqrt(sum / samples.length);
}

/// [samples] made [length] long at the same pitch: short overlapping pieces
/// are laid closer together or further apart, each taken from where it best
/// goes on from the one before.
Float32List _lasting(Float32List samples, int length, int rate) {
  final step = rate ~/ 50;
  final reach = rate ~/ 100;
  if (samples.length == length || samples.length < 4 * step || length < step) {
    return Float32List(length)
      ..setRange(0, min(length, samples.length), samples);
  }
  final made = Float32List(length);
  double at(int index) => index < samples.length ? samples[index] : 0;
  made.setRange(0, step, samples);
  // Where the sound would go on by itself after the last piece.
  var next = step;
  for (var to = step; to < length; to += step) {
    final wanted = to * samples.length ~/ length;
    var from = wanted;
    var best = double.negativeInfinity;
    for (var i = max(0, wanted - reach); i <= wanted + reach; i += 2) {
      var alike = 0.0;
      var power = 1e-9;
      for (var j = 0; j < step; j += 4) {
        alike += at(i + j) * at(next + j);
        power += at(i + j) * at(i + j);
      }
      final score = alike / sqrt(power);
      if (score > best) {
        best = score;
        from = i;
      }
    }
    for (var j = 0; j < step && to + j < length; j++) {
      final share = j / step;
      made[to + j] = at(next + j) * (1 - share) + at(from + j) * share;
    }
    next = from + step;
  }
  return made;
}
