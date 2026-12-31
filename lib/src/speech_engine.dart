import 'dart:typed_data';

import 'chatterbox/chatterbox_engine.dart';
import 'english/accent.dart';
import 'english/pronouncer.dart';
import 'files/model_store.dart';
import 'files/speech_model.dart';
import 'kokoro/kokoro_engine.dart';
import 'phonon/phonon_engine.dart';
import 'pocket/pocket_engine.dart';
import 'runtime/neural_runtime.dart';
import 'runtime/onnx_runtime.dart';
import 'supertonic/supertonic_engine.dart';

/// A preset voice of a model.
class SpeechVoice {
  const SpeechVoice(this.id, this.name, {this.description, this.accent});

  /// What the model calls it, such as `af_heart`. Stable, so apps save this.
  final String id;

  /// What people see, such as "Heart, US female".
  final String name;

  /// What it sounds like, in a sentence or two.
  final String? description;

  /// The accent its words are looked up in, for a model that reads sound
  /// symbols.
  final EnglishAccent? accent;
}

/// Mono audio, each sample between -1 and 1.
class SpeechAudio {
  const SpeechAudio(this.samples, this.sampleRate);

  final Float32List samples;
  final int sampleRate;

  Duration get duration => Duration(
    microseconds: samples.length * Duration.microsecondsPerSecond ~/ sampleRate,
  );
}

/// Turns a sentence into audio: a model on the device ([SpeechEngine]) or one
/// that a service runs.
abstract class SpeechMaker {
  /// Whether the voice can be made faster or slower.
  bool get hasSpeed;

  /// Whether [text] fits in one run of the model when [voice] reads it.
  /// Longer text has to be cut before [speak].
  bool fits(String text, {required String voice});

  /// Whether the voice stops at an ellipsis, a dash and a semicolon. One that
  /// runs on is given the text up to them alone, so that there is a rest.
  bool get stopsAtEllipsis;

  /// Whether a short sentence, or a part of a longer one, sounds whole when it
  /// is read by itself. Each then is, and the rests between them are exactly
  /// as long as they should be. For the others short ones are read together,
  /// and the rests inside have to be found in the sound.
  bool get readsApart;

  /// Whether the voice reads best with a few sentences at a time, as many as
  /// fit, and rests between them by itself as it should.
  bool get readsPassages;

  /// Whether each take is said a little differently, as a person would.
  bool get variesByTake;

  /// What [voice] is given to read for [text]: other sounds for a word are
  /// other audio, though the text is the same.
  String soundOf(String text, {required String voice});

  /// Whether [speak] has the audio of this at hand, and needn't make it.
  bool remembers(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  });

  /// Makes the audio of one sentence, or null when nothing in it can be read
  /// aloud. A [speed] of 1 is the model's normal pace, and the only one of a
  /// model without [hasSpeed]; some keep to a narrower range
  /// ([SpeechModel.slowest], [SpeechModel.fastest]). [steps] is how many times a model that refines
  /// its sound does so, null for the model's usual number
  /// ([SpeechModel.usualSteps]); the other models don't use it. Another [take]
  /// is another reading of the same, from a maker that [variesByTake].
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  });
}

/// A loaded voice model. Every model is used through this, whatever it needs
/// inside, so an app can switch between them freely.
abstract class SpeechEngine implements SpeechMaker {
  @override
  bool get readsApart => false;

  @override
  bool get readsPassages => false;

  /// Opens [model] from the files [store] has downloaded.
  ///
  /// [threads] limits how many processor threads it uses; null leaves that
  /// to the runtime. [pronouncers] is needed by the models that read sound
  /// symbols ([SpeechModel.needsPronouncer]): one for each accent among the
  /// voices that will be used.
  static Future<SpeechEngine> open(
    SpeechModel model,
    ModelStore store, {
    Map<EnglishAccent, EnglishPronouncer> pronouncers = const {},
    int? threads,
    NeuralRuntime runtime = const OnnxNeuralRuntime(),
  }) async {
    final directory = store.directoryOf(model);
    switch (model.kind) {
      case SpeechModelKind.kokoro:
        if (pronouncers.isEmpty) {
          throw ArgumentError.value(
            pronouncers,
            'pronouncers',
            '${model.name} needs one',
          );
        }
        return KokoroEngine.open(
          model,
          directory,
          pronouncers: pronouncers,
          runtime: runtime,
          threads: threads,
        );
      case SpeechModelKind.chatterbox:
        return ChatterboxEngine.open(
          model,
          directory,
          runtime: runtime,
          threads: threads,
        );
      case SpeechModelKind.phonon:
        return PhononEngine.open(
          model,
          directory,
          runtime: runtime,
          threads: threads,
        );
      case SpeechModelKind.pocket:
        return PocketEngine.open(
          model,
          directory,
          runtime: runtime,
          threads: threads,
        );
      case SpeechModelKind.supertonic:
        return SupertonicEngine.open(
          model,
          directory,
          runtime: runtime,
          threads: threads,
        );
    }
  }

  SpeechModel get model;

  @override
  bool get hasSpeed => model.hasSpeed;

  @override
  String soundOf(String text, {required String voice}) => text;

  @override
  bool remembers(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) => false;

  /// Frees the model's memory. The engine can't be used afterwards.
  Future<void> close();
}
