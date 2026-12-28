import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

import 'reader.dart';
import 'wav.dart';

/// The voice starts once this many sentences are ready, or this much audio.
/// A short first sentence alone would leave it waiting for the second.
const _sentencesToStart = 2;
const _audioToStart = Duration(seconds: 5);

const _wavHeader = 44;

/// Cut off at once, the voice would click.
const _fade = Duration(milliseconds: 15);

/// Plays sentences as one unbroken sound while the next ones are being made.
/// The next sentence is already in the sound when the last one ends, so
/// nothing but the pause itself is heard between them.
///
/// They are made in batches: up to [enoughAhead] of the voice, and then none
/// until it has come within [goesOnAt] of what is ready. The processor rests
/// in between, which a phone's battery lasts longer with than with a sentence
/// every few seconds. Much more at once would often be made for nothing, as
/// the text can change and the listener go elsewhere.
class SpeechPlayer {
  SpeechPlayer({
    this.enoughAhead = const Duration(seconds: 60),
    this.goesOnAt = const Duration(seconds: 30),
  });

  final Duration enoughAhead;
  final Duration goesOnAt;

  StreamSubscription<SpokenSentence>? _making;
  Completer<void>? _ended;
  bool _stopped = false;
  bool _paused = false;
  SoundHandle? _voice;
  Duration _made = Duration.zero;
  Duration _place = Duration.zero;

  /// The sentence the voice is at, and where that starts in the sound.
  (Duration, SpokenSentence)? _current;

  /// How much audio is ready and not yet heard. When it runs out, the voice
  /// has to wait.
  Duration get ahead => _made - _place;

  /// How much of the current sentence has been heard, from 0 to 1.
  double get heard {
    final current = _current;
    if (current == null) return 0;
    final (start, sentence) = current;
    final length = sentence.audio.duration.inMicroseconds;
    if (length == 0) return 1;
    return ((_place - start).inMicroseconds / length).clamp(0, 1).toDouble();
  }

  /// Whether the voice stands still until [resume].
  bool get isPaused => _paused;

  void pause() => _setPaused(true);

  void resume() => _setPaused(false);

  void _setPaused(bool paused) {
    if (paused == _paused) return;
    _paused = paused;
    final voice = _voice;
    if (voice != null) SoLoud.instance.setPause(voice, paused);
  }

  /// Plays [sentences] to the end, or until [stop]. [onMade] is called for
  /// each sentence once its audio is ready, [onStart] when the voice gets to
  /// it, and [onWaited] when the voice had to stop until more was made.
  /// Meanwhile [ahead] and [heard] say how it is doing. When [sentences]
  /// fails, what was made before is still played, and then the error thrown.
  ///
  /// After [stop] it returns once the sentence being made is done, so that
  /// the engine is free, or at once without [waitsForMaking].
  Future<void> play(
    Stream<SpokenSentence> sentences, {
    required void Function(SpokenSentence) onStart,
    void Function(SpokenSentence)? onMade,
    void Function(Duration)? onWaited,
    bool waitsForMaking = true,
  }) async {
    _stopped = _paused = false;
    _made = _place = Duration.zero;
    _current = null;
    final soloud = SoLoud.instance;
    if (!soloud.isInitialized) await soloud.init();
    if (_stopped) return;

    final ended = _ended = Completer<void>();
    // Each sentence with where it starts in the sound.
    final coming = <(Duration, SpokenSentence)>[];
    final wait = Stopwatch();
    var count = 0;
    AudioSource? sound;
    (Object, StackTrace)? failure;

    void follow() {
      if (_voice == null) return;
      final place = _place = soloud.getStreamTimeConsumed(sound!);
      final before = _current;
      while (coming.isNotEmpty && coming.first.$1 <= place) {
        _current = coming.removeAt(0);
      }
      if (_current case final now? when now != before) onStart(now.$2);
      final making = _making;
      if (making != null && making.isPaused && ahead < goesOnAt) {
        making.resume();
      }
    }

    void start() {
      if (_voice != null || sound == null) return;
      sound!.allInstancesFinished.listen((_) {
        if (!ended.isCompleted) ended.complete();
      });
      _voice = soloud.play(sound!, paused: _paused);
      follow();
    }

    final making = _making = sentences.listen(
      (sentence) {
        if (_stopped) return;
        onMade?.call(sentence);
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
              onWaited?.call(wait.elapsed);
              wait.reset();
            }
          },
        );
        final wav = wavBytes(sentence.audio, pauseAfter: sentence.pauseAfter);
        final samples = Uint8List.sublistView(wav, _wavHeader);
        soloud.addAudioDataStream(sound!, samples);
        coming.add((_made, sentence));
        _made += Duration(
          microseconds:
              samples.length ~/ 2 * Duration.microsecondsPerSecond ~/ rate,
        );
        if (++count >= _sentencesToStart || _made >= _audioToStart) start();
        if (ahead > enoughAhead) {
          _making?.pause();
        }
      },
      onError: (Object error, StackTrace trace) {
        if (_stopped) return;
        if (sound == null) {
          if (!ended.isCompleted) ended.completeError(error, trace);
          return;
        }
        failure = (error, trace);
        soloud.setDataIsEnded(sound!);
        start();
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
      if (failure case (final error, final trace) when !_stopped) {
        Error.throwWithStackTrace(error, trace);
      }
    } finally {
      following.cancel();
      _stopped = true;
      _voice = null;
      if (sound != null) await soloud.disposeSource(sound!, fadeOut: _fade);
      final cancelled = making.cancel();
      if (waitsForMaking) {
        await cancelled;
      } else {
        cancelled.ignore();
      }
      _making = null;
      _ended = null;
    }
  }

  /// Stops at once.
  Future<void> stop() async {
    _stopped = true;
    final ended = _ended;
    if (ended != null && !ended.isCompleted) ended.complete();
  }
}
