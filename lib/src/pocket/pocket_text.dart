import '../english/plain_text.dart';

/// Tidies [text] towards what Pocket TTS was trained to read. It rests at
/// dashes, semicolons and ellipses by itself, so they stay. "Mmm" and "Kyaaa"
/// came out better as they are written than in the spellings Phonon needs.
String pocketText(String text) => asSentence(
  plainText(text, readsSounds: true)
      // It rests longer at three dots than at the one sign for them.
      .replaceAll(RegExp(r'…+|\.{2,}'), '...')
      .replaceAll(
        RegExp(
          r'\s*(?:[—―–]|--+)\s*(?=["'
          "'"
          r'])',
        ),
        '...',
      )
      .replaceAll(RegExp(r'\s*(?:[—―–]|--+)\s*|\s+-\s+'), ' — ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(' ([,.!?;:])'), (match) => match[1]!)
      .replaceAllMapped(RegExp('([.!?])[,;:]+'), (match) => match[1]!)
      .replaceAll(RegExp(r'^[\s,.;:—]+'), '')
      // A text has to end like a sentence.
      .replaceAllMapped(
        RegExp(
          r'[\s,;:—]+(["'
          "'"
          r')]*)\s*$',
        ),
        (match) => '.${match[1]}',
      )
      .trim(),
);
