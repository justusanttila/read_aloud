import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'accent.dart';
import 'dictionary.dart';
import 'numbers.dart';
import 'readings.dart';
import 'romaji.dart';
import 'word_guesser.dart';

/// A word the voice skips: the dictionary doesn't have it, and it can't be
/// guessed.
class UnreadWord {
  const UnreadWord(this.text, this.start);

  final String text;

  /// Where it is in the text that was looked up.
  final int start;

  int get end => start + text.length;

  @override
  String toString() => 'UnreadWord($text, $start)';
}

/// A word the dictionary lacks, read the way its spelling suggests.
class GuessedWord {
  const GuessedWord(this.text, this.start, this.symbols, {this.isSure = false});

  final String text;

  /// Where it is in the text that was looked up.
  final int start;

  /// How it is read, in Kokoro's symbols.
  final String symbols;

  /// Whether it is made of two known words, which leaves little to guess.
  final bool isSure;

  int get end => start + text.length;

  @override
  String toString() => 'GuessedWord($text, $start, $symbols)';
}

/// How a text sounds, in Kokoro's symbols.
class Pronunciation {
  const Pronunciation(
    this.symbols, {
    required this.guessed,
    required this.unread,
    required this.wordCount,
  });

  final String symbols;
  final List<GuessedWord> guessed;
  final List<UnreadWord> unread;

  /// How many words the text has, those of numbers and the unread ones
  /// included.
  final int wordCount;
}

const _primary = 'ˈ';
const _secondary = 'ˌ';
const _vowels = 'AIOQWYaiuæɑɒɔəɛɜɪʊʌᵻ';
const _consonants = 'bdfhjklmnpstvwzðŋɡɹɾʃʒʤʧθ';
const _diphthongs = 'AIOQWYʤʧ';
const _flapsAfter = 'AIOWYiuæɑəɛɪɹʊʌ';
const _pauses = ';:,.!?—…';

const _titles = {'Mr', 'Mrs', 'Ms', 'Dr', 'St', 'Esq'};

/// One and many of each currency.
const _currencies = {
  r'$': ('dollar', 'dollars'), '£': ('pound', 'pounds'), //
  '€': ('euro', 'euros'), '¥': ('yen', 'yen'),
};
const _largeWords = {'hundred', 'thousand', 'million', 'billion', 'trillion'};

const _symbolWords = {'%': 'percent', '&': 'and', '+': 'plus', '@': 'at'};

/// A word cut off by an apostrophe, and how it sounds after a name the
/// dictionary has, as in "Tokyo'll".
const _endings = {
  EnglishAccent.american: {
    "'ll": 'əl', "'ve": 'əv', "'re": 'əɹ', "'d": 'd', "'m": 'm', //
  },
  EnglishAccent.british: {
    "'ll": 'əl', "'ve": 'əv', "'re": 'ə', "'d": 'd', "'m": 'm', //
  },
};

final _token = RegExp(
  r"(?<word>[\p{L}\p{M}]+(?:['’][\p{L}\p{M}]+)*)"
  r'|(?<number>\d+(?:[.,]\d+)*\p{L}*)'
  r'|(?<space>\s+)'
  r'|(?<ellipsis>\.{2,})'
  r'|(?<dash>--+)'
  r'|(?<other>.)',
  unicode: true,
  dotAll: true,
);
final _asciiWord = RegExp(r"^[A-Za-z'-]+$");
final _marks = RegExp(r'\p{M}+', unicode: true);
final _joined = RegExp('[æœøłđðþßÆŒØŁĐÐÞ]');
const _plain = {
  'æ': 'ae', 'œ': 'oe', 'ø': 'o', 'ł': 'l', 'đ': 'd', 'ð': 'th', 'þ': 'th', //
  'ß': 'ss', 'Æ': 'Ae', 'Œ': 'Oe', 'Ø': 'O', 'Ł': 'L', 'Đ': 'D', 'Ð': 'Th',
  'Þ': 'Th',
};
final _doubled = RegExp(r'([bcdgklmnprstvxz])\1ing$|cking$');

/// The same letter three times or more: no word has that, only one drawn out
/// in a shout.
final _drawnOut = RegExp(r'(\p{L})\1{2,}', unicode: true, caseSensitive: false);
final _doubleConsonant = RegExp(r'([bdfgjlmnrvz])\1');
final _lastH = RegExp(r'(?<=[aeiou])h+$');

/// Turns English into sound symbols by looking each word up, following the
/// rules of Misaki, which Kokoro was trained with. This is the basic lookup:
/// it doesn't look at a word's part of speech. Words it can't find are guessed, or left out without a [guesser]; it reports
/// both.
class EnglishPronouncer {
  const EnglishPronouncer(
    this.dictionary, {
    this.guesser,
    this.readings,
    this.accent = EnglishAccent.american,
  });

  /// Reads the dictionary and the guesser from the app's assets in [folder].
  static Future<EnglishPronouncer> load({
    EnglishAccent accent = EnglishAccent.american,
    WordReadings? readings,
    String folder = 'assets/english',
  }) async => EnglishPronouncer(
    await EnglishDictionary.load(accent: accent, folder: folder),
    guesser: await WordGuesser.load(accent: accent, folder: folder),
    readings: readings,
    accent: accent,
  );

  /// One for every accent, for a model whose voices have both.
  static Future<Map<EnglishAccent, EnglishPronouncer>> loadAll({
    WordReadings? readings,
    String folder = 'assets/english',
  }) async => {
    for (final accent in EnglishAccent.values)
      accent: await load(accent: accent, readings: readings, folder: folder),
  };

  /// The dictionary and the guesser have to be of the same accent.
  final EnglishAccent accent;
  final EnglishDictionary dictionary;
  final WordGuesser? guesser;

  /// What an app has learned of words, before the dictionary.
  final WordReadings? readings;

  bool get _british => accent == EnglishAccent.british;

  /// The vowel of the endings in "boxes" and "waited".
  String get _weak => _british ? 'ɪ' : 'ᵻ';

  Pronunciation pronounce(String text) {
    final pieces = _pieces(text);
    final unread = <UnreadWord>[];
    final guessed = <GuessedWord>[];
    var words = 0;
    // From the end backwards: how "the" and "to" sound depends on the word
    // after them.
    var next = const _Next();
    for (final piece in pieces.reversed) {
      final sounds = <String?>[];
      if (piece.symbols != null) {
        next = next.before(piece.symbols!, '');
        continue;
      }
      words++;
      final whole = piece.words.join('-');
      if (piece.words.length > 1) {
        final sound = _learned(whole) ?? _word(whole, next);
        if (sound != null) {
          piece.symbols = sound;
          next = next.before(sound, whole);
          continue;
        }
      }
      var end = piece.start + whole.length;
      for (final word in piece.words.reversed) {
        final start = end - word.length;
        final isShout = _drawnOut.hasMatch(word);
        var sound = _learned(word);
        sound ??= isShout ? _knownShout(word, next) : _word(word, next);
        if (sound == null) {
          final name = _withoutEnding(word);
          final guess = isShout ? _guessShout(name) : _guess(name);
          if (guess == null) {
            unread.add(UnreadWord(name, start));
          } else {
            guessed.add(
              GuessedWord(
                name,
                start,
                _forKokoro(guess),
                isSure: _compound(bare(name).toLowerCase()) != null,
              ),
            );
            sound = _withEnding(guess, word.substring(name.length));
          }
        }
        sounds.insert(0, sound);
        if (sound != null) next = next.before(sound, word);
        end = start - 1;
      }
      piece.symbols = _join(piece.words, sounds);
    }
    final symbols = _forKokoro(pieces.map((p) => p.symbols ?? '').join())
        .replaceAll(RegExp(r'\s+'), ' ')
        // Left by a word that was skipped just before a comma.
        .replaceAllMapped(RegExp(r' ([;:,.!?…”)])'), (match) => match[1]!)
        .trim();
    return Pronunciation(
      symbols,
      guessed: guessed.reversed.toList(),
      unread: unread.reversed.toList(),
      wordCount: words,
    );
  }

  /// The sound of [word] as the app has learned it, also as "Aldric's".
  String? _learned(String word) {
    final readings = this.readings;
    if (readings == null) return null;
    final whole = readings.of(word, accent);
    if (whole != null) return whole;
    final name = _withoutEnding(word);
    final sound = name == word ? null : readings.of(name, accent);
    return sound == null
        ? null
        : _withEnding(sound, word.substring(name.length));
  }

  /// Whether [word] is only a word or a scream drawn out, as "Nooooo".
  static bool isDrawnOut(String word) => _drawnOut.hasMatch(word);

  /// Two of Misaki's sounds are written differently for Kokoro.
  static String _forKokoro(String symbols) =>
      symbols.replaceAll('ɾ', 'T').replaceAll('ʔ', 't');

  /// The sound of "Nooooo" or "Goood", when it is a word drawn out.
  String? _knownShout(String word, _Next next) {
    final lower = word.toLowerCase();
    for (final letters in [r'$1$1', r'$1']) {
      final short = lower.replaceAllMapped(
        _drawnOut,
        (match) => letters.replaceAll(r'$1', match[1]!),
      );
      if (dictionary.has(short)) return _word(short, next);
    }
    return null;
  }

  /// The sound of a scream such as "Gyaaaaah": what is left of it without the
  /// letters that only make it longer.
  String? _guessShout(String word) {
    if (guesser == null) return null;
    final lower = bare(word).toLowerCase();
    final short = lower.replaceAllMapped(_drawnOut, (match) => match[1]!);
    return pronounceRomaji(
          short
              .replaceAllMapped(_doubleConsonant, (match) => match[1]!)
              .replaceAll(_lastH, ''),
          accent: accent,
          evenShort: true,
        ) ??
        _guess(short);
  }

  String? _guess(String word) {
    final guesser = this.guesser;
    if (guesser == null) return null;
    final plain = bare(word);
    final lower = plain.toLowerCase();
    // A shouted name sounds like the name.
    return _compound(lower) ??
        guesser.guess(
          plain.length > 1 && plain == plain.toUpperCase()
              ? EnglishDictionary.capitalise(lower)
              : plain,
        );
  }

  /// The sound of a word made of two that the dictionary has, such as
  /// "guildmaster" or "manastone".
  String? _compound(String word) {
    const shortest = 4;
    for (var cut = word.length - shortest; cut >= shortest; cut--) {
      final first = dictionary.plain(word.substring(0, cut));
      final second = dictionary.plain(word.substring(cut));
      if (first != null && second != null) {
        return first + _stressed(second, -0.5);
      }
    }
    return null;
  }

  /// [word] in plain letters: Tōkyō and café become Tokyo and cafe.
  static String bare(String word) => unorm
      .nfkd(word)
      .replaceAll(_marks, '')
      .replaceAllMapped(_joined, (match) => _plain[match[0]]!);

  /// [sound] with what follows the apostrophe, as in "Aldric's".
  String _withEnding(String sound, String ending) =>
      switch (ending.toLowerCase()) {
        '' => sound,
        "'s" => _plural(sound),
        final other => '$sound${_endings[accent]![other]}',
      };

  String _plural(String sound) {
    final last = sound[sound.length - 1];
    if ('ptkfθ'.contains(last)) return '${sound}s';
    if ('szʃʒʧʤ'.contains(last)) return '$sound${_weak}z';
    return '${sound}z';
  }

  /// Words, with the parts of "half-elf" as one piece, and the marks between
  /// them already as symbols.
  List<_Piece> _pieces(String text) {
    final pieces = <_Piece>[];
    final tokens = _token.allMatches(text).toList();
    var quoteOpens = true;
    // Whether a straight quote was opened and not closed yet.
    var isOpen = false;
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final value = token[0]!;
      if (token.namedGroup('word') != null) {
        final word = value.replaceAll('’', "'");
        // Apostrophes that belong to the word: 'em, runnin'
        final before = i > 0 ? tokens[i - 1][0]! : '';
        final after = i + 1 < tokens.length ? tokens[i + 1][0]! : '';
        if (_isApostrophe(before) && dictionary.gold("'$word") != null) {
          pieces.add(_Piece.word("'$word", token.start - 1));
        } else if (_isApostrophe(after) &&
            word.endsWith('in') &&
            !dictionary.has(word) &&
            dictionary.has('${word}g')) {
          pieces.add(_Piece.word("$word'", token.start));
        } else {
          pieces.add(_Piece.word(word, token.start));
        }
        while (i + 2 < tokens.length &&
            _isHyphen(tokens[i + 1][0]!) &&
            tokens[i + 2].namedGroup('word') != null &&
            pieces.last.words.isNotEmpty) {
          pieces.last.words.add(tokens[i + 2][0]!.replaceAll('’', "'"));
          i += 2;
        }
        quoteOpens = false;
      } else if (token.namedGroup('number') != null) {
        i = _number(tokens, i, pieces);
        quoteOpens = false;
      } else if (token.namedGroup('space') != null) {
        pieces.add(_Piece.symbols(' '));
        quoteOpens = true;
        if (value.contains('\n')) isOpen = false;
      } else {
        final spaced =
            i > 0 &&
            i + 1 < tokens.length &&
            tokens[i - 1].namedGroup('space') != null &&
            tokens[i + 1].namedGroup('space') != null;
        // "Mr." and "Dr." have a full stop that isn't a pause.
        if (value == '.' &&
            i + 1 < tokens.length &&
            pieces.isNotEmpty &&
            pieces.last.words.length == 1 &&
            _titles.contains(pieces.last.words.single)) {
          pieces.last.words[0] += '.';
          continue;
        }
        // "3-4" and "10-year-old", and "-5".
        if (_isHyphen(value) || value == '–') {
          final before = i > 0 && tokens[i - 1].namedGroup('number') != null;
          final after =
              i + 1 < tokens.length &&
              tokens[i + 1].namedGroup('number') != null;
          final alone = i == 0 || tokens[i - 1].namedGroup('space') != null;
          if (before && after || alone && after) {
            pieces
              ..add(_Piece.symbols(' '))
              ..add(_Piece.word(before ? 'to' : 'minus', token.start))
              ..add(_Piece.symbols(' '));
            continue;
          }
          if ((before || after) && _isHyphen(value) && !spaced) {
            pieces.add(_Piece.symbols(' '));
            continue;
          }
        }
        final word = _symbolWords[value];
        if (word != null) {
          pieces
            ..add(_Piece.symbols(' '))
            ..add(_Piece.word(word, token.start))
            ..add(_Piece.symbols(' '));
          continue;
        }
        final symbols = switch (value) {
          _ when token.namedGroup('ellipsis') != null => '…',
          _ when token.namedGroup('dash') != null => '—',
          '—' || '–' || '―' => '—',
          '-' || '‐' || '‑' => spaced ? '—' : '',
          '"' => quoteOpens ? '“' : '”',
          '“' || '«' || '「' || '『' => '“',
          '”' || '»' || '」' || '』' => '”',
          '(' || '[' => '(',
          ')' || ']' => ')',
          '，' || '、' => ',',
          '。' => '.',
          '！' => '!',
          '？' => '?',
          '/' || '_' => ' ',
          _ when _pauses.contains(value) => value,
          _ => '',
        };
        pieces.add(_Piece.symbols(symbols));
        if (value == '"') isOpen = symbols == '“';
        // After a dash one opens, unless it closes "To—".
        quoteOpens =
            '“('.contains(symbols) && symbols.isNotEmpty ||
            symbols == '—' && !isOpen;
      }
    }
    return pieces;
  }

  /// Adds the words of the number at [at] and of what belongs to it, such as
  /// the "$" before or the minutes after. Returns the last token it took.
  int _number(List<RegExpMatch> tokens, int at, List<_Piece> pieces) {
    final token = tokens[at];
    void add(String word) {
      // "twenty-one" is one piece, as if it had been written so.
      final parts = word.split('-');
      final last = pieces.lastOrNull?.symbols;
      if (pieces.isNotEmpty && last != ' ' && !'“('.contains(last ?? 'x')) {
        pieces.add(_Piece.symbols(' '));
      }
      pieces.add(_Piece.word(parts.first, token.start));
      pieces.last.words.addAll(parts.skip(1));
    }

    String? tokenAt(int index) =>
        index < tokens.length ? tokens[index][0] : null;

    // "1,250" is one number, "1,2" are two.
    final value = token[0]!;
    final whole = numberWords(value, and: _british);
    for (final (index, part)
        in (whole == null ? value.split(',') : [value]).indexed) {
      if (index > 0) pieces.add(_Piece.symbols(','));
      numberWords(part, and: _british)?.forEach(add);
    }

    final minutes = tokenAt(at + 2);
    if (tokenAt(at + 1) == ':' &&
        minutes != null &&
        RegExp(r'^[0-5]\d(?:[ap]m)?$').hasMatch(minutes) &&
        RegExp(r'^\d\d?$').hasMatch(value)) {
      final count = int.parse(minutes.substring(0, 2));
      if (count > 0) {
        if (count < 10) add('oh');
        numberWords('$count')!.forEach(add);
      }
      if (minutes.length > 2) add(minutes.substring(2).toUpperCase());
      return at + 2;
    }

    final currency = at == 0 ? null : _currencies[tokenAt(at - 1)];
    if (currency == null) return at;
    // "$5 million" is five million dollars.
    final large = tokenAt(at + 2);
    final hasLarge = tokenAt(at + 1) == ' ' && _largeWords.contains(large);
    if (hasLarge) add(large!);
    add(value == '1' && !hasLarge ? currency.$1 : currency.$2);
    return hasLarge ? at + 2 : at;
  }

  static bool _isApostrophe(String value) =>
      value == "'" || value == '’' || value == '‘';

  static bool _isHyphen(String value) =>
      value == '-' || value == '‐' || value == '‑';

  static String _withoutEnding(String word) {
    final at = word.lastIndexOf("'");
    if (at <= 0) return word;
    final ending = word.substring(at).toLowerCase();
    return ending == "'s" ||
            _endings[EnglishAccent.american]!.containsKey(ending)
        ? word.substring(0, at)
        : word;
  }

  /// The sound of one word, or null when it isn't known.
  String? _word(String word, _Next next) {
    final sound = _plainWord(word, next);
    if (sound != null) return sound;
    final ending = _withoutEnding(word);
    if (ending != word) {
      final tail =
          _endings[accent]![word.substring(ending.length).toLowerCase()];
      final head = tail == null ? null : _plainWord(ending, next);
      if (head != null) return '$head$tail';
    }
    // Tōkyō and café are found as Tokyo and cafe.
    final plain = bare(word);
    return plain == word || plain.isEmpty ? null : _word(plain, next);
  }

  String? _plainWord(String word, _Next next) {
    final special = switch (word) {
      'a' => 'ɐ',
      'A' => next.vowel == null ? 'ˈA' : 'ɐ',
      'am' when next.vowel != null => 'ɐm',
      'an' || 'An' => 'ɐn',
      'I' => 'ˌI',
      'to' || 'To' => switch (next.vowel) {
        null => null,
        true => 'tʊ',
        false => 'tə',
      },
      'in' || 'In' => next.vowel == null ? 'ˈɪn' : 'ɪn',
      'the' || 'The' || 'THE' => next.vowel == true ? 'ði' : 'ðə',
      'used' || 'Used' when next.isTo => _british ? 'jˈuːst' : 'jˈust',
      'St' || 'St.' => _lookup('saint', null, next),
      'vs' || 'vs.' => _lookup('versus', null, next),
      _ => null,
    };
    if (special != null) return special;

    final lower = word.toLowerCase();
    final upper = word.toUpperCase();
    final stress = word == lower ? null : (word == upper ? 2.0 : 0.5);
    var found = word;
    if (word.length > 1 &&
        word != lower &&
        !dictionary.has(word) &&
        (word == upper || word.substring(1) == lower.substring(1)) &&
        (dictionary.has(lower) || _inflected(lower, stress, next) != null)) {
      found = lower;
    }
    if (_isKnown(found)) return _lookup(found, stress, next);
    if (found.endsWith("in'")) {
      final full = '${found.substring(0, found.length - 1)}g';
      return _plainWord(full, next)?.replaceFirst(RegExp(r'ŋ$'), 'n');
    }
    if (found.endsWith("'") && _isKnown(found.substring(0, found.length - 1))) {
      return _lookup(found.substring(0, found.length - 1), stress, next);
    }
    return _inflected(found, stress, next);
  }

  bool _isKnown(String word) {
    if (dictionary.has(word)) return true;
    if (!_asciiWord.hasMatch(word) || word.contains(RegExp("['-]"))) {
      return false;
    }
    if (word.length == 1) return true;
    if (word != word.toUpperCase()) return false;
    // Short capitals are spelled out, like FBI. Longer ones are more likely
    // a shouted name.
    return dictionary.has(word.toLowerCase()) || word.length <= 4;
  }

  String? _lookup(String word, double? stress, _Next next) {
    var key = word;
    if (word == word.toUpperCase() && dictionary.gold(word) == null) {
      key = word.toLowerCase();
    }
    final entry = dictionary.gold(key) ?? dictionary.silver(key);
    final sound = switch (entry) {
      final Map<dynamic, dynamic> byKind =>
        (next.vowel == null ? byKind['None'] : null) ?? byKind['DEFAULT'],
      _ => entry,
    };
    if (sound is String) return _stressed(sound, stress);
    return _spelledOut(key);
  }

  String? _spelledOut(String word) {
    final letters = StringBuffer();
    for (final letter in word.toUpperCase().split('')) {
      final sound = dictionary.gold(letter);
      if (sound is! String) return null;
      letters.write(sound);
    }
    final sounds = _stressed(letters.toString(), 0);
    final last = sounds.lastIndexOf(_secondary);
    return last < 0 ? sounds : sounds.replaceRange(last, last + 1, _primary);
  }

  /// Words the dictionary only has without their -s, -ed or -ing.
  String? _inflected(String word, double? stress, _Next next) =>
      _withS(word, stress, next) ??
      _withEd(word, stress, next) ??
      _withIng(word, stress ?? 0.5, next);

  String? _withS(String word, double? stress, _Next next) {
    if (word.length < 3 || !word.endsWith('s')) return null;
    String cut(int letters) => word.substring(0, word.length - letters);
    final String stem;
    if (!word.endsWith('ss') && _isKnown(cut(1))) {
      stem = cut(1);
    } else if ((word.endsWith("'s") ||
            (word.length > 4 &&
                word.endsWith('es') &&
                !word.endsWith('ies'))) &&
        _isKnown(cut(2))) {
      stem = cut(2);
    } else if (word.length > 4 &&
        word.endsWith('ies') &&
        _isKnown('${cut(3)}y')) {
      stem = '${cut(3)}y';
    } else {
      return null;
    }
    final sound = _lookup(stem, stress, next);
    if (sound == null || sound.isEmpty) return null;
    return _plural(sound);
  }

  String? _withEd(String word, double? stress, _Next next) {
    if (word.length < 4 || !word.endsWith('d')) return null;
    final String stem;
    if (!word.endsWith('dd') && _isKnown(word.substring(0, word.length - 1))) {
      stem = word.substring(0, word.length - 1);
    } else if (word.length > 4 &&
        word.endsWith('ed') &&
        !word.endsWith('eed') &&
        _isKnown(word.substring(0, word.length - 2))) {
      stem = word.substring(0, word.length - 2);
    } else {
      return null;
    }
    final sound = _lookup(stem, stress, next);
    if (sound == null || sound.isEmpty) return null;
    final last = sound[sound.length - 1];
    if ('pkfθʃsʧ'.contains(last)) return '${sound}t';
    if (last == 'd') return '$sound${_weak}d';
    if (last != 't') return '${sound}d';
    return _flaps(sound)
        ? '${sound.substring(0, sound.length - 1)}ɾᵻd'
        : '$sound${_weak}d';
  }

  String? _withIng(String word, double? stress, _Next next) {
    if (word.length < 5 || !word.endsWith('ing')) return null;
    final base = word.substring(0, word.length - 3);
    final String stem;
    if (word.length > 5 && _isKnown(base)) {
      stem = base;
    } else if (_isKnown('${base}e')) {
      stem = '${base}e';
    } else if (word.length > 5 &&
        _doubled.hasMatch(word) &&
        _isKnown(base.substring(0, base.length - 1))) {
      stem = base.substring(0, base.length - 1);
    } else {
      return null;
    }
    final sound = _lookup(stem, stress, next);
    if (sound == null || sound.isEmpty) return null;
    // The r that "wander" ends in is heard only in "wandering".
    if (_british &&
        word.endsWith('ring') &&
        'əː'.contains(sound[sound.length - 1])) {
      return '$soundɹɪŋ';
    }
    return _flaps(sound)
        ? '${sound.substring(0, sound.length - 1)}ɾɪŋ'
        : '$soundɪŋ';
  }

  /// Whether the t it ends in turns soft before a vowel, as in an American
  /// "waiting".
  bool _flaps(String sound) =>
      !_british &&
      sound.length > 1 &&
      sound.endsWith('t') &&
      _flapsAfter.contains(sound[sound.length - 2]);

  /// Puts the parts of a hyphenated word together, with the stress on some
  /// of them eased, so it sounds like one word.
  static String _join(List<String> words, List<String?> sounds) {
    final parts = [
      for (final sound in sounds)
        if (sound != null && sound.isNotEmpty) sound,
    ];
    if (parts.length < 2) return parts.join();
    if (parts.length == 2 && words.length == 2 && words.first.length == 1) {
      return parts[0] + _stressed(parts[1], -0.5);
    }
    final strong = parts.where((part) => part.contains(_primary)).length;
    if (strong <= (parts.length + 1) ~/ 2) return parts.join();
    int weight(String sound) => sound
        .split('')
        .fold(0, (w, c) => w + (_diphthongs.contains(c) ? 2 : 1));
    final order = List.generate(parts.length, (i) => i)
      ..sort((a, b) {
        final byStress =
            (parts[a].contains(_primary) ? 1 : 0) -
            (parts[b].contains(_primary) ? 1 : 0);
        if (byStress != 0) return byStress;
        final byWeight = weight(parts[a]) - weight(parts[b]);
        return byWeight != 0 ? byWeight : a - b;
      });
    for (final i in order.take(parts.length ~/ 2)) {
      parts[i] = _stressed(parts[i], -0.5);
    }
    return parts.join();
  }

  /// Raises or lowers the stress of a word: capitals get more of it, the
  /// weaker part of a compound less.
  static String _stressed(String sound, double? stress) {
    if (stress == null) return sound;
    final hasPrimary = sound.contains(_primary);
    final hasSecondary = sound.contains(_secondary);
    if ((stress == 0 || stress == -0.5) && hasPrimary) {
      return sound.replaceAll(_secondary, '').replaceAll(_primary, _secondary);
    }
    if (!hasPrimary && !hasSecondary) {
      final vowel = sound.split('').indexWhere(_vowels.contains);
      if (stress < 0 || vowel < 0) return sound;
      return sound.substring(0, vowel) +
          (stress > 1 ? _primary : _secondary) +
          sound.substring(vowel);
    }
    if (stress >= 1 && !hasPrimary) {
      return sound.replaceAll(_secondary, _primary);
    }
    return sound;
  }
}

class _Piece {
  _Piece.word(String word, this.start) : words = [word];
  _Piece.symbols(this.symbols) : words = const [], start = -1;

  final List<String> words;
  final int start;
  String? symbols;
}

/// What comes after a word: a vowel, a consonant, or null for a pause or the
/// end.
class _Next {
  const _Next({this.vowel, this.isTo = false});

  final bool? vowel;
  final bool isTo;

  _Next before(String symbols, String word) {
    for (final symbol in symbols.split('')) {
      final isTo = word == 'to' || word == 'To';
      if (_pauses.contains(symbol)) return _Next(isTo: isTo);
      if (_vowels.contains(symbol)) return _Next(vowel: true, isTo: isTo);
      if (_consonants.contains(symbol)) return _Next(vowel: false, isTo: isTo);
    }
    return this;
  }
}
