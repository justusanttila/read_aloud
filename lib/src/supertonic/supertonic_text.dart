import 'package:unorm_dart/unorm_dart.dart' as unorm;

final _emoji = RegExp(
  r'[\u{1f000}-\u{1faff}\u{2600}-\u{27bf}\u{fe0f}]+',
  unicode: true,
);

const _replacements = {
  '–': '-', '‑': '-', '_': ' ', //
  '“': '"', '”': '"', '‘': "'", '’': "'", '´': "'", '`': "'",
  '[': ' ', ']': ' ', '|': ' ', '/': ' ', '#': ' ', '→': ' ', '←': ' ',
  '♥': '', '☆': '', '♡': '', '©': '', r'\': '',
  '@': ' at ', 'e.g.,': 'for example, ', 'i.e.,': 'that is, ',
};

/// Tidies [text] the way Supertonic's own reader does and marks it as
/// English, which is what the model was trained to read.
String supertonicText(String text) {
  var result = unorm.nfkd(text).replaceAll(_emoji, '');
  _replacements.forEach((from, to) => result = result.replaceAll(from, to));
  // It runs straight through a dash, but stops at a comma.
  result = result
      .replaceAll(RegExp('\\s*(?:[—―]|--)(?=["\'])'), ',')
      .replaceAll(RegExp(r'\s*(?:[—―]|--)\s*'), ', ');
  // The model reads anything in angle brackets as an instruction.
  result = result
      .replaceAll(RegExp('[<>]'), ' ')
      .replaceAllMapped(RegExp(r" ([,.!?;:'])"), (match) => match[1]!)
      .replaceAll(RegExp('"{2,}'), '"')
      .replaceAll(RegExp("'{2,}"), "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (!RegExp('[.!?;:,\'")\\]}…。」』】〉》›»]\$').hasMatch(result)) result += '.';
  return '<en>$result</en>';
}
