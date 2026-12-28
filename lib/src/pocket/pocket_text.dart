import '../english/plain_text.dart';

/// Tidies [text] towards what Pocket TTS was trained to read. It rests at
/// dashes, semicolons and ellipses by itself, so they stay.
String pocketText(String text) => asSentence(
  plainText(text)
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
