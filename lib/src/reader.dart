import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'crowd.dart';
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

  /// How long it took to make.
  final Duration madeIn;
}

/// Reads a text of any length with [engine], a sentence at a time. Short
/// sentences are read together with their neighbours, and one too long for
/// the model is made in pieces, cut at commas.
class SpeechReader {
  const SpeechReader(this.engine, {this.atOnce = 1});

  final SpeechMaker engine;

  /// How many sentences are made at the same time. A model on the device
  /// takes one after another; a service that answers slowly keeps up when it
  /// is asked for the next ones early.
  final int atOnce;

  /// The sentences of [text] as they are ready, in order. The next one is
  /// made while the last is with the listener. Pausing the subscription stops
  /// it after the sentence being made, and cancelling ends it there.
  ///
  /// [pauses] makes the rests at full stops, ellipses, dashes, wide gaps and
  /// paragraphs longer or shorter; 1 is the usual length.
  ///
  /// The voices in [crowd] together read what several people say at once: what
  /// stands in stacked quotes or beside "(4 people)", which is left out
  /// ([crowdFor] chooses them). Without any,
  /// [voice] reads that too.
  ///
  /// It starts at [from], and the sentences say where they are in all of
  /// [text].
  Stream<SpokenSentence> read(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    double pauses = 1,
    List<String> crowd = const [],
    int from = 0,
  }) async* {
    // A faster voice rests less too.
    final restScale = engine.hasSpeed ? pauses / speed : pauses;
    bool fits(String text) => engine.fits(text, voice: voice);
    final sentences = [
      for (final sentence in splitSentences(text.substring(from)))
        TextSentence(
          from + sentence.start,
          from + sentence.end,
          endsParagraph: sentence.endsParagraph,
        ),
    ];
    final ends = {for (final sentence in sentences) sentence.end};
    final pieces = [
      for (final (sentence, voices) in _bySpeakers(
        text,
        sentences,
        crowd.length < 2 ? const [] : crowdLinesIn(text),
        fits,
      ))
        for (final line in cutAtGaps(text, sentence))
          for (final part
              in engine.stopsAtEllipsis ? [line] : cutAtPauses(text, line))
            for (final piece in cutToFit(text, part, fits))
              (piece, voices: voices, endsSentence: ends.contains(piece.end)),
    ].iterator;

    Future<SpeechAudio?> speak(TextSentence piece, String voice) async {
      final part = withoutStackedQuotes(piece.of(text));
      final audio = await engine.speak(
        ends.contains(piece.end) || engine.stopsAtEllipsis
            ? part
            : withoutLastDash(part),
        voice: voice,
        speed: speed,
        steps: steps,
      );
      return audio == null ? null : _withoutSilence(audio);
    }

    Future<(SpeechAudio?, Duration)> make(TextSentence piece, int count) async {
      final watch = Stopwatch()..start();
      if (count == 1) return (await speak(piece, voice), watch.elapsed);
      final voices = crowd.take(count);
      final List<SpeechAudio?> made;
      if (atOnce > 1) {
        made = await Future.wait([
          for (final voice in voices) speak(piece, voice),
        ]);
      } else {
        made = [for (final voice in voices) await speak(piece, voice)];
      }
      final heard = made.nonNulls.toList();
      return (heard.isEmpty ? null : together(heard), watch.elapsed);
    }

    final making =
        Queue<
          (
            (TextSentence, {int voices, bool endsSentence}),
            Future<(SpeechAudio?, Duration)>,
          )
        >();
    while (true) {
      while (making.length < atOnce && pieces.moveNext()) {
        // One that fails is told of when its turn comes, if it does.
        final (piece, :voices, endsSentence: _) = pieces.current;
        making.add((pieces.current, make(piece, voices)..ignore()));
      }
      if (making.isEmpty) return;
      final ((piece, voices: _, :endsSentence), made) = making.removeFirst();
      final (audio, madeIn) = await made;
      if (audio == null) continue;
      yield SpokenSentence(
        start: piece.start,
        end: piece.end,
        audio: stretchRests(audio, piece.of(text), scale: restScale),
        pauseAfter: _pause(
          restScale * restAfter(text, piece, endsSentence: endsSentence),
        ),
        madeIn: madeIn,
      );
    }
  }
}

final _hasWords = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// [sentences], the short ones joined, with how many voices read each. What a
/// crowd says is cut from what is told around it.
List<(TextSentence, int voices)> _bySpeakers(
  String text,
  List<TextSentence> sentences,
  List<CrowdLine> crowds,
  bool Function(String piece) fits,
) {
  if (crowds.isEmpty) {
    return [
      for (final sentence in joinShort(text, sentences, fits)) (sentence, 1),
    ];
  }
  final notes = [for (final crowd in crowds) ?crowd.note];
  final parts = <(TextSentence, int voices)>[];
  final told = <TextSentence>[];
  void tell() {
    parts.addAll([for (final part in joinShort(text, told, fits)) (part, 1)]);
    told.clear();
  }

  for (final sentence in sentences) {
    var start = sentence.start;
    void add(int end, int voices) {
      final piece = text.substring(start, end);
      final from = start + piece.length - piece.trimLeft().length;
      final to = start + piece.trimRight().length;
      start = end;
      if (!_hasWords.hasMatch(piece)) return;
      final part = TextSentence(
        from,
        to,
        endsParagraph: sentence.endsParagraph && to == sentence.end,
      );
      if (voices == 1) {
        told.add(part);
      } else {
        tell();
        parts.add((part, voices));
      }
    }

    void tellTo(int end) {
      for (final note in notes) {
        if (note.end <= start || note.start >= end) continue;
        if (note.start > start) add(note.start, 1);
        start = min(note.end, sentence.end);
      }
      if (start < end) add(end, 1);
    }

    for (final crowd in crowds) {
      if (crowd.end <= start || crowd.start >= sentence.end) continue;
      if (crowd.start > start) tellTo(crowd.start);
      var end = min(crowd.end, sentence.end);
      // A full stop after the quotes is no sentence of its own.
      if (!_hasWords.hasMatch(text.substring(end, sentence.end))) {
        end = sentence.end;
      }
      if (crowd.note case final note? when note.start < end) {
        if (note.start > start) add(note.start, crowd.voices);
        start = max(start, min(note.end, end));
      }
      if (start < end) add(end, crowd.voices);
    }
    if (start < sentence.end) tellTo(sentence.end);
    // What ended the paragraph may have been left out.
    if (sentence.endsParagraph) {
      if (told.isNotEmpty) {
        told.last = _endingParagraph(told.last);
      } else if (parts.isNotEmpty) {
        parts.last = (_endingParagraph(parts.last.$1), parts.last.$2);
      }
    }
  }
  tell();
  return parts;
}

TextSentence _endingParagraph(TextSentence part) =>
    TextSentence(part.start, part.end, endsParagraph: true);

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
