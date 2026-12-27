import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_speech/local_speech.dart';
import 'package:local_speech/src/chatterbox/chatterbox_text.dart';
import 'package:local_speech/src/chatterbox/sound_picker.dart';
import 'package:local_speech/src/runtime/neural_runtime.dart';
import 'package:local_speech/src/supertonic/supertonic_text.dart';
import 'package:path/path.dart' as p;

class _Tensor implements Tensor {
  _Tensor(this.values, this.runtime) {
    runtime.held++;
  }

  final List<num> values;
  final _Runtime runtime;

  @override
  Future<Float32List> toFloats() async =>
      Float32List.fromList([for (final value in values) value.toDouble()]);

  @override
  Future<List<int>> toIntegers() async => [
    for (final value in values) value.toInt(),
  ];

  @override
  Future<void> dispose() async => runtime.held--;
}

class _Runtime implements NeuralRuntime {
  int held = 0;
  final runs = <(String, Map<String, List<num>>)>[];

  /// What a model gives back, by its file name.
  final answers = <String, List<num>>{};

  /// The same for a model that has named outputs or answers to its inputs.
  final replies =
      <String, Map<String, List<num>> Function(Map<String, List<num>>)>{};

  @override
  Future<NeuralModel> open(String path, {int? threads}) async =>
      _Model(p.basename(path), this);

  @override
  Future<Tensor> floats(Float32List values, List<int> shape) async {
    expect(values.length, shape.reduce((a, b) => a * b));
    return _Tensor(values, this);
  }

  @override
  Future<Tensor> integers(Int64List values, List<int> shape) async {
    expect(values.length, shape.reduce((a, b) => a * b));
    return _Tensor(values, this);
  }
}

class _Model implements NeuralModel {
  _Model(this.name, this.runtime);

  final String name;
  final _Runtime runtime;

  @override
  Future<Map<String, Tensor>> run(Map<String, Tensor> inputs) async {
    runtime.runs.add((
      name,
      inputs.map((key, value) => MapEntry(key, (value as _Tensor).values)),
    ));
    if (runtime.replies[name] case final reply?) {
      return reply(
        runtime.runs.last.$2,
      ).map((name, values) => MapEntry(name, _Tensor(values, runtime)));
    }
    return {
      'out': _Tensor(runtime.answers[name] ?? [0], runtime),
    };
  }

  @override
  Future<void> close() async {}
}

void main() {
  late Directory root;
  late _Runtime runtime;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('engines');
    runtime = _Runtime();
  });
  tearDown(() => root.delete(recursive: true));

  Future<void> write(String path, List<int> bytes) async {
    final file = File(p.join(root.path, path));
    await file.create(recursive: true);
    await file.writeAsBytes(bytes);
  }

  test('Kokoro gets the symbols and the voice for a text that long', () async {
    // Each row of the voice holds its own number.
    final voice = Float32List(510 * 256);
    for (var i = 0; i < voice.length; i++) {
      voice[i] = (i ~/ 256).toDouble();
    }
    await write('kokoro/voices/af_heart.bin', voice.buffer.asUint8List());
    runtime.answers['model.onnx'] = [0.1, 0.2];
    final engine = await SpeechEngine.open(
      SpeechModel.kokoro,
      ModelStore(root),
      pronouncers: const {
        EnglishAccent.american: EnglishPronouncer(
          EnglishDictionary({'cat': 'kˈæt'}, {}),
        ),
      },
      runtime: runtime,
    );

    final audio = await engine.speak('cat.', voice: 'af_heart', speed: 1.5);

    final (_, inputs) = runtime.runs.single;
    expect(inputs['input_ids'], [0, 53, 156, 72, 62, 4, 0]);
    expect(inputs['style'], everyElement(5));
    expect(inputs['speed'], [1.5]);
    expect(audio!.sampleRate, 24000);
    expect(audio.samples, hasLength(2));
    expect(runtime.held, 0, reason: 'everything is given back');

    expect(await engine.speak('Aldric!', voice: 'af_heart'), isNull);
    // Only an American pronouncer was given.
    await expectLater(
      engine.speak('cat.', voice: 'bf_emma'),
      throwsA(isA<StateError>()),
    );
  });

  test('Supertonic refines noise of the right length in five steps', () async {
    final characters = List.filled(65536, -1);
    for (var i = 32; i < 127; i++) {
      characters[i] = i;
    }
    await write(
      'supertonic-3/onnx/unicode_indexer.json',
      utf8.encode(jsonEncode(characters)),
    );
    await write(
      'supertonic-3/onnx/tts.json',
      utf8.encode(
        '{"ae": {"sample_rate": 100, "base_chunk_size": 5}, '
        '"ttl": {"chunk_compress_factor": 2, "latent_dim": 3}}',
      ),
    );
    await write(
      'supertonic-3/voice_styles/F1.json',
      utf8.encode(
        '{"style_ttl": {"data": [[[1, 2]]], "dims": [1, 1, 2]}, '
        '"style_dp": {"data": [[[3]]], "dims": [1, 1, 1]}}',
      ),
    );
    runtime.answers['duration_predictor.onnx'] = [2.1];
    runtime.answers['vocoder.onnx'] = List.filled(210, 0.5);
    final engine = await SpeechEngine.open(
      SpeechModel.supertonic3,
      ModelStore(root),
      runtime: runtime,
    );

    final audio = await engine.speak('Hi', voice: 'F1');

    expect(runtime.runs.first.$2['text_ids'], '<en>Hi.</en>'.codeUnits);
    final steps = [
      for (final (name, inputs) in runtime.runs)
        if (name == 'vector_estimator.onnx') inputs,
    ];
    expect(
      [for (final step in steps) step['current_step']!.single],
      [
        0, 1, 2, 3, 4, //
      ],
    );
    // 2.1 s at the makers' pace of 1.05 is 2 s, so 200 samples in 20 frames.
    expect(steps.first['noisy_latent'], hasLength(6 * 20));
    expect(audio!.samples.length, closeTo(200, 1));
    expect(runtime.held, 0, reason: 'everything is given back');

    runtime.runs.clear();
    await SpeechReader(engine).read('Hi', voice: 'F1', steps: 2).drain<void>();
    expect(
      [
        for (final (name, inputs) in runtime.runs)
          if (name == 'vector_estimator.onnx')
            (inputs['current_step']!.single, inputs['total_step']!.single),
      ],
      [(0, 2), (1, 2)],
      reason: 'fewer steps when asked',
    );
  });

  test('Supertonic gets tidy text without anything it takes as a command', () {
    expect(
      supertonicText('“Wait”—he said… <laugh> 😀 at [once]'),
      '<en>"Wait", he said... laugh at once.</en>',
    );
  });

  test('Chatterbox picks sound after sound until the voice ends', () async {
    await write('chatterbox-turbo/tokenizer.json', utf8.encode(_tokenizer));
    await write(
      'chatterbox-turbo/voices/default.wav',
      wavBytes(SpeechAudio(Float32List(4), 24000)),
    );
    // Two numbers for each token, the token itself first.
    runtime.replies['embed_tokens_q4.onnx'] = (inputs) => {
      'inputs_embeds': [
        for (final token in inputs['input_ids']!) ...[token, 0],
      ],
    };
    runtime.replies['speech_encoder_q4.onnx'] = (_) => {
      'audio_features': [-1, -1],
      'audio_tokens': [11, 12],
      'speaker_embeddings': [21],
      'speaker_features': [31],
    };
    const sounds = [500, 600, 6562];
    var step = 0;
    runtime.replies['language_model_q4.onnx'] = (inputs) {
      final length = inputs['position_ids']!.length;
      final scores = List.filled(6563 * length, 0.0);
      scores[6563 * (length - 1) + sounds[step++]] = 100;
      return {
        'logits': scores,
        for (var layer = 0; layer < 24; layer++)
          for (final part in ['key', 'value']) 'present.$layer.$part': [step],
      };
    };
    runtime.answers['conditional_decoder_q4.onnx'] = [0.1, 0.2, 0.3];
    final engine = await SpeechEngine.open(
      SpeechModel.chatterboxTurbo,
      ModelStore(root),
      runtime: runtime,
    );

    final audio = await engine.speak('hi', voice: 'default');

    final steps = [
      for (final (name, inputs) in runtime.runs)
        if (name == 'language_model_q4.onnx') inputs,
    ];
    // The speaker's manner, "Hi." and the end marks, then each sound alone.
    expect(steps[0]['inputs_embeds'], [-1, -1, 7, 0, 2, 0, 9, 0, 9, 0]);
    expect(steps[1]['inputs_embeds'], [500, 0]);
    expect(steps[2]['inputs_embeds'], [600, 0]);
    expect(steps[2]['position_ids'], [6]);
    expect(steps[2]['attention_mask'], hasLength(7));
    expect(steps[2]['past_key_values.23.value'], [2]);
    final (_, decoded) = runtime.runs.last;
    expect(decoded['speech_tokens'], [11, 12, 500, 600, 4299, 4299, 4299]);
    expect(decoded['speaker_features'], [31]);
    expect(audio!.samples, hasLength(3));

    await engine.close();
    expect(runtime.held, 0, reason: 'everything is given back');
  });

  test('Chatterbox splits words into the pieces it knows', () {
    final tokenizer = ChatterboxTokenizer.decode(_tokenizer);
    expect(tokenizer.encode('Hi.'), [7, 2, 9, 9]);
    expect(tokenizer.encode('H[laugh]i i'), [0, 8, 1, 3, 1, 9, 9]);
  });

  test('Chatterbox gets text that starts and ends like a sentence', () {
    expect(chatterboxText('“wait—” she said—oh…'), '"wait," she said, oh...');
    expect(chatterboxText('two  words'), 'Two words.');
  });

  test('sounds are picked by chance among the likely ones', () {
    final scores = Float32List(100)
      ..[3] = 20
      ..[4] = 20;
    final picker = SoundPicker(Random(1));
    final picked = {for (var i = 0; i < 50; i++) picker.pick(scores)};
    expect(picked, {3, 4});
  });
}

/// Knows the letters "H", "i" and ".", and "Hi" as one piece.
const _tokenizer = '''
{"model": {"vocab": {"H": 0, "i": 1, ".": 2, "Ġ": 3, "Hi": 7},
           "merges": ["H i"]},
 "added_tokens": [{"id": 8, "content": "[laugh]"},
                  {"id": 9, "content": "<|endoftext|>"}]}
''';
