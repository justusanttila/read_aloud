import 'dart:typed_data';

import 'english/sentences.dart';
import 'rests.dart';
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

  /// The voice, without silence around it.
  final SpeechAudio audio;

  /// How long to wait before the next sentence.
  final Duration pauseAfter;

  /// How long the device took to make it.
  final Duration madeIn;
}

/// Reads a text of any length with [engine], a sentence at a time. Short
/// sentences are read together with their neighbours, and one too long for
/// the model is made in pieces, cut at commas.
class SpeechReader {
  const SpeechReader(this.engine);

  final SpeechEngine engine;

  /// The sentences of [text] as they are ready, in order. The next one is
  /// made while the last is with the listener. Pausing the subscription stops
  /// it after the sentence being made, and cancelling ends it there.
  ///
  /// [pauses] makes the rests at full stops, ellipses, dashes and paragraphs
  /// longer or shorter; 1 is the usual length.
  Stream<SpokenSentence> read(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    double pauses = 1,
  }) async* {
    // A faster voice rests less too.
    final restScale = engine.model.hasSpeed ? pauses / speed : pauses;
    bool fits(String text) => engine.fits(text, voice: voice);
    for (final sentence in joinShort(text, splitSentences(text), fits)) {
      final parts = engine.stopsAtEllipsis
          ? [sentence]
          : cutAtEllipses(text, sentence);
      final pieces = [for (final part in parts) ...cutToFit(text, part, fits)];
      for (final piece in pieces) {
        final watch = Stopwatch()..start();
        final audio = await engine.speak(
          withoutStackedQuotes(piece.of(text)),
          voice: voice,
          speed: speed,
          steps: steps,
        );
        watch.stop();
        if (audio == null) continue;
        yield SpokenSentence(
          start: piece.start,
          end: piece.end,
          audio: stretchRests(
            _withoutSilence(audio),
            piece.of(text),
            scale: restScale,
          ),
          pauseAfter: _pause(
            restScale *
                restAfter(text, piece, endsSentence: piece.end == sentence.end),
          ),
          madeIn: watch.elapsed,
        );
      }
    }
  }
}

/// The quiet left on each side of the voice. It counts as part of the rest.
const _edge = Duration(milliseconds: 40);

Duration _pause(double seconds) {
  final pause =
      Duration(
        microseconds: (seconds * Duration.microsecondsPerSecond).round(),
      ) -
      _edge * 2;
  return pause.isNegative ? Duration.zero : pause;
}

/// The models leave different amounts of silence around a sentence. Without
/// it the pauses are the same with every voice.
SpeechAudio _withoutSilence(SpeechAudio audio) {
  const quiet = 0.005;
  final samples = audio.samples;
  final margin =
      audio.sampleRate * _edge.inMilliseconds ~/ Duration.millisecondsPerSecond;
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
