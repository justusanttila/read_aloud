import 'dart:math';
import 'dart:typed_data';

import 'speech_engine.dart';

/// The random numbers that a model makes one frame of speech from, [size] of
/// them. More [temperature] is more variety, and more that goes wrong.
Float32List noiseFor(Random chance, int size, double temperature) {
  final noise = Float32List(size);
  for (var i = 0; i < size; i += 2) {
    final far = sqrt(-2 * temperature * log(1 - chance.nextDouble()));
    final angle = 2 * pi * chance.nextDouble();
    noise[i] = far * cos(angle);
    if (i + 1 < size) noise[i + 1] = far * sin(angle);
  }
  return noise;
}

/// Lets [samples] rise from silence over the first [length] of them.
void fadeIn(Float32List samples, int length) {
  final fade = min(length, samples.length);
  for (var i = 0; i < fade; i++) {
    samples[i] *= 0.5 - 0.5 * cos(pi * i / fade);
  }
}

/// [samples] made [length] long at the same pitch: short overlapping pieces
/// are laid closer together or further apart, each taken from where it best
/// goes on from the one before.
Float32List lasting(Float32List samples, int length, int rate) {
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

/// [samples] played [by] times as fast, which makes them as much higher and
/// shorter. A curve is drawn through them: straight lines would dull the
/// voice.
Float32List pitched(Float32List samples, double by) {
  if (by == 1 || samples.isEmpty) return samples;
  double at(int index) => samples[index.clamp(0, samples.length - 1)];
  final result = Float32List(samples.length ~/ by);
  for (var i = 0; i < result.length; i++) {
    final from = (i * by).floor();
    final t = i * by - from;
    final (a, b, c, d) = (at(from - 1), at(from), at(from + 1), at(from + 2));
    result[i] =
        b +
        0.5 *
            t *
            (c -
                a +
                t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
  }
  return result;
}

/// The quiet left on each side of the voice. It counts as part of the rest.
const silentEdge = Duration(milliseconds: 40);

/// The models leave different amounts of silence around a sentence. Without
/// it the pauses are the same with every voice.
SpeechAudio withoutSilence(SpeechAudio audio) {
  const quiet = 0.005;
  final samples = audio.samples;
  final margin =
      audio.sampleRate *
      silentEdge.inMilliseconds ~/
      Duration.millisecondsPerSecond;
  final first = samples.indexWhere((sample) => sample.abs() > quiet);
  if (first < 0) return audio;
  final last = samples.lastIndexWhere((sample) => sample.abs() > quiet);
  final from = first < margin ? 0 : first - margin;
  final to = last + margin >= samples.length ? samples.length : last + margin;
  return SpeechAudio(
    Float32List.sublistView(samples, from, to),
    audio.sampleRate,
  );
}

/// [samples], [from] a second, as [to] a second. What is too high for the new
/// number is taken out first; it would come back as a false, lower tone.
Float32List resampled(Float32List samples, int from, int to) {
  if (from == to) return samples;
  final ratio = to / from;
  final band = min(1.0, ratio) * 0.95;
  final reach = 16 / band;
  final result = Float32List((samples.length * ratio).floor());
  for (var i = 0; i < result.length; i++) {
    final middle = i / ratio;
    final last = min(samples.length - 1, (middle + reach).floor());
    var sum = 0.0;
    for (var j = max(0, (middle - reach).ceil()); j <= last; j++) {
      final x = j - middle;
      final wave = x == 0 ? band : sin(pi * band * x) / (pi * x);
      sum += samples[j] * wave * (0.5 + 0.5 * cos(pi * x / reach));
    }
    result[i] = sum;
  }
  return result;
}
