import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'numbers.dart';

final _unspoken = RegExp(
  r'[\u{1f000}-\u{1faff}\u{2600}-\u{27bf}\u{2b00}-\u{2bff}\u{fe0f}\u{200d}'
  r'*~〜～_\[\]{}|#<>•‣◦·♪]+',
  unicode: true,
);
final _marked = RegExp(r'[\u{100}-\u{1eff}]', unicode: true);
final _accents = RegExp(r'\p{M}', unicode: true);
final _range = RegExp(r'(?<![\d,.-])(\d+)\s?[-–]\s?(\d+)(?![\d-]|[,.]\d)');
final _number = RegExp(
  r'(?<![\p{L}\d:.,-])([$€£¥]?)(\d{1,3}(?:,\d{3})+|\d+)((?:\.\d+)?)(\p{L}*)'
  r'(?![\d:-]|[,.]\d)(?: (hundred|thousand|million|billion|trillion)\b)?',
  unicode: true,
);
final _stretched = RegExp(r'([aeiouyhw])\1{2,}', caseSensitive: false);

const _currencies = {
  r'$': ('dollar', 'dollars'), '€': ('euro', 'euros'), //
  '£': ('pound', 'pounds'), '¥': ('yen', 'yen'),
};

/// [text] in letters, words and marks that a model which reads plain text can
/// be expected to know: numbers and signs as words, straight quotation marks,
/// no accents and nothing that isn't read out. What the model makes of the
/// marks that are left is up to its engine.
String plainText(String text) => text
    .replaceAll(RegExp('[“”„‟«»″]'), '"')
    .replaceAll(RegExp('[‘’‚‛′´`]'), "'")
    .replaceAll(RegExp('[‐‑‒]'), '-')
    .replaceAllMapped(
      _marked,
      (match) => unorm.nfd(match[0]!).replaceAll(_accents, ''),
    )
    .replaceAll(_unspoken, ' ')
    .replaceAllMapped(_range, (match) {
      final (from, to) = (BigInt.parse(match[1]!), BigInt.parse(match[2]!));
      return '${match[1]}${from < to ? ' to ' : ' '}${match[2]}';
    })
    .replaceAllMapped(_number, _spoken)
    .replaceAllMapped(_stretched, (match) => match[1]!)
    .replaceAll('@', ' at ')
    .replaceAll('%', ' percent')
    .replaceAll('&', ' and ')
    .replaceAll('+', ' plus ')
    .replaceAll('=', ' equals ');

/// [text] starting and ending like a sentence, as the models were taught.
String asSentence(String text) {
  if (text.isEmpty) return text;
  final result = text[0].toUpperCase() + text.substring(1);
  return RegExp(r'[\p{L}\p{N}]$', unicode: true).hasMatch(result)
      ? '$result.'
      : result;
}

String _spoken(Match match) {
  final words = numberWords('${match[2]}${match[3]}${match[4]}');
  if (words == null) return match[0]!;
  final scale = match[5];
  final currency = _currencies[match[1]];
  return [
    ...words,
    ?scale,
    if (currency != null)
      match[2] == '1' && match[3]!.isEmpty && scale == null
          ? currency.$1
          : currency.$2,
  ].join(' ');
}
