import 'accent.dart';

/// One Japanese syllable in the usual Latin spelling: a consonant that may
/// be doubled, a vowel, long or short, and an n that closes it. Japanese has
/// no "si", "tu" or "ye", which tells most other words apart.
final _syllable = RegExp(
  r'(ssh|tch|cch|tts|kk|ss|tt|pp)?'
  r'((?:sh|ch|j)(?=[aiuo])|(?:[kgnhbpmr]y|y)(?=[auo])|ts(?=u)|[kgnbpmr]'
  r'|[sz](?=[aueo])|[td](?=[aeo])|h(?=[aieo])|f(?=u)|w(?=a))?'
  r'(aa|ai|ii|uu|ei|ee|ou|oo|a|i|u|e(?!u)|o)'
  r"(n(?![aiueoy])'?)?",
);

const _doubled = {
  'kk': 'k', 'ss': 's', 'tt': 't', 'pp': 'p', //
  'ssh': 'ʃ', 'tch': 'ʧ', 'cch': 'ʧ', 'tts': 'ts',
};

const _consonants = {
  'sh': 'ʃ', 'ch': 'ʧ', 'j': 'ʤ', 'g': 'ɡ', 'y': 'j', 'r': 'ɹ', //
  'ky': 'kj', 'gy': 'ɡj', 'ny': 'nj', 'hy': 'hj', 'by': 'bj', 'py': 'pj',
  'my': 'mj', 'ry': 'ɹj',
};

const _vowels = {
  'a': 'ɑ', 'aa': 'ɑ', 'ai': 'I', 'i': 'i', 'ii': 'i', 'u': 'u', //
  'uu': 'u', 'ei': 'A', 'ee': 'A', 'o': 'O', 'oo': 'O', 'ou': 'O',
};

/// Cries of one syllable that translations leave as they are.
const _cries = {'ei', 'kya', 'kyaa', 'gya', 'gyaa', 'nya', 'nyaa', 'ryaa'};

/// How the vowels that differ are written for a British voice.
const _british = {'ɑ': 'ɑː', 'u': 'uː', 'O': 'Q'};

/// How an English narrator would say a Japanese name such as "Shirogane",
/// in Kokoro's symbols, or null when [word] isn't spelled like one from end
/// to end. English spelling rules would make "shy-ro-gain" of it.
///
/// A single syllable is as likely to be anything else, so it is only read
/// with [evenShort], or when it is a cry such as "Ei!".
String? pronounceRomaji(
  String word, {
  EnglishAccent accent = EnglishAccent.american,
  bool evenShort = false,
}) {
  final text = word.toLowerCase();
  final syllables = <(String, String)>[];
  var at = 0;
  while (at < text.length) {
    final match = _syllable.matchAsPrefix(text, at);
    if (match == null) return null;
    final [doubled, consonant, vowel!, closing] = match.groups([1, 2, 3, 4]);
    // A doubled letter stands in place of the syllable's own consonant.
    if (doubled != null && (consonant != null || at == 0)) return null;
    at = match.end;
    final closed =
        closing != null || (_syllable.matchAsPrefix(text, at)?[1] != null);
    final start = doubled != null
        ? _doubled[doubled]!
        : _consonants[consonant] ?? consonant ?? '';
    final sound = vowel == 'e'
        ? (at == text.length && !closed ? 'A' : 'ɛ')
        : _vowels[vowel]!;
    final velar = at < text.length && 'kg'.contains(text[at]);
    syllables.add((
      start,
      sound + (closing == null ? '' : (velar ? 'ŋ' : 'n')),
    ));
  }
  if (syllables.isEmpty) return null;
  if (syllables.length < 2 && !evenShort && !_cries.contains(text)) return null;
  final strong = syllables.length < 2 ? 0 : syllables.length - 2;
  final result = StringBuffer();
  for (final (i, (start, rest)) in syllables.indexed) {
    final stress = i == strong ? 'ˈ' : (i == 0 && strong > 1 ? 'ˌ' : '');
    var sound = rest;
    if (accent == EnglishAccent.british) {
      final vowel = rest[0];
      final long = vowel == 'i' && i == strong ? 'iː' : _british[vowel];
      sound = (long ?? vowel) + rest.substring(1);
    }
    result.write('$start$stress$sound');
  }
  return result.toString();
}
