import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../files/speech_model.dart';
import '../frames.dart';
import '../held.dart';
import '../piece_tokenizer.dart';
import '../runtime/neural_runtime.dart';
import '../speech_engine.dart';
import 'pocket_text.dart';

const _sampleRate = 24000;

/// In a longer text the voice may skip words, say its makers.
const _maxTokens = 50;

const _framesPerSecond = 12.5;
const pocketLayers = 6;
const pocketFrameSize = 32;
const pocketTextWidth = 1024;

/// What each layer of the model remembers of a moment: 16 keys and 16 values
/// of 64 numbers each.
const _heads = 16;
const _headSize = 64;

/// How sure the model has to be that the text has been said.
const _endScore = -4.0;

/// How much chance there is in the voice. The makers' own choice.
const _temperature = 0.3;

/// The most frames turned into audio in one go. The network's memory goes
/// round in a circle that holds little more than this.
const _framesAtOnce = 40;

const _flag = 'flag';
const _count = 'count';

/// What the network that turns frames into audio starts from: nothing heard.
/// The numbers are the shapes of its memories, in their order.
const _decoderMemory = <Object>[
  _flag, [1, 512, 6], _flag, [1, 64, 2], [1, 256, 6], _flag, [1, 256, 2], //
  _flag, [1, 128, 0], [1, 128, 5], _flag, [1, 128, 2], _flag, [1, 64, 0],
  [1, 64, 4], _flag, [1, 64, 2], _flag, [1, 32, 0], [2, 1, 8, 1000, 64],
  _count, _count, [2, 1, 8, 1000, 64], _count, _count, _flag, [1, 512, 16],
  _flag, [1, 1, 6], _flag, [1, 64, 2], _flag, [1, 32, 0], _flag, [1, 512, 2],
  _flag, [1, 64, 4], _flag, [1, 128, 2], _flag, [1, 64, 0], _flag,
  [1, 128, 5], _flag, [1, 256, 2], _flag, [1, 128, 0], _flag, [1, 256, 6],
  [2, 1, 8, 1000, 64], _count, _count, [2, 1, 8, 1000, 64], _count, _count,
  [1, 512, 16],
];

/// Pocket TTS reads plain text in a voice it has heard. It makes the speech in
/// frames of 80 ms, each with all before it in mind, and turns them into audio
/// at the end.
class PocketEngine extends SpeechEngine {
  PocketEngine._(
    this.model,
    this._directory,
    this._runtime,
    this._tokenizer,
    this._reader,
    this._speaker,
    this._painter,
    this._decoder,
  );

  static Future<PocketEngine> open(
    SpeechModel model,
    Directory directory, {
    required NeuralRuntime runtime,
    int? threads,
  }) async {
    final path = p.join(directory.path, 'tokenizer.json');
    final speaker = p.join(directory.path, model.mainFile);
    final tokenizer = await Isolate.run(() {
      letMemoryVary(File(speaker));
      return PieceTokenizer.decode(File(path).readAsStringSync());
    });
    final networks = <NeuralModel>[];
    try {
      for (final name in [
        'text_conditioner',
        'flow_lm_main_int8',
        'flow_lm_flow',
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
    return PocketEngine._(
      model,
      directory,
      runtime,
      tokenizer,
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
  final PieceTokenizer _tokenizer;
  final NeuralModel _reader;
  final NeuralModel _speaker;
  final NeuralModel _painter;
  final NeuralModel _decoder;

  /// The voices heard so far, which every text goes on from.
  final _voices = <String, PocketVoice>{};

  @override
  bool get stopsAtEllipsis => true;

  /// Measured in three voices: about 0.6 seconds after a sentence and a
  /// paragraph, 0.45 after an ellipsis, 0.4 at a semicolon.
  @override
  bool get readsPassages => true;

  @override
  bool fits(String text, {required String voice}) =>
      _tokenizer.encode(pocketText(text)).length <= _maxTokens;

  @override
  bool get variesByTake => true;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) => speakHeld(text, (part) => _say(part, voice, take), readsSounds: true);

  Future<SpeechAudio?> _say(String text, String voice, int take) async {
    final tidy = pocketText(text);
    if (!tidy.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) return null;
    final heard = _voices[voice] ??= await _hear(voice);
    final List<double> frames;
    try {
      frames = await _frames(tidy, heard, take);
    } finally {
      await Future.wait(_leaving);
      _leaving.clear();
    }
    final samples = await _audio(Float32List.fromList(frames));
    fadeIn(samples, _sampleRate ~/ 50);
    return SpeechAudio(samples, _sampleRate);
  }

  /// The frames that say [text], one after another in one row of numbers.
  Future<List<double>> _frames(String text, PocketVoice voice, int take) async {
    final tokens = _tokenizer.encode(text);
    // The same chances every time, so a take always sounds the same.
    final chance = Random(1 + take);
    final frames = <double>[];
    final most = ((tokens.length / 3 + 2) * _framesPerSecond).ceil();
    // A short text ends more abruptly, so it is given longer.
    var left = text.split(' ').length <= 4 ? 5 : 3;
    var ended = false;

    final input = await _runtime.integers(Int64List.fromList(tokens), [
      1,
      tokens.length,
    ]);
    final read = await _reader.run({'token_ids': input});
    final noFrame = await _runtime.floats(Float32List(0), [
      1,
      0,
      pocketFrameSize,
    ]);
    final noText = await _runtime.floats(Float32List(0), [
      1,
      0,
      pocketTextWidth,
    ]);
    final start = await _runtime.floats(Float32List.fromList([0]), [1, 1]);
    final end = await _runtime.floats(Float32List.fromList([1]), [1, 1]);
    // No number at all stands for the beginning.
    var frame = Float32List(pocketFrameSize)
      ..fillRange(0, pocketFrameSize, double.nan);
    // The whole memory is copied for every frame, so it gets no more room than
    // this text can take.
    var memory = await pocketMemory(
      _runtime,
      voice,
      voice.length + tokens.length + most,
    );
    try {
      final first = await _listen(noFrame, read['embeddings']!, memory);
      _letGo([first.hidden, first.end, ...memory.values]);
      memory = first.memory;
      for (var i = 0; i < most; i++) {
        final chances = noiseFor(chance, pocketFrameSize, _temperature);
        // Asked for together, as each answer takes a while to come.
        final (last, noise) = await (
          _runtime.floats(frame, [1, 1, pocketFrameSize]),
          _runtime.floats(chances, [1, pocketFrameSize]),
        ).wait;
        final step = await _listen(last, noText, memory);
        _letGo([last, ...memory.values]);
        memory = step.memory;
        final (painted, score) = await (
          _painter.run({'c': step.hidden, 's': start, 't': end, 'x': noise}),
          step.end.toFloats(),
        ).wait;
        final way = await painted['flow_dir']!.toFloats();
        _letGo([noise, step.hidden, step.end, ...painted.values]);
        ended = ended || score.single > _endScore;
        if (ended && left-- == 0) break;
        // The frame is the noise moved the whole way in one step.
        frame = Float32List(pocketFrameSize);
        for (var j = 0; j < pocketFrameSize; j++) {
          frame[j] = chances[j] + way[j];
        }
        frames.addAll(frame);
      }
    } finally {
      _letGo([
        input,
        ...read.values,
        noFrame,
        noText,
        start,
        end,
        ...memory.values,
      ]);
    }
    return frames;
  }

  /// Has the model take in [frame] or [text] after all in [memory].
  Future<({Tensor hidden, Tensor end, Map<String, Tensor> memory})> _listen(
    Tensor frame,
    Tensor text,
    Map<String, Tensor> memory,
  ) async {
    final outputs = await _speaker.run({
      'sequence': frame,
      'text_embeddings': text,
      ...memory,
    });
    return (
      hidden: outputs.remove('conditioning')!,
      end: outputs.remove('eos_logit')!,
      memory: _memoryIn(outputs),
    );
  }

  /// What a network gave to remember, by the names it takes it in again.
  static Map<String, Tensor> _memoryIn(Map<String, Tensor> outputs) => outputs
      .map((name, tensor) => MapEntry(name.replaceFirst('out_', ''), tensor));

  Future<Float32List> _audio(Float32List frames) async {
    final audio = <Float32List>[];
    var memory = {
      for (final (i, shape) in _decoderMemory.indexed)
        'state_$i': await switch (shape) {
          _flag => _runtime.flags([true], [1]),
          _count => _runtime.integers(Int64List(1), [1]),
          _ => _nothing(shape as List<int>),
        },
    };
    try {
      const most = _framesAtOnce * pocketFrameSize;
      for (var from = 0; from < frames.length; from += most) {
        final part = Float32List.sublistView(
          frames,
          from,
          min(from + most, frames.length),
        );
        final latent = await _runtime.floats(part, [
          1,
          part.length ~/ pocketFrameSize,
          pocketFrameSize,
        ]);
        final outputs = await _decoder.run({'latent': latent, ...memory});
        await [latent, ...memory.values].dispose();
        final sound = outputs.remove('audio_frame')!;
        memory = _memoryIn(outputs);
        audio.add(await sound.toFloats());
        await sound.dispose();
      }
    } finally {
      await memory.values.dispose();
    }
    final samples = Float32List(
      audio.fold(0, (length, part) => length + part.length),
    );
    var at = 0;
    for (final part in audio) {
      samples.setAll(at, part);
      at += part.length;
    }
    return samples;
  }

  Future<Tensor> _nothing(List<int> shape) =>
      _runtime.floats(Float32List(shape.reduce((a, b) => a * b)), shape);

  /// Gives [tensors] back without waiting for it, which would hold up every
  /// frame.
  void _letGo(Iterable<Tensor> tensors) => _leaving.add(tensors.dispose());
  final _leaving = <Future<void>>[];

  Future<PocketVoice> _hear(String voice) {
    final path = p.join(_directory.path, 'voices', '$voice.safetensors');
    return Isolate.run(() => PocketVoice.decode(File(path).readAsBytesSync()));
  }

  @override
  Future<void> close() async {
    for (final network in [_reader, _speaker, _painter, _decoder]) {
      await network.close();
    }
  }
}

/// A memory that holds [voice], with room for [moments] in all.
Future<Map<String, Tensor>> pocketMemory(
  NeuralRuntime runtime,
  PocketVoice voice,
  int moments,
) async => {
  for (var layer = 0; layer < pocketLayers; layer++) ...{
    'state_${layer * 3}': await runtime.floats(voice.layer(layer, moments), [
      2,
      1,
      moments,
      _heads,
      _headSize,
    ]),
    'state_${layer * 3 + 1}': await runtime.floats(Float32List(0), [0]),
    'state_${layer * 3 + 2}': await runtime.integers(
      Int64List.fromList([voice.length]),
      [1],
    ),
  },
};

/// A voice as its makers publish it: what each layer of the model remembers
/// after hearing it.
class PocketVoice {
  PocketVoice._(this.length, this._memories);

  /// Reads a safetensors [file].
  factory PocketVoice.decode(Uint8List file) {
    final header = ByteData.sublistView(file).getUint64(0, Endian.little);
    final tensors =
        jsonDecode(utf8.decode(Uint8List.sublistView(file, 8, 8 + header)))
            as Map<String, dynamic>;
    var length = 0;
    final layers = <Float32List>[];
    for (var layer = 0; layer < pocketLayers; layer++) {
      final heard =
          tensors['transformer.layers.$layer.self_attn/cache']
              as Map<String, dynamic>;
      length = (heard['shape'] as List)[2] as int;
      final [from as int, to as int] = heard['data_offsets'] as List;
      // A copy, as the numbers in the file need not start at a round place.
      final bytes = file.sublist(8 + header + from, 8 + header + to);
      layers.add(bytes.buffer.asFloat32List());
    }
    return PocketVoice._(length, layers);
  }

  /// The file of a voice, from what each layer remembers of it.
  static Uint8List encode(List<Float32List> memories) {
    const each = 2 * _heads * _headSize;
    var at = 0;
    final header = utf8.encode(
      jsonEncode({
        for (final (layer, memory) in memories.indexed)
          'transformer.layers.$layer.self_attn/cache': {
            'dtype': 'F32',
            'shape': [2, 1, memory.length ~/ each, _heads, _headSize],
            'data_offsets': [at, at += memory.lengthInBytes],
          },
      }),
    );
    final length = ByteData(8)..setUint64(0, header.length, Endian.little);
    final file = BytesBuilder()
      ..add(length.buffer.asUint8List())
      ..add(header);
    for (final memory in memories) {
      file.add(Uint8List.sublistView(memory));
    }
    return file.takeBytes();
  }

  /// The same voice, heard for its first [moments] only.
  PocketVoice cutTo(int moments) {
    const each = _heads * _headSize;
    return PocketVoice._(moments, [
      for (final heard in _memories)
        Float32List(2 * moments * each)
          ..setRange(0, moments * each, heard)
          ..setRange(moments * each, 2 * moments * each, heard, length * each),
    ]);
  }

  /// How many moments the voice was heard for.
  final int length;

  /// For each layer the keys of all moments, then their values.
  final List<Float32List> _memories;

  /// The memory of one [layer] with room for [moments] in all.
  Float32List layer(int layer, int moments) {
    const each = _heads * _headSize;
    final heard = _memories[layer];
    return Float32List(2 * moments * each)
      ..setRange(0, length * each, heard)
      ..setRange(
        moments * each,
        (moments + length) * each,
        heard,
        length * each,
      );
  }
}

/// The model says in its [file] that its memory holds 1000 moments, though it
/// works with any number. Copying all of that took most of the time, so the
/// file is made to leave the number open. That changes three bytes at each of
/// a few places, once: they say "x" where they said 1000.
void letMemoryVary(File file) {
  // Two times 1000 moments of 16 times 64 numbers, as an ONNX file says it.
  const before = [10, 2, 8, 2, 10, 2, 8, 1, 10, 3];
  const thousand = [8, 0xe8, 7];
  const open = [0x12, 1, 0x78];
  const after = [10, 2, 8, 16, 10, 2, 8, 64];
  const whole = [...before, ...thousand, ...after];

  final access = file.openSync(mode: FileMode.append);
  try {
    // They are after the numbers of the model, in the last part of the file.
    final from = max(0, access.lengthSync() - (1 << 20));
    access.setPositionSync(from);
    final end = access.readSync(1 << 20);
    for (var at = 0; at + whole.length <= end.length; at++) {
      var same = 0;
      while (same < whole.length && end[at + same] == whole[same]) {
        same++;
      }
      if (same < whole.length) continue;
      access
        ..setPositionSync(from + at + before.length)
        ..writeFromSync(open);
    }
  } finally {
    access.closeSync();
  }
}
