/// The words of a number as it stands in a text, such as `1,250`, `3.5`,
/// `21st`, `1980s` or `10km`, or null when it isn't one. Words that belong
/// together come joined, as "twenty-one".
///
/// With [and], a hundred and what follows have an "and" between them, as in
/// British English.
List<String>? numberWords(String number, {bool and = false}) {
  final match = _number.firstMatch(number);
  if (match == null) return null;
  final whole = match[1]!;
  final parts = match[2]!.split('.').skip(1).toList();
  final ending = match[3]!;
  final digits = whole.replaceAll(',', '');
  final plain = parts.isEmpty && digits == whole;
  // 007, and card numbers.
  if (digits.length > 15 || digits.length > 1 && digits.startsWith('0')) {
    return [..._digits(digits), ..._decimals(parts), ..._endingWords(ending)];
  }
  final value = int.parse(digits);
  final words = plain && _isYear(value)
      ? _year(value)
      : _cardinal(value, and: and);
  switch (ending.toLowerCase()) {
    case 'st' || 'nd' || 'rd' || 'th' when parts.isEmpty:
      final last = (plain ? _cardinal(value, and: and) : words);
      return [...last.take(last.length - 1), _ordinal(last.last)];
    case 's' when parts.isEmpty:
      return [...words.take(words.length - 1), _plural(words.last)];
    default:
      return [...words, ..._decimals(parts), ..._endingWords(ending)];
  }
}

final _number = RegExp(
  r'^(\d{1,3}(?:,\d{3})+|\d+)((?:\.\d+)*)(\p{L}*)$',
  unicode: true,
);

const _small = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', //
  'nine', 'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen',
  'sixteen', 'seventeen', 'eighteen', 'nineteen',
];
const _tens = [
  '', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', //
  'eighty', 'ninety',
];
const _large = ['', 'thousand', 'million', 'billion', 'trillion'];

const _ordinals = {
  'one': 'first', 'two': 'second', 'three': 'third', 'five': 'fifth', //
  'eight': 'eighth', 'nine': 'ninth', 'twelve': 'twelfth',
};

/// Units that stand right after a number.
const _units = {
  'mm': 'millimeters', 'cm': 'centimeters', 'm': 'meters', //
  'km': 'kilometers', 'g': 'grams', 'kg': 'kilograms',
  'x': 'times', 'k': 'thousand',
};

List<String> _endingWords(String ending) =>
    ending.isEmpty ? const [] : [_units[ending] ?? ending];

List<String> _digits(String digits) => [
  for (final digit in digits.split('')) _small[int.parse(digit)],
];

List<String> _decimals(List<String> parts) => [
  for (final part in parts) ...['point', ..._digits(part)],
];

/// Four digits that are said two by two. Said so, an amount can still be
/// understood; a year said as an amount sounds wrong.
bool _isYear(int value) =>
    value >= 1100 && value < 2000 || value >= 2010 && value < 2100;

List<String> _year(int value) {
  final rest = value % 100;
  return [
    ..._cardinal(value ~/ 100),
    if (rest == 0) 'hundred' else ...[if (rest < 10) 'oh', ..._cardinal(rest)],
  ];
}

List<String> _cardinal(int value, {bool and = false}) {
  if (value < 20) return [_small[value]];
  if (value < 100) {
    final ones = value % 10;
    final tens = _tens[value ~/ 10];
    return [ones == 0 ? tens : '$tens-${_small[ones]}'];
  }
  if (value < 1000) {
    final rest = value % 100;
    return [
      _small[value ~/ 100],
      'hundred',
      if (rest > 0) ...[if (and) 'and', ..._cardinal(rest)],
    ];
  }
  final words = <String>[];
  for (var power = _large.length - 1; power >= 0; power--) {
    var unit = 1;
    for (var i = 0; i < power; i++) {
      unit *= 1000;
    }
    final part = value ~/ unit % 1000;
    if (part == 0) continue;
    if (and && power == 0 && part < 100) words.add('and');
    words.addAll(_cardinal(part, and: and));
    if (power > 0) words.add(_large[power]);
  }
  return words;
}

/// [word], the last of a number, as in "twenty-first".
String _ordinal(String word) {
  final cut = word.lastIndexOf('-') + 1;
  final last = word.substring(cut);
  final ordinal =
      _ordinals[last] ??
      (last.endsWith('y')
          ? '${last.substring(0, last.length - 1)}ieth'
          : '${last}th');
  return word.substring(0, cut) + ordinal;
}

/// [word], the last of a number, as in "the nineteen eighties".
String _plural(String word) => word.endsWith('y')
    ? '${word.substring(0, word.length - 1)}ies'
    : word.endsWith('x')
    ? '${word}es'
    : '${word}s';
