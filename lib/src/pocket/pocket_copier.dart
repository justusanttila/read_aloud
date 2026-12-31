import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../files/model_store.dart';
import '../files/speech_model.dart';
import '../frames.dart';
import '../runtime/neural_runtime.dart';
import '../runtime/onnx_runtime.dart';
import '../speech_engine.dart';
import 'pocket_engine.dart';

const _sampleRate = 24000;

/// The network that hears a voice takes the sound in steps this long.
const _step = 1920;

/// The makers' own voices were heard for about ten seconds. From much longer
/// ones the voice sometimes stops in the middle of a sentence.
const _longest = 12;

/// Thrown for a recording with too little speech in it to copy a voice from.
class RecordingTooShort implements Exception {
  const RecordingTooShort();

  @override
  String toString() =>
      'The recording has less than ${shortestToCopy.inSeconds} seconds of '
      'speech.';
}

/// The least speech that a voice is copied from.
const shortestToCopy = Duration(seconds: 4);

/// Copies the voice in [recording] for [model], which then reads with it as
/// the voice [id], like one that [ModelStore.addVoice] added. Only for a model
/// that [SpeechModel.copiesVoices], once its files and those of
/// [ModelStore.downloadCopier] are there.
///
/// About ten seconds of one person speaking are enough, and only the first
/// twelve are used. The voice takes on how they were recorded too: noise, an
/// echo, the way of speaking. Nothing leaves the device, and the recording
/// itself isn't kept.
///
/// The app has to make sure that whoever is heard agreed to it: the makers of
/// the model require that.
Future<void> copyVoice(
  SpeechModel model,
  ModelStore store,
  String id,
  SpeechAudio recording, {
  NeuralRuntime runtime = const OnnxNeuralRuntime(),
  int? threads,
}) async {
  final copier = model.copier;
  if (copier == null) {
    throw ArgumentError.value(model.id, 'model', 'copies no voices');
  }
  final directory = store.directoryOf(model).path;
  final sound = await Isolate.run(() => soundToCopy(recording));

  // One network after the other, as they are large.
  final Float32List heard;
  final ear = await runtime.open(p.join(directory, copier.path));
  try {
    final audio = await runtime.floats(sound, [1, 1, sound.length]);
    final outputs = await ear.run({'audio': audio});
    heard = await outputs['latents']!.toFloats();
    await [audio, ...outputs.values].dispose();
  } finally {
    await ear.close();
  }

  final speaker = p.join(directory, model.mainFile);
  // Every voice starts from the same first moment, which stands for the
  // beginning. It is taken from the voice that all have.
  final beginning = p.join(
    directory,
    'voices',
    '${model.voices.first.id}.safetensors',
  );
  final first = await Isolate.run(() {
    letMemoryVary(File(speaker));
    return PocketVoice.decode(File(beginning).readAsBytesSync()).cutTo(1);
  });
  final listener = await runtime.open(speaker, threads: threads);
  final List<Float32List> memories;
  try {
    memories = await hearVoice(runtime, listener, first, heard);
  } finally {
    await listener.close();
  }
  await store.keepVoice(model, id, PocketVoice.encode(memories));
}

/// [recording] as the network wants it: 24,000 samples a second, from the
/// first word to a pause, as loud as the makers' voices, with a short silence
/// at the end. A voice that was cut off in a word would go on with that word
/// at the start of every sentence.
Float32List soundToCopy(SpeechAudio recording) {
  final samples = resampled(
    recording.samples,
    recording.sampleRate,
    _sampleRate,
  );
  const frame = _sampleRate ~/ 50;
  final levels = [
    for (var at = 0; at + frame <= samples.length; at += frame)
      _level(samples, at, at + frame),
  ];
  // What is this much quieter than the loudest is a pause, or silence.
  final quiet = levels.fold(0.0, max) / 40;
  final first = levels.indexWhere((level) => level > quiet);
  if (first < 0) throw const RecordingTooShort();
  var end = levels.lastIndexWhere((level) => level > quiet) + 1;
  if (end - first > _longest * 50) {
    end = _lastPause(levels, first, quiet) ?? first + _longest * 50;
  }
  if (end - first < shortestToCopy.inMilliseconds ~/ 20) {
    throw const RecordingTooShort();
  }

  final from = max(0, first - 2) * frame;
  final length = end * frame - from;
  const silence = _sampleRate * 8 ~/ 100;
  final sound = Float32List(((length + silence) / _step).ceil() * _step)
    ..setRange(0, length, samples, from);
  final loudness = _level(sound, 0, length);
  var peak = 0.0;
  for (var i = 0; i < length; i++) {
    peak = max(peak, sound[i].abs());
  }
  final gain = min(0.11 / loudness, 0.9 / peak);
  for (var i = 0; i < length; i++) {
    sound[i] *= gain * min(1, (length - i) / frame);
  }
  return sound;
}

/// The end of the last word before a pause that comes in time, but not before
/// there is enough to copy.
int? _lastPause(List<double> levels, int first, double quiet) {
  const pause = 5;
  final least = first + shortestToCopy.inMilliseconds ~/ 20;
  for (var at = first + _longest * 50; at >= least; at--) {
    if (levels[at - 1] <= quiet) continue;
    final next = levels.skip(at).take(pause);
    if (next.every((level) => level <= quiet)) return at;
  }
  return null;
}

double _level(Float32List samples, int from, int to) {
  var power = 0.0;
  for (var i = from; i < to; i++) {
    power += samples[i] * samples[i];
  }
  return sqrt(power / (to - from));
}

/// Has the [listener] hear a voice that starts with the moment [first] and
/// goes on with [heard], and gives back what each layer remembers of it.
Future<List<Float32List>> hearVoice(
  NeuralRuntime runtime,
  NeuralModel listener,
  PocketVoice first,
  Float32List heard,
) async {
  final moments = 1 + heard.length ~/ pocketTextWidth;
  final inputs = {
    'sequence': await runtime.floats(Float32List(0), [1, 0, pocketFrameSize]),
    'text_embeddings': await runtime.floats(heard, [
      1,
      moments - 1,
      pocketTextWidth,
    ]),
    ...await pocketMemory(runtime, first, moments),
  };
  final outputs = await listener.run(inputs);
  final memories = [
    for (var layer = 0; layer < pocketLayers; layer++)
      await outputs['out_state_${layer * 3}']!.toFloats(),
  ];
  await [...inputs.values, ...outputs.values].dispose();
  return memories;
}
