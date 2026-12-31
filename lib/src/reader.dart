import 'dart:collection';
import 'dart:math';

import 'crowd.dart';
import 'english/sentences.dart';
import 'frames.dart';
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
/// sentences are read together with their neighbours, unless the voice reads
/// them well alone ([SpeechMaker.readsApart]), and one too long for the model
/// is made in pieces, cut at commas. A voice that [SpeechMaker.readsPassages]
/// is given several at a time, and its audio is cut into sentences again.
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
  /// What several people say at once stands in stacked quotes or beside
  /// "(4 people)", which is left out. [voice] reads it as many times, each a
  /// little differently, and they are heard together ([together]).
  ///
  /// It starts at [from], and the sentences say where they are in all of
  /// [text].
  Stream<SpokenSentence> read(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    double pauses = 1,
    int from = 0,
  }) async* {
    // A faster voice rests less too.
    final restScale = engine.hasSpeed ? pauses / speed : pauses;
    bool fits(String text) => engine.fits(text, voice: voice);
    List<TextSentence> join(List<TextSentence> sentences) => engine.readsApart
        ? sentences
        : engine.readsPassages
        ? joinPassages(text, sentences, fits)
        : joinShort(text, sentences, fits);

    // Passages are the same wherever the reading starts, so that one that was
    // heard before needn't be made again.
    final cutFrom = engine.readsPassages ? 0 : from;
    final sentences = [
      for (final sentence in splitSentences(text.substring(cutFrom)))
        TextSentence(
          cutFrom + sentence.start,
          cutFrom + sentence.end,
          endsParagraph: sentence.endsParagraph,
        ),
    ];
    final ends = {for (final sentence in sentences) sentence.end};
    List<TextSentence> inside(TextSentence piece) => [
      for (final sentence in sentences)
        if (sentence.start >= piece.start && sentence.end <= piece.end)
          sentence,
    ];
    final cut = [
      for (final (sentence, voices) in _bySpeakers(
        text,
        sentences,
        crowdLinesIn(text),
        join,
      ))
        for (final line in cutAtGaps(text, sentence))
          for (final part
              in engine.stopsAtEllipsis ? [line] : cutAtPauses(text, line))
            for (final piece in cutToFit(text, part, fits))
              (piece, voices: voices, endsSentence: ends.contains(piece.end)),
    ];
    if (engine.readsPassages) {
      bool remembers(TextSentence piece) => engine.remembers(
        withoutStackedQuotes(piece.of(text)),
        voice: voice,
        speed: speed,
        steps: steps,
      );
      // Nothing is heard until the first piece is made, and what comes next
      // has to be made while that is heard. So the pieces are short at first,
      // each at most half as long as all before it, unless it is one sentence
      // or was made before.
      var before = 0;
      for (var i = 0; i < cut.length; i++) {
        final (piece, :voices, :endsSentence) = cut[i];
        if (piece.end <= from) {
          cut.removeAt(i--);
          continue;
        }
        final told = inside(piece);
        final startsInside = (told.isEmpty ? [piece] : told).any(
          (sentence) => sentence.start < from && sentence.end > from,
        );
        final isShort =
            piece.end - piece.start <= before ~/ 2 || told.length < 2;
        if (startsInside || !(isShort || remembers(piece))) {
          final rest = told.where((sentence) => sentence.end > from).toList();
          var last = rest.isEmpty ? 0 : 1;
          while (last < rest.length &&
              rest[last].end - rest.first.start <= before ~/ 2) {
            last++;
          }
          final end = last == 0 ? piece.end : rest[last - 1].end;
          final start = max(rest.firstOrNull?.start ?? piece.start, from);
          final skipped = text.substring(start, end);
          cut[i] = (
            TextSentence(
              start + skipped.length - skipped.trimLeft().length,
              end,
              endsParagraph: last == 0
                  ? piece.endsParagraph
                  : rest[last - 1].endsParagraph,
            ),
            voices: voices,
            endsSentence: last > 0 || endsSentence,
          );
          if (last < rest.length) {
            cut.insert(i + 1, (
              TextSentence(
                rest[last].start,
                piece.end,
                endsParagraph: piece.endsParagraph,
              ),
              voices: voices,
              endsSentence: endsSentence,
            ));
          }
        }
        before += cut[i].$1.end - cut[i].$1.start;
      }
    }
    final pieces = cut.iterator;

    Future<SpeechAudio?> speak(TextSentence piece, int take) async {
      final part = withoutStackedQuotes(piece.of(text));
      final audio = await engine.speak(
        ends.contains(piece.end) || engine.stopsAtEllipsis
            ? part
            : withoutLastDash(part),
        voice: voice,
        speed: speed,
        steps: steps,
        take: take,
      );
      return audio == null ? null : withoutSilence(audio);
    }

    Future<(SpeechAudio?, Duration)> make(TextSentence piece, int count) async {
      final watch = Stopwatch()..start();
      final List<SpeechAudio?> made;
      if (count == 1 || !engine.variesByTake) {
        made = List.filled(count, await speak(piece, 0));
      } else if (atOnce > 1) {
        made = await Future.wait([
          for (var take = 0; take < count; take++) speak(piece, take),
        ]);
      } else {
        made = [
          for (var take = 0; take < count; take++) await speak(piece, take),
        ];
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
      final told = inside(piece);
      if (engine.readsPassages && told.length > 1) {
        final parts = cutAtSentences(audio, text, piece.start, [
          for (final sentence in told) sentence.end,
        ]);
        for (final (i, sentence) in told.indexed) {
          if (sentence.start < from) continue;
          final part = parts[i];
          yield SpokenSentence(
            start: sentence.start,
            end: sentence.end,
            audio: part,
            // The other rests are in the sound.
            pauseAfter: i < told.length - 1
                ? Duration.zero
                : _pause(restScale * _afterPassage(text, piece)),
            madeIn: madeIn * (part.samples.length / audio.samples.length),
          );
        }
        continue;
      }
      yield SpokenSentence(
        start: piece.start,
        end: piece.end,
        audio: engine.readsApart || engine.readsPassages
            ? audio
            : stretchRests(audio, piece.of(text), scale: restScale),
        pauseAfter: _pause(
          restScale *
              (engine.readsPassages && endsSentence
                  ? _afterPassage(text, piece)
                  : restAfter(text, piece, endsSentence: endsSentence)),
        ),
        madeIn: madeIn,
      );
    }
  }
}

/// How long a voice that reads whole passages rests after [piece]: at least as
/// long as it does between the sentences inside, so that nobody hears where
/// one passage was made and the next begins.
double _afterPassage(String text, TextSentence piece) =>
    max(0.6, restAfter(text, piece, endsSentence: true));

final _hasWords = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// [sentences], the short ones put together by [join], with how many voices read each. What a
/// crowd says is cut from what is told around it.
List<(TextSentence, int voices)> _bySpeakers(
  String text,
  List<TextSentence> sentences,
  List<CrowdLine> crowds,
  List<TextSentence> Function(List<TextSentence> sentences) join,
) {
  if (crowds.isEmpty) {
    return [for (final sentence in join(sentences)) (sentence, 1)];
  }
  final notes = [for (final crowd in crowds) ?crowd.note];
  final parts = <(TextSentence, int voices)>[];
  final told = <TextSentence>[];
  void tell() {
    parts.addAll([for (final part in join(told)) (part, 1)]);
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

Duration _pause(double seconds) {
  final pause =
      Duration(
        microseconds: (seconds * Duration.microsecondsPerSecond).round(),
      ) -
      silentEdge * 2;
  return pause.isNegative ? Duration.zero : pause;
}
