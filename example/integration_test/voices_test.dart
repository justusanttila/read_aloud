import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:local_speech/local_speech.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Reads with the real models, which are downloaded first unless the
/// comparison app already has them. With LOCAL_SPEECH_WAVS set to a folder,
/// what they read is kept there to listen to.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const text =
      'The rain had stopped by the time they reached the gate. '
      '"You\'re late," she said, without looking up from her book.';

  for (final model in SpeechModel.all) {
    testWidgets('${model.name} reads aloud', (tester) async {
      await tester.runAsync(() async {
        final support = await getApplicationSupportDirectory();
        final store = ModelStore(Directory(p.join(support.path, 'voices')));
        await store.download(model).drain<void>();
        expect(await store.isDownloaded(model), isTrue);

        final engine = await SpeechEngine.open(
          model,
          store,
          pronouncer: EnglishPronouncer(await EnglishDictionary.load()),
        );
        addTearDown(engine.close);
        final sentences = await SpeechReader(
          engine,
        ).read(text, voice: model.voices.first.id).toList();

        expect(sentences, hasLength(2));
        for (final sentence in sentences) {
          final seconds = sentence.audio.duration.inMilliseconds / 1000;
          expect(seconds, inInclusiveRange(1.5, 6));
          final loudest = sentence.audio.samples.fold(
            0.0,
            (loudest, sample) =>
                sample.abs() > loudest ? sample.abs() : loudest,
          );
          expect(loudest, inInclusiveRange(0.05, 1.5));
          // ignore: avoid_print
          print(
            '${model.name}: ${seconds.toStringAsFixed(1)} s made in '
            '${sentence.madeIn.inMilliseconds} ms',
          );
        }
        final folder = Platform.environment['LOCAL_SPEECH_WAVS'];
        if (folder != null) {
          for (final (i, sentence) in sentences.indexed) {
            await File(
              p.join(folder, '${model.id}-$i.wav'),
            ).writeAsBytes(wavBytes(sentence.audio));
          }
        }
      });
    }, timeout: const Timeout(Duration(minutes: 20)));
  }
}
