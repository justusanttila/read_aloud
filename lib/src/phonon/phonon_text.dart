import '../english/plain_text.dart';

/// Tidies [text] towards what Phonon was trained to read: plain letters, few
/// kinds of punctuation, and text that starts and ends like a sentence.
String phononText(String text) {
  return asSentence(
    plainText(text)
        .replaceAll(RegExp(r'…|\.{2,}'), '.')
        // It stops at a comma, and knows none of these.
        .replaceAll(RegExp('\\s*(?:[—―–]|--+)(?=["\'])'), ',')
        .replaceAll(RegExp(r'\s*(?:[—―–]|--+)\s*'), ', ')
        .replaceAll(RegExp(r'\s+-\s+'), ', ')
        .replaceAll(RegExp(r'[;()]|:(?!\S)'), ', ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAllMapped(RegExp(' ([,.!?])'), (match) => match[1]!)
        // Of marks in a row, the one that says most is kept.
        .replaceAllMapped(RegExp('([.!?])[,.]+'), (match) => match[1]!)
        .replaceAllMapped(RegExp(',+([.!?,]?)'), (match) {
          return match[1]!.isEmpty ? ',' : match[1]!;
        })
        .replaceAll(RegExp(r'^[\s,.]+'), '')
        .replaceAll(RegExp(r'[\s"]+$'), ''),
  );
}
