import 'dart:typed_data';

import 'english/sentences.dart';
import 'speech_engine.dart';

/// One sentence, or a few short ones read together, made into audio.
class SpokenSentence {
  const SpokenSentence({
    required this.start,
    required this.end,
    required this.audio,
    required this.pauseAfter,
    required this.madeIn,
  });

  /// Where it is in the text that is read.
  final int start;
  final int end;

  /// The voice alone, without silence around it.
  final SpeechAudio audio;

  /// How long to wait before the next sentence.
  final Duration pauseAfter;

  /// How long the device took to make it.
  final Duration madeIn;
}

const _afterPiece = Duration(milliseconds: 120);
const _afterSentence = Duration(milliseconds: 200);
const _afterParagraph = Duration(milliseconds: 450);

/// Reads a text of any length with [engine], a sentence at a time. Short
/// sentences are read together with their neighbours, and one too long for
/// the model is made in pieces, cut at commas.
class SpeechReader {
  const SpeechReader(this.engine);

  final SpeechEngine engine;

  /// The sentences of [text] as they are ready, in order. The next one is
  /// made while the last is with the listener. Pausing the subscription stops
  /// it after the sentence being made, and cancelling ends it there.
  Stream<SpokenSentence> read(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) async* {
    for (final sentence in joinShort(text, splitSentences(text), engine.fits)) {
      final pieces = cutToFit(text, sentence, engine.fits);
      for (final piece in pieces) {
        final watch = Stopwatch()..start();
        final audio = await engine.speak(
          piece.of(text),
          voice: voice,
          speed: speed,
          steps: steps,
        );
        watch.stop();
        if (audio == null) continue;
        yield SpokenSentence(
          start: piece.start,
          end: piece.end,
          audio: _withoutSilence(audio),
          pauseAfter: switch (piece) {
            _ when piece.end != sentence.end => _afterPiece,
            _ when sentence.endsParagraph => _afterParagraph,
            _ => _afterSentence,
          },
          madeIn: watch.elapsed,
        );
      }
    }
  }
}

/// The models leave different amounts of silence around a sentence. Without
/// it the pauses are the same with every voice.
SpeechAudio _withoutSilence(SpeechAudio audio) {
  const quiet = 0.005;
  final samples = audio.samples;
  final margin = audio.sampleRate ~/ 25;
  final first = samples.indexWhere((sample) => sample.abs() > quiet);
  if (first < 0) return audio;
  final last = samples.lastIndexWhere((sample) => sample.abs() > quiet);
  final from = first < margin ? 0 : first - margin;
  final to = last + margin >= samples.length ? samples.length : last + margin;
  return SpeechAudio(
    Float32List.sublistView(samples, from, to),
    audio.sampleRate,
  );
}
