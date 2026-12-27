import 'dart:async';
import 'dart:collection';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:local_speech/local_speech.dart';

/// How much audio is made ahead of the voice before it waits.
const _enoughAhead = Duration(seconds: 60);

/// Plays sentences one after the other while the next ones are being made.
class SentencePlayer {
  StreamSubscription<SpokenSentence>? _making;
  Completer<void>? _news;
  SoundHandle? _playing;
  bool _stopped = false;

  /// Plays [sentences] to the end, or until [stop]. [onMade] is called for
  /// each sentence once its audio is ready, and [onStart] when the voice
  /// gets to it.
  Future<void> play(
    Stream<SpokenSentence> sentences, {
    required void Function(SpokenSentence) onMade,
    required void Function(SpokenSentence) onStart,
  }) async {
    _stopped = false;
    final soloud = SoLoud.instance;
    if (!soloud.isInitialized) await soloud.init();

    final ready = Queue<SpokenSentence>();
    var ahead = Duration.zero;
    var finished = false;
    Object? failure;
    void wake() {
      if (!(_news?.isCompleted ?? true)) _news!.complete();
    }

    final making = _making = sentences.listen(
      (sentence) {
        onMade(sentence);
        ready.add(sentence);
        ahead += sentence.audio.duration;
        if (ahead > _enoughAhead) _making?.pause();
        wake();
      },
      onError: (Object error) {
        failure = error;
        wake();
      },
      onDone: () {
        finished = true;
        wake();
      },
      cancelOnError: true,
    );
    try {
      while (!_stopped) {
        if (ready.isEmpty) {
          if (failure != null) {
            throw StateError('The voice stopped: $failure');
          }
          if (finished) return;
          await (_news = Completer<void>()).future;
          continue;
        }
        final sentence = ready.removeFirst();
        ahead -= sentence.audio.duration;
        if (making.isPaused && ahead < _enoughAhead) making.resume();
        await _playOne(sentence, onStart);
      }
    } finally {
      await making.cancel();
      _making = null;
    }
  }

  Future<void> _playOne(
    SpokenSentence sentence,
    void Function(SpokenSentence) onStart,
  ) async {
    final soloud = SoLoud.instance;
    final source = await soloud.loadMem(
      'sentence.wav',
      wavBytes(sentence.audio, pauseAfter: sentence.pauseAfter),
    );
    try {
      if (_stopped) return;
      final ended = source.allInstancesFinished.first;
      _playing = soloud.play(source);
      onStart(sentence);
      await ended;
    } finally {
      _playing = null;
      await soloud.disposeSource(source);
    }
  }

  /// Stops at once. [play] returns when the sentence being made is done.
  Future<void> stop() async {
    _stopped = true;
    if (!(_news?.isCompleted ?? true)) _news!.complete();
    final playing = _playing;
    if (playing != null) await SoLoud.instance.stop(playing);
  }
}
