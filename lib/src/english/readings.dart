import 'accent.dart';
import 'pronouncer.dart';
import 'sentences.dart';

/// How words sound that an app has learned: from an AI model, or from its
/// user. They come before the dictionary, so either can be corrected. The
/// pronouncers that share one follow it as it changes.
class WordReadings {
  final _symbols = <String, String>{};

  /// [word] as it is kept: one name in capitals or with accents is the same.
  static String keyOf(String word) =>
      EnglishPronouncer.bare(word.replaceAll('’', "'")).toLowerCase();

  /// Takes [readings] in place of the ones before: words with how they sound
  /// to an American, in Kokoro's symbols ([checkedReading]).
  void replaceAll(Map<String, String> readings) {
    _symbols.clear();
    addAll(readings);
  }

  void addAll(Map<String, String> readings) {
    for (final MapEntry(key: word, value: symbols) in readings.entries) {
      if (symbols.isNotEmpty) _symbols[keyOf(word)] = symbols;
    }
  }

  bool has(String word) => _symbols.containsKey(keyOf(word));

  String? of(String word, EnglishAccent accent) {
    if (_symbols.isEmpty) return null;
    final symbols = _symbols[keyOf(word)];
    return symbols == null || accent == EnglishAccent.american
        ? symbols
        : _inBritish(symbols);
  }
}

const _vowels = 'AIOWYiuæɑɔəɛɜɪʊʌᵊᵻ';

/// An American reading in the symbols of a British voice.
String _inBritish(String symbols) => symbols
    .replaceAll('ɜɹ', 'ɜː')
    .replaceAll('ɑɹ', 'ɑː')
    .replaceAll('ɔɹ', 'ɔː')
    // An r is only said before a vowel.
    .replaceAll(RegExp('ɹ(?![ˈˌ]?[$_vowels])'), '')
    .replaceAllMapped(RegExp('[ɑɔu](?!ː)'), (match) => '${match[0]}ː')
    .replaceAll('ˈi', 'ˈiː')
    .replaceAll('O', 'Q')
    .replaceAll('æ', 'a')
    .replaceAll('ᵻ', 'ɪ')
    .replaceAll('T', 't');

/// A word that nothing is known of, with a sentence it is in.
class UnknownWord {
  const UnknownWord(this.text, this.sentence, {this.guess});

  final String text;
  final String sentence;

  /// How it is read for now; null when it is left out.
  final String? guess;
}

/// The words of [text] that [pronouncer] has to guess or leaves out, each
/// once and in the order they come. Screams aren't among them, nor words
/// made of two known ones. A long text is gone through a little at a time,
/// so that the app doesn't stand still.
Future<List<UnknownWord>> unknownWordsIn(
  String text,
  EnglishPronouncer pronouncer,
) async {
  final found = <String, UnknownWord>{};
  final watch = Stopwatch()..start();
  for (final place in splitSentences(text)) {
    if (watch.elapsedMilliseconds > 8) {
      await Future<void>.delayed(Duration.zero);
      watch.reset();
    }
    final sentence = place.of(text);
    final said = pronouncer.pronounce(sentence);
    for (final (word, guess) in [
      for (final word in said.guessed)
        if (!word.isSure) (word.text, word.symbols),
      for (final word in said.unread) (word.text, null),
    ]) {
      if (EnglishPronouncer.isDrawnOut(word)) continue;
      found.putIfAbsent(
        WordReadings.keyOf(word),
        () => UnknownWord(
          word,
          sentence.length > 200 ? _around(sentence, word) : sentence,
          guess: guess,
        ),
      );
    }
  }
  return found.values.toList();
}

String _around(String sentence, String word) {
  final at = sentence.indexOf(word);
  if (at < 0) return sentence.substring(0, 200);
  final from = at < 90 ? 0 : at - 90;
  final to = at + 110 > sentence.length ? sentence.length : at + 110;
  return sentence.substring(from, to);
}

/// What tells a model how to write readings. The words go in a message of
/// their own ([askForReadings]).
const readingInstructions = '''
You write how invented names and foreign words in a novel are said aloud, for an American narrator's text to speech voice. You get numbered words, each with a sentence it is in, and sometimes how it is read in the original language or a wish of the listener's. Those two decide; otherwise use what a careful narrator would say. Japanese names keep their Japanese vowels and even rhythm in the sounds English has.

Use only these symbols:
Consonants: b d f h j k l m n p s t v w z as in IPA, so j is the y in "yes"; ɡ (go) ŋ (sing) ɹ (red) ʃ (she) ʒ (vision) ʧ (chair) ʤ (joy) θ (thin) ð (this)
Vowels: A (day) I (my) O (go) W (now) Y (boy) i (see) u (too) ɑ (father) ɔ (law) æ (cat) ɛ (bed) ɪ (sit) ʊ (book) ʌ (cup) ə (about) ɜɹ (bird) əɹ (over)
Stress: ˈ right before the vowel of the strongest syllable, exactly once, and ˌ before that of a weaker stressed one in a long word. No length marks, spaces or slashes.

Examples:
Shirogane | ʃˌiɹOɡˈɑnA
Kazuya | kɑzˈujə
Seraphine | sˈɛɹəfˌin
Kael | kˈAl
Vorngard | vˈɔɹnɡˌɑɹd

Answer with one line for each word: its number, the word, and the symbols, as in "1 | Kazuya | kɑzˈujə". Nothing else.''';

/// The message that asks for [words]. [hints] has, by [WordReadings.keyOf],
/// what else is known of a word, such as its reading in the original.
String askForReadings(
  List<UnknownWord> words, {
  Map<String, String> hints = const {},
}) => [
  for (final (i, word) in words.indexed)
    '${i + 1} | ${word.text} | ${word.sentence.replaceAll(RegExp(r'\s+'), ' ')}'
        '${switch (hints[WordReadings.keyOf(word.text)]) {
          final hint? => ' | $hint',
          null => '',
        }}',
].join('\n');

/// The readings in a model's [answer] to [askForReadings], by the words'
/// own spelling. A word whose reading can't be used is missing.
Map<String, String> readingsFrom(String answer, List<UnknownWord> words) {
  final found = <String, String>{};
  for (final line in answer.split('\n')) {
    final parts = [for (final part in line.split('|')) part.trim()];
    if (parts.length < 3) continue;
    final number = int.tryParse(parts[0].replaceAll(RegExp(r'\D'), ''));
    if (number == null || number < 1 || number > words.length) continue;
    final word = words[number - 1].text;
    // A line that has slipped would give one name the sound of another.
    if (WordReadings.keyOf(parts[1].replaceAll(RegExp('[*"`]'), '')) !=
        WordReadings.keyOf(word)) {
      continue;
    }
    final reading = checkedReading(parts[2]);
    if (reading != null && reading.length <= word.length * 3 + 4) {
      found[word] = reading;
    }
  }
  return found;
}

/// Usual IPA for what Kokoro writes with symbols of its own.
const _sameSound = {
  'eɪ': 'A', 'aɪ': 'I', 'oʊ': 'O', 'əʊ': 'O', 'aʊ': 'W', 'ɔɪ': 'Y', //
  'd͡ʒ': 'ʤ', 't͡ʃ': 'ʧ', 'dʒ': 'ʤ', 'tʃ': 'ʧ', 'ɚ': 'əɹ', 'ɝ': 'ɜɹ',
  'g': 'ɡ', 'r': 'ɹ', 'ɾ': 'ɹ', 'e': 'ɛ', 'a': 'ɑ', 'o': 'O', 'ɯ': 'u',
  'ː': '', ':': '', "'": 'ˈ', '.': '', ' ': '', '/': '', '[': '', ']': '',
  '`': '', '*': '', '"': '',
};
final _known = RegExp('^[bdfhjklmnpstvwzɡŋɹʃʒʧʤθðˈˌ$_vowels]+\$');

/// [symbols] as Kokoro takes them, with usual IPA put in its own symbols, or
/// null when there is something in it that Kokoro has no sound for.
String? checkedReading(String symbols) {
  var reading = symbols;
  for (final MapEntry(key: ipa, value: own) in _sameSound.entries) {
    reading = reading.replaceAll(ipa, own);
  }
  // Dictionaries mark the syllable; here the mark is on its vowel.
  reading = reading.replaceAllMapped(
    RegExp('([ˈˌ])([^ˈˌ$_vowels]+)(?=[$_vowels])'),
    (match) => '${match[2]}${match[1]}',
  );
  if (!_known.hasMatch(reading) ||
      RegExp('[ˈˌ](?![$_vowels])').hasMatch(reading)) {
    return null;
  }
  final vowel = reading.indexOf(RegExp('[$_vowels]'));
  if (vowel < 0) return null;
  // Only the first of several strong ones stays so.
  final strong = reading.indexOf('ˈ');
  if (strong < 0) {
    reading = reading.replaceAll('ˌ', '');
    final at = reading.indexOf(RegExp('[$_vowels]'));
    return '${reading.substring(0, at)}ˈ${reading.substring(at)}';
  }
  return reading.substring(0, strong + 1) +
      reading.substring(strong + 1).replaceAll('ˈ', 'ˌ');
}

/// The reading of a word that a person has written as it sounds, such as
/// "shee-roh-GAH-nay": each part is said as English would, and the one in
/// capitals is the strongest, or else the one before the last. Null when
/// there is nothing to say in it. [pronouncer] has to be American.
String? readingOfRespelling(String respelling, EnglishPronouncer pronouncer) {
  final parts = respelling
      .split(RegExp(r'[^\p{L}\p{M}]+', unicode: true))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) return null;
  if (parts.length == 1) {
    // One word is said as such, unless the guesser would spell it out.
    return checkedReading(
      pronouncer.pronounce(parts.single.toLowerCase()).symbols,
    );
  }
  var strong = parts.indexWhere(
    (part) => part.length > 1 && part == part.toUpperCase(),
  );
  if (strong < 0) strong = parts.length - 2;
  final said = StringBuffer();
  for (final (i, part) in parts.indexed) {
    final symbols = pronouncer
        .pronounce(part.toLowerCase())
        .symbols
        .replaceAll(RegExp('[ˈˌ]'), '');
    final vowel = symbols.indexOf(RegExp('[$_vowels]'));
    said.write(
      i == strong && vowel >= 0
          ? '${symbols.substring(0, vowel)}ˈ${symbols.substring(vowel)}'
          : symbols,
    );
  }
  return checkedReading('$said');
}
