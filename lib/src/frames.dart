import 'dart:math';
import 'dart:typed_data';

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
