import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:local_speech/local_speech.dart';
import 'package:local_speech/src/online/audio_bytes.dart';

import '../../test/tone_mp3.dart';

/// What needs the sound library itself, but none of the models.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  SpokenSentence sentence(int index) => SpokenSentence(
    start: index,
    end: index + 1,
    audio: SpeechAudio(Float32List(12000), 24000),
    pauseAfter: Duration.zero,
    madeIn: Duration.zero,
  );

  testWidgets('an MP3 file gives its samples', (tester) async {
    await tester.runAsync(() async {
      final audio = await audioOf(toneMp3);
      expect(audio.sampleRate, 24000);
      expect(audio.duration.inMilliseconds, inInclusiveRange(400, 500));
      // 440 times a second it goes from below zero to above.
      final samples = audio.samples.sublist(3000, 8000);
      var rises = 0;
      for (var i = 1; i < samples.length; i++) {
        if (samples[i - 1] < 0 && samples[i] >= 0) rises++;
      }
      expect(rises, closeTo(440 * 5000 / 24000, 2));
    });
  });

  testWidgets('what was made before a failure is still played', (tester) async {
    await tester.runAsync(() async {
      Stream<SpokenSentence> failing() async* {
        yield sentence(0);
        yield sentence(1);
        throw const OnlineSpeechError('no credit');
      }

      final heard = <int>[];
      final watch = Stopwatch()..start();
      await expectLater(
        SpeechPlayer().play(failing(), onStart: (s) => heard.add(s.start)),
        throwsA(isA<OnlineSpeechError>()),
      );
      expect(heard, [0, 1]);
      expect(watch.elapsedMilliseconds, greaterThan(900));
    });
  });

  testWidgets('stopping need not wait for the sentence being made', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final never = Completer<void>();
      Stream<SpokenSentence> slow() async* {
        yield sentence(0);
        yield sentence(1);
        await never.future;
      }

      final player = SpeechPlayer();
      final playing = player.play(
        slow(),
        onStart: (_) => unawaited(player.stop()),
        waitsForMaking: false,
      );
      await playing.timeout(const Duration(seconds: 3));
    });
  });
}
