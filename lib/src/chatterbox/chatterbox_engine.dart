import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../files/speech_model.dart';
import '../runtime/neural_runtime.dart';
import '../speech_engine.dart';
import 'chatterbox_text.dart';
import 'sound_picker.dart';

const _sampleRate = 24000;

/// Longer texts are cut, as the voice drifts in very long runs.
const _maxCharacters = 300;

// The model's numbers for the start and the end of the speech, and silence.
const _start = 6561;
const _stop = 6562;
const _silence = 4299;

const _layers = 24;
const _heads = 16;
const _headSize = 64;

/// Chatterbox Turbo reads plain text in a voice it is given a recording of.
/// It makes the speech one short sound after another, each picked with all
/// before it in mind, and turns the row of sounds into audio at the end.
class ChatterboxEngine extends SpeechEngine {
  ChatterboxEngine._(
    this.model,
    this._directory,
    this._runtime,
    this._threads,
    this._tokenizer,
    this._embedder,
    this._speaker,
    this._decoder,
  );

  static Future<ChatterboxEngine> open(
    SpeechModel model,
    Directory directory, {
    required NeuralRuntime runtime,
    int? threads,
  }) async {
    final path = p.join(directory.path, 'tokenizer.json');
    final tokenizer = await Isolate.run(
      () => ChatterboxTokenizer.decode(File(path).readAsStringSync()),
    );
    final networks = <NeuralModel>[];
    try {
      for (final name in [
        'embed_tokens',
        'language_model',
        'conditional_decoder',
      ]) {
        networks.add(
          await runtime.open(_network(directory, name), threads: threads),
        );
      }
    } catch (_) {
      for (final network in networks) {
        await network.close();
      }
      rethrow;
    }
    return ChatterboxEngine._(
      model,
      directory,
      runtime,
      threads,
      tokenizer,
      networks[0],
      networks[1],
      networks[2],
    );
  }

  static String _network(Directory directory, String name) =>
      p.join(directory.path, 'onnx', '${name}_q4.onnx');

  @override
  final SpeechModel model;
  final Directory _directory;
  final NeuralRuntime _runtime;
  final int? _threads;
  final ChatterboxTokenizer _tokenizer;
  final NeuralModel _embedder;
  final NeuralModel _speaker;
  final NeuralModel _decoder;
  final _voices = <String, _Voice>{};

  /// What the model takes in for each sound. Asked for once, as a call for
  /// every sound on its own would take longer than the sound does.
  Float32List? _soundTable;

  @override
  bool get stopsAtEllipsis => false;

  @override
  bool fits(String text, {required String voice}) =>
      text.length <= _maxCharacters;

  @override
  bool get variesByTake => true;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) async {
    if (!text.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) return null;
    final tidy = chatterboxText(text);
    final speaker = _voices[voice] ??= await _loadVoice(voice);
    final sounds = await _sounds(tidy, speaker, take);
    if (sounds.isEmpty) return null;

    final tokens = [
      ...speaker.recorded,
      ...sounds,
      ...List.filled(3, _silence),
    ];
    final input = await _runtime.integers(Int64List.fromList(tokens), [
      1,
      tokens.length,
    ]);
    var outputs = const <String, Tensor>{};
    try {
      outputs = await _decoder.run({
        'speech_tokens': input,
        'speaker_embeddings': speaker.embedding,
        'speaker_features': speaker.features,
      });
      return SpeechAudio(await outputs.values.first.toFloats(), _sampleRate);
    } finally {
      await [input, ...outputs.values].dispose();
    }
  }

  /// The row of sounds that says [text].
  Future<List<int>> _sounds(String text, _Voice voice, int take) async {
    // The same chances every time, so a take always sounds the same.
    final picker = SoundPicker(Random(1 + take))..use(_start);
    final sounds = <int>[];
    // Far more than any text needs. It stops a voice that doesn't find the
    // end by itself.
    final most = 75 + text.length * 4;

    final (words, size) = await _embed(_tokenizer.encode(text));
    final table = _soundTable ??= (await _embed([
      for (var sound = 0; sound <= _stop; sound++) sound,
    ], alone: true)).$1;
    var heard = Float32List(voice.manner.length + words.length)
      ..setAll(0, voice.manner)
      ..setAll(voice.manner.length, words);
    var place = 0;
    var memory = <String, Tensor>{
      for (var layer = 0; layer < _layers; layer++)
        for (final part in ['key', 'value'])
          'past_key_values.$layer.$part': await _runtime.floats(
            Float32List(0),
            [1, _heads, 0, _headSize],
          ),
    };
    try {
      while (sounds.length < most) {
        final length = heard.length ~/ size;
        final end = place + length;
        final [embeds, mask, positions] = await Future.wait([
          _runtime.floats(heard, [1, length, size]),
          _runtime.integers(Int64List(end)..fillRange(0, end, 1), [1, end]),
          _runtime.integers(
            Int64List.fromList([for (var i = place; i < end; i++) i]),
            [1, length],
          ),
        ]);
        final inputs = {
          'inputs_embeds': embeds,
          'attention_mask': mask,
          'position_ids': positions,
        };
        final Map<String, Tensor> outputs;
        try {
          outputs = await _speaker.run({...inputs, ...memory});
        } finally {
          _letGo(inputs.values);
        }
        final old = memory;
        final scores = outputs.remove('logits')!;
        memory = outputs.map(
          (name, tensor) =>
              MapEntry(name.replaceFirst('present', 'past_key_values'), tensor),
        );
        final Float32List all;
        try {
          all = await scores.toFloats();
        } finally {
          _letGo([...old.values, scores]);
        }
        final last = all.length ~/ length;
        final sound = picker.pick(
          Float32List.sublistView(all, all.length - last),
        );
        if (sound == _stop) break;
        if (sound < _start) sounds.add(sound);
        heard = table.sublist(sound * size, (sound + 1) * size);
        place = end;
      }
    } finally {
      _letGo(memory.values);
      await Future.wait(_leaving);
      _leaving.clear();
    }
    return sounds;
  }

  /// Gives [tensors] back without waiting for it, which would hold up every
  /// sound.
  void _letGo(Iterable<Tensor> tensors) => _leaving.add(tensors.dispose());
  final _leaving = <Future<void>>[];

  /// [tokens] as the model takes them in, and how many numbers each became.
  /// The model takes the last of a row for a sound and those before it for
  /// text, so sounds are asked for [alone], each in a row of its own.
  Future<(Float32List, int)> _embed(
    List<int> tokens, {
    bool alone = false,
  }) async {
    final input = await _runtime.integers(Int64List.fromList(tokens), [
      if (alone) ...[tokens.length, 1] else ...[1, tokens.length],
    ]);
    var outputs = const <String, Tensor>{};
    try {
      outputs = await _embedder.run({'input_ids': input});
      final values = await outputs.values.single.toFloats();
      return (values, values.length ~/ tokens.length);
    } finally {
      await [input, ...outputs.values].dispose();
    }
  }

  /// Listens to the recording of [voice]. The network that does so is only
  /// needed for this, so it doesn't stay in memory.
  Future<_Voice> _loadVoice(String voice) async {
    final recording = _samples(
      await File(p.join(_directory.path, 'voices', '$voice.wav')).readAsBytes(),
    );
    final listener = await _runtime.open(
      _network(_directory, 'speech_encoder'),
      threads: _threads,
    );
    final input = await _runtime.floats(recording, [1, recording.length]);
    try {
      final outputs = await listener.run({'audio_values': input});
      final manner = outputs['audio_features']!;
      final recorded = outputs['audio_tokens']!;
      try {
        return _Voice(
          manner: await manner.toFloats(),
          recorded: await recorded.toIntegers(),
          embedding: outputs['speaker_embeddings']!,
          features: outputs['speaker_features']!,
        );
      } finally {
        await [manner, recorded].dispose();
      }
    } finally {
      await input.dispose();
      await listener.close();
    }
  }

  /// The samples of a WAV file that holds 32-bit decimals, as the recordings
  /// that come with the model do.
  static Float32List _samples(Uint8List wav) {
    final data = ByteData.sublistView(wav);
    for (var at = 12; at + 8 <= wav.length;) {
      final name = String.fromCharCodes(wav, at, at + 4);
      final length = data.getUint32(at + 4, Endian.little);
      if (name == 'data') {
        final count = min(length, wav.length - at - 8) ~/ 4;
        return Float32List.fromList([
          for (var i = 0; i < count; i++)
            data.getFloat32(at + 8 + i * 4, Endian.little),
        ]);
      }
      at += 8 + length + length % 2;
    }
    throw const FormatException('No sound in the recording');
  }

  @override
  Future<void> close() async {
    for (final voice in _voices.values) {
      await [voice.embedding, voice.features].dispose();
    }
    for (final network in [_embedder, _speaker, _decoder]) {
      await network.close();
    }
  }
}

/// What the model took from a recording.
class _Voice {
  const _Voice({
    required this.manner,
    required this.recorded,
    required this.embedding,
    required this.features,
  });

  /// How the speaker talks, put before the text.
  final Float32List manner;

  /// The recording as a row of sounds, which the audio goes on from.
  final List<int> recorded;
  final Tensor embedding;
  final Tensor features;
}
