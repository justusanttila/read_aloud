import 'dart:math';
import 'dart:typed_data';

import 'speech_engine.dart';

/// Something several people say at once, by its place in the text.
class CrowdLine {
  const CrowdLine(this.start, this.end, this.voices);

  final int start;
  final int end;

  /// How many voices say it: two in ""these"", three in """these""" and in
  /// any taller stack.
  final int voices;
}

const _mostVoices = 3;

/// Quotes in a row, with or without spaces between them.
final _stack = RegExp('[“”"«»「」『』](?:[^\\S\\r\\n]*[“”"«»「」『』])*');
final _space = RegExp(r'\s+');

/// What stands in stacked quotes in [text]. Novels put """these""" around
/// what several people say at once. A stack that isn't closed by another in
/// the same paragraph is a slip of the pen, and none.
List<CrowdLine> crowdLinesIn(String text) {
  final lines = <CrowdLine>[];
  for (final paragraph in RegExp(r'[^\r\n]+').allMatches(text)) {
    final line = paragraph[0]!;
    bool isText(int at) =>
        at >= 0 && at < line.length && line[at].trim().isNotEmpty;
    (int, int)? open;
    void opens(int at, int quotes) => open = quotes < 2 ? null : (at, quotes);
    void closes(int end, int quotes) {
      if (open case (final start, final opened) when quotes >= 2) {
        lines.add(
          CrowdLine(
            paragraph.start + start,
            paragraph.start + end,
            min(max(opened, quotes), _mostVoices),
          ),
        );
      }
      open = null;
    }

    for (final match in _stack.allMatches(line)) {
      final stack = match[0]!;
      final quotes = stack.replaceAll(_space, '').length;
      final before = isText(match.start - 1);
      final after = isText(match.end);
      if (before && after) {
        // Between two speakers the first ones close and the rest open.
        final gap = _space.firstMatch(stack);
        if (gap == null) continue;
        closes(match.start + gap.start, gap.start);
        opens(match.start + gap.end, quotes - gap.start);
      } else if (after) {
        opens(match.start, quotes);
      } else if (before || open != null) {
        closes(match.end, quotes);
      }
    }
  }
  return lines;
}

/// Kokoro's clearest voices that sound least alike, for each accent.
const _kokoroCrowds = [
  ['am_michael', 'af_bella', 'am_fenrir', 'af_sarah'],
  ['bm_george', 'bf_emma', 'bm_fable', 'bf_isabella'],
];

/// The voices among [voices] to read what several people say at once with,
/// in a text read by [narrator], who isn't among them.
List<String> crowdFor(List<SpeechVoice> voices, String narrator) {
  final others = [
    for (final voice in voices)
      if (voice.id != narrator) voice.id,
  ];
  final accents = narrator.startsWith('b')
      ? _kokoroCrowds.reversed
      : _kokoroCrowds;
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
