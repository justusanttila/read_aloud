import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_speech/local_speech.dart';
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
  Future<void> dispose() async => runtime.held--;
}

class _Runtime implements NeuralRuntime {
  int held = 0;
  final runs = <(String, Map<String, List<num>>)>[];

  /// What a model gives back, by its file name.
  final answers = <String, List<num>>{};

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
      pronouncer: const EnglishPronouncer(
        EnglishDictionary({'cat': 'kˈæt'}, {}),
      ),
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
}
