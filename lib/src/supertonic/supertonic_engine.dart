import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../files/speech_model.dart';
import '../runtime/neural_runtime.dart';
import '../speech_engine.dart';
import 'supertonic_text.dart';

/// The longest text its makers give it in one run, in characters.
const _maxCharacters = 300;

/// The pace its makers use as the normal one.
const _normalSpeed = 1.05;

/// Supertonic 3 reads plain text. It works out how long the sentence takes,
/// starts from noise of that length and refines it step by step into sound.
class SupertonicEngine extends SpeechEngine {
  SupertonicEngine._(
    this.model,
    this._directory,
    this._runtime,
    this._characters,
    this._settings,
    this._duration,
    this._textEncoder,
    this._refiner,
    this._vocoder,
  );

  static Future<SupertonicEngine> open(
    SpeechModel model,
    Directory directory, {
    required NeuralRuntime runtime,
    int? threads,
  }) async {
    String path(String name) => p.join(directory.path, 'onnx', name);
    final characters =
        jsonDecode(await File(path('unicode_indexer.json')).readAsString())
            as List;
    final settings =
        jsonDecode(await File(path('tts.json')).readAsString())
            as Map<String, dynamic>;
    final networks = <NeuralModel>[];
    try {
      for (final name in [
        'duration_predictor',
        'text_encoder',
        'vector_estimator',
        'vocoder',
      ]) {
        networks.add(await runtime.open(path('$name.onnx'), threads: threads));
      }
    } catch (_) {
      for (final network in networks) {
        await network.close();
      }
      rethrow;
    }
    return SupertonicEngine._(
      model,
      directory,
      runtime,
      Int32List.fromList(characters.cast<int>()),
      _Settings.fromJson(settings),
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

  /// The model's number for each character, -1 for those it can't read.
  final Int32List _characters;
  final _Settings _settings;
  final NeuralModel _duration;
  final NeuralModel _textEncoder;
  final NeuralModel _refiner;
  final NeuralModel _vocoder;
  final _voices = <String, _Style>{};

  @override
  bool get stopsAtEllipsis => true;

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
    final rounds = steps ?? model.usualSteps!;
    if (rounds < 1) throw RangeError.range(rounds, 1, null, 'steps');
    if (!text.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) return null;
    final ids = [
      for (final unit in supertonicText(text).codeUnits)
        if (_characters[unit] >= 0) _characters[unit],
    ];
    final style = _voices[voice] ??= await _loadVoice(voice);

    final held = <Tensor>[];
    Future<Tensor> hold(Future<Tensor> tensor) async {
      final value = await tensor;
      held.add(value);
      return value;
    }

    Future<Tensor> run(NeuralModel network, Map<String, Tensor> inputs) async {
      final outputs = await network.run(inputs);
      held.addAll(outputs.values);
      return outputs.values.first;
    }

    try {
      final textIds = await hold(
        _runtime.integers(Int64List.fromList(ids), [1, ids.length]),
      );
      final textMask = await hold(_ones([1, 1, ids.length]));
      final voiceStyle = await hold(
        _runtime.floats(style.sound, style.soundShape),
      );
      final duration = await run(_duration, {
        'text_ids': textIds,
        'style_dp': await hold(_runtime.floats(style.pace, style.paceShape)),
        'text_mask': textMask,
      });
      final seconds =
          (await duration.toFloats()).first / (speed * _normalSpeed);
      final samples = (seconds * _settings.sampleRate).floor();
      if (samples <= 0) return null;

      final encoded = await run(_textEncoder, {
        'text_ids': textIds,
        'style_ttl': voiceStyle,
        'text_mask': textMask,
      });
      final length = (samples / _settings.samplesPerFrame).ceil();
      var sound = await hold(
        _runtime.floats(_noise(_settings.channels * length, take), [
          1,
          _settings.channels,
          length,
        ]),
      );
      final soundMask = await hold(_ones([1, 1, length]));
      final total = await hold(_number(rounds));
      for (var step = 0; step < rounds; step++) {
        sound = await run(_refiner, {
          'noisy_latent': sound,
          'text_emb': encoded,
          'style_ttl': voiceStyle,
          'text_mask': textMask,
          'latent_mask': soundMask,
          'current_step': await hold(_number(step)),
          'total_step': total,
        });
      }
      final audio = await (await run(_vocoder, {'latent': sound})).toFloats();
      return SpeechAudio(
        audio.sublist(0, min(samples, audio.length)),
        _settings.sampleRate,
      );
    } finally {
      await held.dispose();
    }
  }

  Future<Tensor> _ones(List<int> shape) => _runtime.floats(
    Float32List(shape.last)..fillRange(0, shape.last, 1),
    shape,
  );

  Future<Tensor> _number(int value) =>
      _runtime.floats(Float32List.fromList([value.toDouble()]), [1]);

  /// The same noise every time, so a take sounds the same each time it
  /// is read.
  static Float32List _noise(int count, int take) {
    final random = Random(1 + take);
    final values = Float32List(count);
    for (var i = 0; i < count; i++) {
      values[i] =
          sqrt(-2 * log(1 - random.nextDouble())) *
          cos(2 * pi * random.nextDouble());
    }
    return values;
  }

  Future<_Style> _loadVoice(String voice) async {
    final file = File(p.join(_directory.path, 'voice_styles', '$voice.json'));
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    (Float32List, List<int>) read(String key) {
      final part = json[key] as Map<String, dynamic>;
      final values = <double>[];
      void collect(Object? value) {
        if (value is List) {
          value.forEach(collect);
        } else {
          values.add((value! as num).toDouble());
        }
      }

      collect(part['data']);
      return (Float32List.fromList(values), (part['dims'] as List).cast<int>());
    }

    final (sound, soundShape) = read('style_ttl');
    final (pace, paceShape) = read('style_dp');
    return _Style(sound, soundShape, pace, paceShape);
  }

  @override
  Future<void> close() async {
    for (final network in [_duration, _textEncoder, _refiner, _vocoder]) {
      await network.close();
    }
  }
}

class _Style {
  const _Style(this.sound, this.soundShape, this.pace, this.paceShape);

  final Float32List sound;
  final List<int> soundShape;
  final Float32List pace;
  final List<int> paceShape;
}

class _Settings {
  _Settings.fromJson(Map<String, dynamic> json)
    : this._(
        json['ae'] as Map<String, dynamic>,
        json['ttl'] as Map<String, dynamic>,
      );

  _Settings._(Map<String, dynamic> audio, Map<String, dynamic> text)
    : sampleRate = audio['sample_rate'] as int,
      samplesPerFrame =
          (audio['base_chunk_size'] as int) *
          (text['chunk_compress_factor'] as int),
      channels =
          (text['latent_dim'] as int) * (text['chunk_compress_factor'] as int);

  final int sampleRate;
  final int samplesPerFrame;
  final int channels;
}
