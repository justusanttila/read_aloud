import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:local_speech/local_speech.dart';

/// How much audio is made ahead of the voice before it waits.
const _enoughAhead = Duration(seconds: 60);

/// The voice starts once this many sentences are ready, or this much audio.
/// A short first sentence alone would leave it waiting for the second.
const _sentencesToStart = 2;
const _audioToStart = Duration(seconds: 5);

const _wavHeader = 44;

/// Plays sentences as one unbroken sound while the next ones are being made.
/// The next sentence is already in the sound when the last one ends, so
/// nothing but the pause itself is heard between them.
class SentencePlayer {
  StreamSubscription<SpokenSentence>? _making;
  Completer<void>? _ended;
  bool _stopped = false;

  /// Plays [sentences] to the end, or until [stop]. [onMade] is called for
  /// each sentence once its audio is ready, [onStart] when the voice gets to
  /// it, and [onWaited] when the voice had to stop until more was made.
  Future<void> play(
    Stream<SpokenSentence> sentences, {
    required void Function(SpokenSentence) onMade,
    required void Function(SpokenSentence) onStart,
    required void Function(Duration) onWaited,
  }) async {
    _stopped = false;
    final soloud = SoLoud.instance;
    if (!soloud.isInitialized) await soloud.init();
    if (_stopped) return;

    final ended = _ended = Completer<void>();
    // Each sentence with where it starts in the sound.
    final coming = <(Duration, SpokenSentence)>[];
    final wait = Stopwatch();
    var made = Duration.zero;
    var count = 0;
    AudioSource? sound;
    SoundHandle? voice;

    void follow() {
      if (voice == null) return;
      final place = soloud.getStreamTimeConsumed(sound!);
      SpokenSentence? reached;
      while (coming.isNotEmpty && coming.first.$1 <= place) {
        reached = coming.removeAt(0).$2;
      }
      if (reached != null) onStart(reached);
      final making = _making;
      if (making != null && making.isPaused && made - place < _enoughAhead) {
        making.resume();
      }
    }

    void start() {
      if (voice != null || sound == null) return;
      sound!.allInstancesFinished.listen((_) {
        if (!ended.isCompleted) ended.complete();
      });
      voice = soloud.play(sound!);
      follow();
    }

    final making = _making = sentences.listen(
      (sentence) {
        if (_stopped) return;
        onMade(sentence);
        final rate = sentence.audio.sampleRate;
        sound ??= soloud.setBufferStream(
          bufferingType: BufferingType.released,
          bufferingTimeNeeds: 1,
          sampleRate: rate,
          onBuffering: (waiting, _, _) {
            if (waiting) {
              wait.start();
            } else if (wait.isRunning) {
              wait.stop();
              onWaited(wait.elapsed);
              wait.reset();
            }
          },
        );
        final wav = wavBytes(sentence.audio, pauseAfter: sentence.pauseAfter);
        final samples = Uint8List.sublistView(wav, _wavHeader);
        soloud.addAudioDataStream(sound!, samples);
        coming.add((made, sentence));
        made += Duration(
          microseconds:
              samples.length ~/ 2 * Duration.microsecondsPerSecond ~/ rate,
        );
        if (++count >= _sentencesToStart || made >= _audioToStart) start();
        if (made - soloud.getStreamTimeConsumed(sound!) > _enoughAhead) {
          _making?.pause();
        }
      },
      onError: (Object error) {
        if (!ended.isCompleted) {
          ended.completeError(StateError('The voice stopped: $error'));
        }
      },
      onDone: () {
        if (_stopped) return;
        if (sound == null) {
          if (!ended.isCompleted) ended.complete();
          return;
        }
        soloud.setDataIsEnded(sound!);
        start();
      },
      cancelOnError: true,
    );
    final following = Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => follow(),
    );
    try {
      await ended.future;
    } finally {
      following.cancel();
      _stopped = true;
      if (sound != null) await soloud.disposeSource(sound!);
      await making.cancel();
      _making = null;
      _ended = null;
    }
  }

  /// Stops at once. [play] returns when the sentence being made is done.
  Future<void> stop() async {
    _stopped = true;
    final ended = _ended;
    if (ended != null && !ended.isCompleted) ended.complete();
  }
}
