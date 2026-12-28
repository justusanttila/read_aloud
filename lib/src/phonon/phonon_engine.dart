import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../files/speech_model.dart';
import '../runtime/neural_runtime.dart';
import '../speech_engine.dart';
import 'phonon_text.dart';

const _sampleRate = 24000;

/// In a longer text the voice starts to skip words.
const _maxTokens = 200;

const _framesPerSecond = 12.5;
const _layers = 6;
const _heads = 8;
const _headSize = 64;
const _width = 512;
const _frameSize = 32;

/// How sure the model has to be that the text has been said.
const _endScore = 4.0;

/// How much chance there is in the voice. The makers' own choice.
const _temperature = 0.3;

/// What the network that turns frames into audio remembers of those before:
/// nothing yet, as each text is made by itself.
const _decoderMemory = {
  'state.upsample': [1, 512, 16],
  'state.key_0': [1, 8, 250, 64],
  'state.value_0': [1, 8, 250, 64],
  'state.key_1': [1, 8, 250, 64],
  'state.value_1': [1, 8, 250, 64],
  'state.conv_in': [1, 512, 6],
  'state.convtr_0': [1, 256, 6],
  'state.res_0': [1, 256, 2],
  'state.convtr_1': [1, 128, 5],
  'state.res_1': [1, 128, 2],
  'state.convtr_2': [1, 64, 4],
  'state.res_2': [1, 64, 2],
  'state.conv_out': [1, 64, 2],
};

/// Phonon reads plain text in one of its makers' voices. It makes the speech
/// in frames of 80 ms, each with all before it in mind, and turns them into
/// audio at the end.
class PhononEngine extends SpeechEngine {
  PhononEngine._(
    this.model,
    this._directory,
    this._runtime,
    this._tokenizer,
    this._assets,
    this._reader,
    this._speaker,
    this._painter,
    this._decoder,
  );

  static Future<PhononEngine> open(
    SpeechModel model,
    Directory directory, {
    required NeuralRuntime runtime,
    int? threads,
    AssetBundle? assets,
  }) async {
    final path = p.join(directory.path, 'tokenizer.json');
    final tokenizer = await Isolate.run(
      () => PhononTokenizer.decode(File(path).readAsStringSync()),
    );
    // Only the two networks that run for every frame are compressed.
    final version = p
        .basenameWithoutExtension(model.mainFile)
        .replaceFirst('flow_lm_main', '');
    final networks = <NeuralModel>[];
    try {
      for (final name in [
        'text_conditioner',
        'flow_lm_main$version',
        'flow_lm_flow$version',
        'mimi_decoder',
      ]) {
        networks.add(
          await runtime.open(
            p.join(directory.path, 'onnx', '$name.onnx'),
            threads: threads,
          ),
        );
      }
    } catch (_) {
      for (final network in networks) {
        await network.close();
      }
      rethrow;
    }
    return PhononEngine._(
      model,
      directory,
      runtime,
      tokenizer,
      assets ?? rootBundle,
      networks[0],
      networks[1],
      networks[2],
      networks[3],
    );
  }

  @override
  final SpeechModel model;
  final Directory _directory;
  final NeuralRuntime _runtime;
  final PhononTokenizer _tokenizer;
  final AssetBundle _assets;
  final NeuralModel _reader;
  final NeuralModel _speaker;
  final NeuralModel _painter;
  final NeuralModel _decoder;

  /// What the model remembers after hearing a voice, which every text in that
  /// voice goes on from.
  final _voices = <String, Map<String, Tensor>>{};

  /// It rests at the commas and full stops that [phononText] makes of them.
  @override
  bool get stopsAtEllipsis => true;

  @override
  bool fits(String text, {required String voice}) =>
      _tokenizer.encode(phononText(text)).length <= _maxTokens;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) async {
    final tidy = phononText(text);
    if (!tidy.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) return null;
    final heard = _voices[voice] ??= await _hear(voice);
    final pace = await _runtime.floats(
      Float32List.fromList([_paceFor(speed)]),
      [1],
    );
    final List<double> frames;
    try {
      frames = await _frames(tidy, heard, pace);
    } finally {
      await pace.dispose();
      await Future.wait(_leaving);
      _leaving.clear();
    }
    final samples = await _audio(Float32List.fromList(frames));
    // The first moment holds a click, well before the voice begins.
    final fade = min(_sampleRate ~/ 50, samples.length);
    for (var i = 0; i < fade; i++) {
      samples[i] *= 0.5 - 0.5 * cos(pi * i / fade);
    }
    return SpeechAudio(samples, _sampleRate);
  }

  /// The model was taught to say a text in more or less time than usual. The
  /// factors come from measuring how much each changes: hurrying it takes less
  /// than slowing it down.
  double _paceFor(double speed) {
    final change = log(speed.clamp(model.slowest, model.fastest));
    return change * (change > 0 ? -1.2 : -2);
  }

  /// The frames that say [text], one after another in one row of numbers.
  Future<List<double>> _frames(
    String text,
    Map<String, Tensor> heard,
    Tensor pace,
  ) async {
    final tokens = _tokenizer.encode(text);
    // The same chances every time, so a sentence always sounds the same.
    final chance = Random(1);
    final frames = <double>[];
    final most = ((tokens.length / 3 + 2) * _framesPerSecond).ceil();
    // A short text ends more abruptly, so it is given longer.
    var left = text.split(' ').length <= 4 ? 3 : 1;
    var ended = false;

    final input = await _runtime.integers(Int64List.fromList(tokens), [
      1,
      tokens.length,
    ]);
    final read = await _reader.run({
      'input_ids': input,
      'duration_delta': pace,
    });
    var next = read['bos_embeds']!;
    var memory = heard;
    try {
      final start = await _listen(read['inputs_embeds']!, memory);
      memory = start.memory;
      _letGo([input, read['inputs_embeds']!, start.hidden, start.end]);
      for (var i = 0; i < most; i++) {
        final step = await _listen(next, memory);
        _letGo([next, ...memory.values]);
        memory = step.memory;
        final noise = await _runtime.floats(_noise(chance), [1, _frameSize]);
        final painted = await _painter.run({
          'hidden': step.hidden,
          'noise': noise,
          'duration_delta': pace,
        });
        next = painted['next_embeds']!;
        final frame = painted['latent']!;
        final [values, end] = await Future.wait([
          frame.toFloats(),
          step.end.toFloats(),
        ]);
        _letGo([noise, frame, step.hidden, step.end]);
        frames.addAll(values);
        ended = ended || end.single > _endScore;
        if (ended && left-- == 0) break;
      }
    } finally {
      _letGo([next, if (!identical(memory, heard)) ...memory.values]);
    }
    return frames;
  }

  static Float32List _noise(Random chance) {
    final noise = Float32List(_frameSize);
    for (var i = 0; i < _frameSize; i += 2) {
      final size = sqrt(-2 * _temperature * log(1 - chance.nextDouble()));
      final angle = 2 * pi * chance.nextDouble();
      noise[i] = size * cos(angle);
      noise[i + 1] = size * sin(angle);
    }
    return noise;
  }

  /// Has the model take in [embeds] after all in [memory].
  Future<({Tensor hidden, Tensor end, Map<String, Tensor> memory})> _listen(
    Tensor embeds,
    Map<String, Tensor> memory,
  ) async {
    final outputs = await _speaker.run({'inputs_embeds': embeds, ...memory});
    return (
      hidden: outputs.remove('hidden')!,
      end: outputs.remove('eos_logit')!,
      memory: outputs.map(
        (name, tensor) =>
            MapEntry(name.replaceFirst('present', 'past_key_values'), tensor),
      ),
    );
  }

  Future<Float32List> _audio(Float32List frames) async {
    final inputs = {
      'latent': await _runtime.floats(frames, [
        1,
        frames.length ~/ _frameSize,
        _frameSize,
      ]),
      'offset': await _runtime.integers(Int64List(1), []),
      for (final MapEntry(key: name, value: shape) in _decoderMemory.entries)
        name: await _runtime.floats(
          Float32List(shape.reduce((a, b) => a * b)),
          shape,
        ),
    };
    var outputs = const <String, Tensor>{};
    try {
      outputs = await _decoder.run(inputs);
      return Float32List.fromList(await outputs['audio']!.toFloats());
    } finally {
      await inputs.values.followedBy(outputs.values).dispose();
    }
  }

  /// Gives [tensors] back without waiting for it, which would hold up every
  /// frame.
  void _letGo(Iterable<Tensor> tensors) => _leaving.add(tensors.dispose());
  final _leaving = <Future<void>>[];

  Future<Map<String, Tensor>> _hear(String voice) async {
    final folder = p.join(_directory.path, 'voices');
    final ready = File(p.join(folder, '$voice.bin'));
    final Float32List sound;
    if (await ready.exists()) {
      final bytes = await ready.readAsBytes();
      sound = bytes.buffer.asFloat32List(
        bytes.offsetInBytes,
        bytes.lengthInBytes ~/ 4,
      );
    } else {
      final raw = await File(
        p.join(folder, '$voice.safetensors'),
      ).readAsBytes();
      final weights = await _assets.load(
        'packages/read_aloud/assets/phonon/voice_weights.bin',
      );
      sound = await Isolate.run(
        () => phononVoice(raw, Uint8List.sublistView(weights)),
      );
    }
    final embeds = await _runtime.floats(sound, [
      1,
      sound.length ~/ _width,
      _width,
    ]);
    final nothing = {
      for (var layer = 0; layer < _layers; layer++)
        for (final part in ['key', 'value'])
          'past_key_values.$layer.$part': await _runtime.floats(
            Float32List(0),
            [1, _heads, 0, _headSize],
          ),
    };
    try {
      final (:hidden, :end, :memory) = await _listen(embeds, nothing);
      await [hidden, end].dispose();
      return memory;
    } finally {
      await [embeds, ...nothing.values].dispose();
    }
  }

  @override
  Future<void> close() async {
    for (final voice in _voices.values) {
      await voice.values.dispose();
    }
    for (final network in [_reader, _speaker, _painter, _decoder]) {
      await network.close();
    }
  }
}

/// A voice as its makers publish it, in a safetensors [file], turned into what
/// the model takes in. Most voices are downloaded with this done.
///
/// [weights] is the model's own table for it, 512 by 512 numbers of which only
/// the upper two bytes are kept, as in the original model.
Float32List phononVoice(Uint8List file, Uint8List weights) {
  final header = ByteData.sublistView(file).getUint64(0, Endian.little);
  final tensors =
      jsonDecode(utf8.decode(Uint8List.sublistView(file, 8, 8 + header)))
          as Map<String, dynamic>;
  final voice = tensors['speaker_wavs'] as Map<String, dynamic>;
  final frames = (voice['shape'] as List).last as int;
  final start = 8 + header + ((voice['data_offsets'] as List).first as int);
  final values = ByteData.sublistView(file, start);
  final upper = ByteData.sublistView(weights);
  final table = Float32List(_width * _width);
  final bits = table.buffer.asUint32List();
  for (var i = 0; i < bits.length; i++) {
    bits[i] = upper.getUint16(i * 2, Endian.little) << 16;
  }
  // The file has all frames of the first number, then of the second.
  final result = Float32List(frames * _width);
  final frame = Float32List(_width);
  for (var at = 0; at < frames; at++) {
    for (var i = 0; i < _width; i++) {
      frame[i] = values.getFloat32((i * frames + at) * 4, Endian.little);
    }
    for (var row = 0; row < _width; row++) {
      var sum = 0.0;
      for (var i = 0; i < _width; i++) {
        sum += table[row * _width + i] * frame[i];
      }
      result[at * _width + row] = sum;
    }
  }
  return result;
}
