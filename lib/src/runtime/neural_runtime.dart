import 'dart:typed_data';

/// What the engines need from the library that runs the models. Kept this
/// small so the library can be changed without touching the engines, and so
/// tests can stand in for it.
abstract class NeuralRuntime {
  Future<NeuralModel> open(String path, {int? threads});

  Future<Tensor> floats(Float32List values, List<int> shape);

  Future<Tensor> integers(Int64List values, List<int> shape);

  Future<Tensor> flags(List<bool> values, List<int> shape);
}

abstract class NeuralModel {
  /// Runs the model on [inputs] and returns its outputs by name. The caller
  /// disposes both.
  Future<Map<String, Tensor>> run(Map<String, Tensor> inputs);

  Future<void> close();
}

/// Numbers held by the runtime, outside Dart's memory, until [dispose]. One
/// model's output can go straight into the next without being copied here.
abstract class Tensor {
  Future<Float32List> toFloats();

  Future<List<int>> toIntegers();

  Future<void> dispose();
}

extension DisposeTensors on Iterable<Tensor> {
  Future<void> dispose() => Future.wait([for (final t in this) t.dispose()]);
}
