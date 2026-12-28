import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'neural_runtime.dart';

/// Runs models with ONNX Runtime, on the plugin's background thread, so the
/// app's window stays responsive.
class OnnxNeuralRuntime implements NeuralRuntime {
  const OnnxNeuralRuntime();

  @override
  Future<NeuralModel> open(String path, {int? threads}) async => _OnnxModel(
    await OnnxRuntime().createSession(
      path,
      options: OrtSessionOptions(intraOpNumThreads: threads),
    ),
  );

  @override
  Future<Tensor> floats(Float32List values, List<int> shape) async =>
      _OnnxTensor(await OrtValue.fromList(values, shape));

  @override
  Future<Tensor> integers(Int64List values, List<int> shape) async =>
      _OnnxTensor(await OrtValue.fromList(values, shape));

  @override
  Future<Tensor> flags(List<bool> values, List<int> shape) async =>
      _OnnxTensor(await OrtValue.fromList(values, shape));
}

class _OnnxModel implements NeuralModel {
  _OnnxModel(this._session);

  final OrtSession _session;

  @override
  Future<Map<String, Tensor>> run(Map<String, Tensor> inputs) async {
    final outputs = await _session.run({
      for (final MapEntry(:key, :value) in inputs.entries)
        key: (value as _OnnxTensor)._value,
    });
    return outputs.map((name, value) => MapEntry(name, _OnnxTensor(value)));
  }

  @override
  Future<void> close() => _session.close();
}

class _OnnxTensor implements Tensor {
  _OnnxTensor(this._value);

  final OrtValue _value;

  @override
  Future<Float32List> toFloats() async {
    final values = await _value.asFlattenedList();
    return values is Float32List
        ? values
        : Float32List.fromList([
            for (final value in values) (value as num).toDouble(),
          ]);
  }

  @override
  Future<List<int>> toIntegers() async => [
    for (final value in await _value.asFlattenedList()) (value as num).toInt(),
  ];

  @override
  Future<void> dispose() => _value.dispose();
}
