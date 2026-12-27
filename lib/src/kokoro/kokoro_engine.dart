import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../english/pronouncer.dart';
import '../files/speech_model.dart';
import '../runtime/neural_runtime.dart';
import '../speech_engine.dart';
import 'kokoro_symbols.dart';

const _sampleRate = 24000;

/// A voice is one row of this many numbers for each length of text.
const _styleSize = 256;

/// Kokoro takes sound symbols, a voice and a speed, and gives the audio in
/// one run.
class KokoroEngine implements SpeechEngine {
  KokoroEngine._(
    this.model,
    this._directory,
    this._pronouncer,
    this._runtime,
    this._network,
  );

  static Future<KokoroEngine> open(
    SpeechModel model,
    Directory directory, {
    required EnglishPronouncer pronouncer,
    required NeuralRuntime runtime,
    int? threads,
  }) async => KokoroEngine._(
    model,
    directory,
    pronouncer,
    runtime,
    await runtime.open(
      p.join(directory.path, model.mainFile),
      threads: threads,
    ),
  );

  @override
  final SpeechModel model;
  final Directory _directory;
  final EnglishPronouncer _pronouncer;
  final NeuralRuntime _runtime;
  final NeuralModel _network;
  final _voices = <String, Float32List>{};

  @override
  bool get stopsAtEllipsis => false;

  @override
  bool fits(String text) =>
      _pronouncer.pronounce(text).symbols.runes.length <= kokoroMaxSymbols;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) async {
    final symbols = _pronouncer.pronounce(text).symbols;
    if (!symbols.contains(RegExp(r'\p{L}', unicode: true))) return null;
    final tokens = kokoroTokens(symbols);
    if (tokens.length > kokoroMaxSymbols) {
      throw ArgumentError.value(text, 'text', 'Too long for one run');
    }
    final styles = _voices[voice] ??= await _loadVoice(voice);
    final row = tokens.length * _styleSize;
    final inputs = {
      // A zero marks the start and the end.
      'input_ids': await _runtime.integers(
        Int64List(tokens.length + 2)..setAll(1, tokens),
        [1, tokens.length + 2],
      ),
      'style': await _runtime.floats(styles.sublist(row, row + _styleSize), [
        1,
        _styleSize,
      ]),
      'speed': await _runtime.floats(Float32List.fromList([speed]), [1]),
    };
    var outputs = const <String, Tensor>{};
    try {
      outputs = await _network.run(inputs);
      return SpeechAudio(await outputs.values.single.toFloats(), _sampleRate);
    } finally {
      await inputs.values.followedBy(outputs.values).dispose();
    }
  }

  Future<Float32List> _loadVoice(String voice) async {
    final bytes = await File(
      p.join(_directory.path, 'voices', '$voice.bin'),
    ).readAsBytes();
    return bytes.buffer.asFloat32List(
      bytes.offsetInBytes,
      bytes.lengthInBytes ~/ 4,
    );
  }

  @override
  Future<void> close() => _network.close();
}
