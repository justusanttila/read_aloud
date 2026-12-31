import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'numbers.dart';
import 'sentences.dart';

final _unspoken = RegExp(
  r'[\u{1f000}-\u{1faff}\u{2600}-\u{27bf}\u{2b00}-\u{2bff}\u{fe0f}\u{200d}'
  r'*~〜～_\[\]{}|#<>•‣◦·♪]+',
  unicode: true,
);
final _marked = RegExp(r'[\u{100}-\u{1eff}]', unicode: true);
final _accents = RegExp(r'\p{M}', unicode: true);
final _range = RegExp(r'(?<![\d,.-])(\d+)\s?[-–]\s?(\d+)(?!-?\d|[,.]\d)');

/// Where a number is written against what comes before it, as in "HP:122",
/// "STR122", "mid-1980s" and "p.12". "B122" and "F-22" are names.
final _againstNumber = RegExp(
  r'(?:(?<=\p{L}{2})-?|(?<=\p{L})([:.,]))(?=\d)',
  unicode: true,
);
final _minus = RegExp(r'(?<=^|[\s("])[-−](?=\d)', multiLine: true);

/// A number, with the hyphen that ties it to a word, as in "a 122-meter wall".
/// Left as digits, that one was read as "one twenty-two". Times, dates,
/// scores and the numbers in names stay as they are.
final _number = RegExp(
  r'(?<![\p{L}\d]|\d[:.,-]|\p{L}-|(?<!\.)\.)'
  r'([$€£¥]?)(\d{1,3}(?:,\d{3})+|\d+)((?:\.\d+)?)(\p{L}*)'
  r'(?!\p{L}|[:.,-]?\d)'
  r'(?:[ -](hundred|thousand|million|billion|trillion)\b)?(-(?=\p{L}))?',
  unicode: true,
);

/// "Lv", as games and the novels about them write it.
final _level = RegExp(
  r'(?<!\p{L})lvl?(s?)(?:[.:]?\s*(?=\d)|(?!\p{L}))',
  caseSensitive: false,
  unicode: true,
);
final _versus = RegExp(r'\bvs(?:\.|\b)', caseSensitive: false);

/// Magic points. The two letters were read as "miles per".
final _mp = RegExp(r'(?<![\p{L}-])MP(?=s?(?!\p{L}))', unicode: true);

/// A letter by itself at the end of a sentence that more comes after, or
/// before an ellipsis.
final _lastLetter = RegExp(
  r'(?<![\p{L}\p{N}.&'
  "'"
  r'-])([A-Z])(\.+|…+)(?=\S*\s+[^\p{L}\p{N}]*(\p{L}))',
  unicode: true,
);

/// The names of the letters.
const _letterNames = {
  'A': 'ay', 'B': 'bee', 'C': 'see', 'D': 'dee', 'E': 'ee', 'F': 'eff', //
  'G': 'jee',
  'H': 'aitch',
  'I': 'eye',
  'J': 'jay',
  'K': 'kay',
  'L': 'ell',
  'M': 'em',
  'N': 'en', 'O': 'oh', 'P': 'pee', 'Q': 'cue', 'R': 'ar', 'S': 'ess',
  'T': 'tee', 'U': 'you', 'V': 'vee', 'W': 'double you', 'X': 'ex',
  'Y': 'why', 'Z': 'zee',
};

final _hyphened = RegExp(r'(\p{L}+)-(?=(\p{L}+))', unicode: true);

/// Openings that need their hyphen: "re-entered" without it became "rented".
const _openings = {'re', 'co', 'de', 'pre'};

/// "Kyaaaa" and "Gwaaah", which are said in two breaths of the same sound:
/// any other way to write them came out short, or as another word.
final _scream = RegExp(
  r'(a)a{2,}h*(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);

/// "Mm-hmm" and "Mhm", for yes.
final _nod = RegExp(
  r'(?<![\p{L}-])(?:m+[- ]?hm+|h?m{2,}[- ]hm+)(?![\p{L}-])',
  caseSensitive: false,
  unicode: true,
);

/// "Mmm", "Hmm" and "Nn". Of all ways to write a hum the voices only hum
/// "Hm": the others came out as "mim", "mean" or "then".
final _hum = RegExp(
  r'(?<![\p{L}-]|\d\s?)(?:h*m{2,}h?|h+m+|h*n{2,}h?|h+n+h?)(?![\p{L}-])',
  caseSensitive: false,
  unicode: true,
);

/// "Nngh" and "Hngh", a groan.
final _groan = RegExp(
  r'(?<![\p{L}-])[hu]?n+gh+(?![\p{L}-])',
  caseSensitive: false,
  unicode: true,
);
final _long = RegExp(r'(m)\1{3,}', caseSensitive: false);
final _stretched = RegExp(r'([aeiouyhwmnrsz])\1{2,}', caseSensitive: false);

/// "Ufufufu", "Hehehe" and "Kukuku". Written in one word the laughs came out
/// as other words, or with sounds missing.
final _laugh = RegExp(
  r'(?<!\p{L})(?:'
  r'(?:u-)?(u?)((?:fu){2,}|fu(?:[- ]fu){2,})|'
  r'(gu|mu|ni|nu|o)?((?:he|hi){2,}|(?:ho|ku|ke|shi){3,}|ku(?:[- ]ku){2,})'
  r')[uh]?(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);
final _laughPart = RegExp('fu|he|hi|ho|ku|ke|shi', caseSensitive: false);

/// How its parts are written for them to be said as in Japanese.
const _laughs = {
  'fu': 'foo', 'he': 'heh', 'hi': 'hee', 'ho': 'ho', 'ku': 'koo', //
  'ke': 'keh', 'shi': 'shee',
  'u': 'oo', 'gu': 'goo', 'mu': 'moo', 'ni': 'nee', 'nu': 'noo', 'o': 'oh',
};

/// No laugh goes on for longer, however long it is written.
const _longestLaugh = 6;

final _letter = RegExp(r'^\p{L}', unicode: true);

/// Where a stretched "o" or "e" was most likely two of them, as in "Boooom"
/// and "Eeeek", and not one, as in "Noooo" and "Yeees".
final _twoOs = RegExp(
  r'[mkdf]|sh|l(?!d)|n(?![\p{L}])',
  caseSensitive: false,
  unicode: true,
);
final _twoEs = RegExp(
  r'[ktpdn]|(?!\p{L})',
  caseSensitive: false,
  unicode: true,
);
final _oosBefore = RegExp(r'[bhmwz]$', caseSensitive: false);

/// "W-What": the letter alone would be read out by its name.
final _stutter = RegExp(
  r'(?<![\p{L}\d-])(?:([\p{L}]|[CSTWcstw]h)-)+(?=\1)(?=\p{L})',
  caseSensitive: false,
  unicode: true,
);

const _currencies = {
  r'$': ('dollar', 'dollars'), '€': ('euro', 'euros'), //
  '£': ('pound', 'pounds'), '¥': ('yen', 'yen'),
};

/// [text] in letters, words and marks that a model which reads plain text can
/// be expected to know: numbers and signs as words, straight quotation marks,
/// no accents and nothing that isn't read out. What the model makes of the
/// marks that are left is up to its engine.
///
/// The spellings of hums, cries and hyphened words are changed for a voice that
/// stumbles over them. One that [readsSounds] is given them as they are
/// written, only no longer than three letters of a kind.
String plainText(String text, {bool readsSounds = false}) => text
    .replaceAll(RegExp('[“”„‟«»″]'), '"')
    .replaceAll(RegExp('[‘’‚‛′´`]'), "'")
    .replaceAll(RegExp('[‐‑‒－]'), '-')
    .replaceAllMapped(
      _marked,
      (match) => unorm.nfd(match[0]!).replaceAll(_accents, ''),
    )
    .replaceAll(_unspoken, ' ')
    .replaceAllMapped(_level, (match) {
      final word = match[1]!.isEmpty ? 'level' : 'levels';
      return RegExp(r'\d').matchAsPrefix(match.input, match.end) == null
          ? word
          : '$word ';
    })
    .replaceAll(_versus, 'versus')
    .replaceAll(_mp, 'em pee')
    .replaceAllMapped(_lastLetter, _named)
    .replaceAllMapped(_nod, (match) => _like(match[0]!, 'hm, hm'))
    .replaceAllMapped(
      _hum,
      (match) => readsSounds && match[0]!.toLowerCase().contains('m')
          ? match[0]!.replaceAllMapped(_long, (long) => long[1]! * 3)
          : _like(match[0]!, 'hm'),
    )
    .replaceAllMapped(_groan, (match) => _like(match[0]!, 'ugh'))
    .replaceAllMapped(
      _hyphened,
      (match) => readsSounds ? match[0]! : _apart(match),
    )
    .replaceAllMapped(_range, (match) {
      final (from, to) = (BigInt.parse(match[1]!), BigInt.parse(match[2]!));
      return '${match[1]}${from < to ? ' to ' : ' '}${match[2]}';
    })
    .replaceAllMapped(_againstNumber, (match) => '${match[1] ?? ''} ')
    .replaceAll(_minus, 'minus ')
    .replaceAllMapped(_number, _spoken)
    .replaceAllMapped(_laugh, _laughed)
    .replaceAllMapped(
      _scream,
      (match) => readsSounds ? '${match[1]}aa' : '${match[1]}a-aah',
    )
    .replaceAllMapped(
      _stretched,
      (match) =>
          readsSounds && _staysLong(match) ? match[0]! : _shortened(match),
    )
    .replaceAll(_stutter, '')
    .replaceAll('@', ' at ')
    .replaceAll('%', ' percent')
    .replaceAll('&', ' and ')
    .replaceAll('+', ' plus ')
    .replaceAll('=', ' equals ');

/// The "S" of "a size S. Or an M" as "ess". With only the letter the voice
/// takes it for an initial and reads on without a rest.
String _named(Match match) {
  final letter = match[1]!;
  final isName = letter == 'I'
      // "It was I." is read well, but not "I... I don't know."
      ? match[2] != '.'
      : match[2] == '.'
      ? !isInitial(match.input, match.start)
      // "W... what?" is a stutter.
      : match[3]!.toUpperCase() != letter;
  return isName ? '${_letterNames[letter]}${match[2]}' : match[0]!;
}

/// The parts of "omui-sama" with a space for the hyphen, which the voice reads
/// out as "dash" in words it doesn't know. It stays in "T-shirt", in "W-What"
/// and in short sounds said again, as in "he-he".
String _apart(Match match) {
  final (part, next) = (match[1]!, match[2]!);
  final lower = part.toLowerCase();
  final stays =
      part.length == 1 ||
      next.length == 1 ||
      _openings.contains(lower) ||
      part.length == 2 && next.toLowerCase().startsWith(lower);
  return stays ? match[0]! : '$part ';
}

String _laughed(Match match) {
  final start = (match[1] ?? match[3] ?? '').toLowerCase();
  final parts = _laughPart.allMatches(match[2] ?? match[4]!);
  final laugh = [
    ?_laughs[start],
    for (final part in parts.take(_longestLaugh))
      _laughs[part[0]!.toLowerCase()]!,
  ].join('-');
  return _like(match[0]!, laugh);
}

/// [sound] with a capital where [written] has one.
String _like(String written, String sound) =>
    written[0] == written[0].toUpperCase()
    ? sound[0].toUpperCase() + sound.substring(1)
    : sound;

/// Whether the letters are the end of a cry or part of a hum, which a voice that
/// reads those needs all of.
bool _staysLong(Match match) => switch (match[1]!.toLowerCase()) {
  'a' => _letter.matchAsPrefix(match.input.substring(match.end)) == null,
  'm' =>
    _hum
        .allMatches(match.input)
        .any((hum) => hum.start <= match.start && match.end <= hum.end),
  _ => false,
};

/// A sound written long, as briefly as the word is written otherwise.
String _shortened(Match match) {
  final letter = match[1]!;
  final before = match.input.substring(0, match.start);
  final two = switch (letter.toLowerCase()) {
    'o' =>
      _twoOs.matchAsPrefix(match.input, match.end) != null ||
          !_letter.hasMatch(match.input.substring(match.end)) &&
              _oosBefore.hasMatch(before),
    'e' => _twoEs.matchAsPrefix(match.input, match.end) != null,
    // "Hmm", "Shh", "Grr", "Pss" and "Zzz".
    'a' || 'i' || 'u' || 'y' || 'w' || 'n' => false,
    _ => true,
  };
  return two ? letter + letter.toLowerCase() : letter;
}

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
      // "A five dollar bill."
      match[6] != null || match[2] == '1' && match[3]!.isEmpty && scale == null
          ? currency.$1
          : currency.$2,
    if (match[6] != null) '',
  ].join(' ');
}
