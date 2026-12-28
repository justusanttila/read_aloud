import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';
import 'package:read_aloud/src/english/romaji.dart';

void main() {
  late EnglishPronouncer pronouncer;
  setUpAll(() {
    pronouncer = EnglishPronouncer(
      EnglishDictionary.decode(
        File('example/assets/english/us_gold.json.gz').readAsBytesSync(),
        File('example/assets/english/us_silver.json.gz').readAsBytesSync(),
      ),
    );
  });

  String say(String text) => pronouncer.pronounce(text).symbols;

  // What Misaki itself gives for these sentences.
  const fromMisaki = {
    'The rain had stopped, and the guards were already lowering the chains.':
        'ðə ɹˈAn hæd stˈɑpt, ænd ðə ɡˈɑɹdz wɜɹ ˌɔlɹˈɛdi lˈOəɹɪŋ ðə ʧˈAnz.',
    '"He used to tell me everything.': '“hˌi jˈust tə tˈɛl mˌi ˈɛvəɹiθˌɪŋ.',
    'He sat beneath the well-worn floorboards.':
        'hˌi sˈæt bənˈiθ ðə wˌɛlwˈɔɹn flˈɔɹbˌɔɹdz.',
    'The boxes glided across the wet floor into an open room.':
        'ðə bˈɑksᵻz ɡlˈIdᵻd əkɹˈɔs ðə wˈɛt flˈɔɹ ˈɪntu ɐn ˈOpᵊn ɹˈum.',
  };
  for (final MapEntry(key: text, value: symbols) in fromMisaki.entries) {
    test('sounds as Misaki has it: $text', () => expect(say(text), symbols));
  }

  test('"the" and "to" follow the sound after them', () {
    expect(say('the end, the start'), 'ði ˈɛnd, ðə stˈɑɹt');
    expect(say('to eat, to go'), startsWith('tʊ ˈit, tə ɡ'));
  });

  test('a word it lacks is skipped and reported where it stands', () {
    const text =
        'Then Aldric’s half-Vorngard blade met Rin'
        '’ll.';
    final result = pronouncer.pronounce(text);
    expect(result.unread.map((word) => word.text), [
      'Aldric',
      'Vorngard',
      'Rin',
    ]);
    for (final word in result.unread) {
      expect(text.substring(word.start, word.end), word.text);
    }
    expect(say('Oh, Aldric, wait.'), 'ˈO,, wˈAt.');
  });

  test('numbers are read as words', () {
    for (final (written, read) in [
      (
        'In 1984 she had 30,000 men.',
        'In nineteen eighty-four she had thirty thousand men.',
      ),
      ('a 10-year-old', 'a ten year-old'),
      (
        'It cost \$5 million, not \$1.',
        'It cost five million dollars, not one dollar.',
      ),
      (
        'at 7:05, 50% or 3-4',
        'at seven oh five, fifty percent or three to four',
      ),
      ('-5', 'minus five'),
      ('"3"', '"three"'),
      ('1,2,3', 'one, two, three'),
    ]) {
      final result = pronouncer.pronounce(written);
      expect(result.symbols, say(read), reason: written);
      expect(result.unread, isEmpty, reason: written);
    }
  });

  test('accents, dropped letters and titles are understood', () {
    expect(say('Tōkyō'), say('Tokyo'));
    expect(say("runnin' home"), startsWith('ɹˈʌnɪn '));
    expect(say('Mr. Brown'), startsWith('mˈɪstəɹ b'));
    expect(pronouncer.pronounce("Give 'em hell").unread, isEmpty);
  });

  test('short capitals are spelled out, shouted names are not', () {
    expect(say('FBI'), 'ˌɛfbˌiˈI');
    expect(pronouncer.pronounce('KAZUYA!').unread.single.text, 'KAZUYA');
    expect(say('STOP'), 'stˈɑp');
  });

  test('quotes and dashes become the ones Kokoro knows', () {
    expect(say('"Well" - he said--"no..."'), matches('^“.*” — .*—“.*…”\$'));
  });

  test('a quote after a dash closes the one that is open', () {
    expect(say('"To—" ah, "no"'), matches('^“.*—” .*, “.*”\$'));
  });

  test('a word drawn out sounds like the word', () {
    expect(say('Nooooo!'), say('No!'));
    expect(say('AAAAAH!'), say('Ah!'));
    expect(say('Goooood, freeee.'), say('Good, free.'));
  });

  group('with the guesser', () {
    late EnglishPronouncer guessing;
    setUpAll(() {
      guessing = EnglishPronouncer(
        pronouncer.dictionary,
        guesser: WordGuesser.decode(
          File('example/assets/english/us_guesser.bin.gz').readAsBytesSync(),
        ),
      );
    });

    test('the network answers as the original does', () {
      final guesser = guessing.guesser!;
      expect(guesser.guess('Tamriel'), 'tˈæmɹiəl');
      expect(guesser.guess('Vorngard'), 'vˈɔɹŋɡəɹd');
      expect(guesser.guess("Kael'thir"), 'kˈiləθˌɪɹ');
      expect(guesser.guess('Merryweather'), 'mˌɛɹiwˈɛðəɹ');
    });

    test('screams and cries are not spelled out', () {
      String say(String text) => guessing.pronounce(text).symbols;
      expect(say('Gyaaaaaah!'), 'ɡjˈɑ!');
      expect(say('giguuguggugiiii'), 'ɡˌiɡuɡuɡˈuɡi');
      expect(say('Ei!'), 'ˈA!');
      expect(say('Gwaaaaaaaah!'), 'ɡwˈɑ!');
    });

    test('unknown words are read, and reported as guesses', () {
      const text = 'Then Aldric’s half-Vorngard blade met Rin’ll.';
      final result = guessing.pronounce(text);
      expect(result.unread, isEmpty);
      expect(result.guessed.map((word) => word.text), [
        'Aldric',
        'Vorngard',
        'Rin',
      ]);
      for (final word in result.guessed) {
        expect(text.substring(word.start, word.end), word.text);
      }
      expect(result.symbols, contains('ˈɔldɹɪks '));
      expect(result.symbols, endsWith('ɹˈɪnəl.'));
    });

    String guess(String word) =>
        guessing.pronounce(word).guessed.single.symbols;

    test('Japanese names follow Japanese spelling', () {
      expect(guess('Shirogane'), 'ʃˌiɹOɡˈɑnA');
      expect(guess('Kyouko'), 'kjˈOkO');
      expect(guess('Hyakkimaru'), 'hjˌɑkimˈɑɹu');
      expect(guess('Tōkarin'), guess('Tokarin'));
      expect(guess('KAZUYA'), guess('Kazuya'));
      // Not Japanese, though made of similar syllables.
      expect(pronounceRomaji('Demihuman'), isNull);
      expect(pronounceRomaji('Haeun'), isNull);
      expect(pronounceRomaji('Rin'), isNull);
    });

    test('a name made of two known words sounds like them', () {
      expect(guess('Guildmaster'), 'ɡˈɪldmˌæstəɹ');
      expect(guess('manastone'), 'mˈɑnəstˌOn');
    });

    test('St. is read as saint, not guessed', () {
      final result = guessing.pronounce('St. Mary');
      expect(result.guessed, isEmpty);
      expect(result.symbols, startsWith('sˈAnt'));
    });

    test('other scripts are still skipped', () {
      expect(guessing.pronounce('Ask 田中.').unread.single.text, '田中');
    });
  });

  group('for a British voice', () {
    late EnglishPronouncer british;
    setUpAll(() {
      List<int> read(String name) =>
          File('example/assets/english/gb_$name.gz').readAsBytesSync();
      british = EnglishPronouncer(
        EnglishDictionary.decode(read('gold.json'), read('silver.json')),
        guesser: WordGuesser.decode(
          read('guesser.bin'),
          accent: EnglishAccent.british,
        ),
        accent: EnglishAccent.british,
      );
    });
    String say(String text) => british.pronounce(text).symbols;

    test('words sound as Misaki has them', () {
      expect(say('hot bath'), 'hˈɒt bˈɑːθ');
      expect(say('He used to go'), 'hˌiː jˈuːst tə ɡˌQ');
    });

    test('endings are British: no soft t, and an r only before a vowel', () {
      expect(say('waited boxes'), 'wˈAtɪd bˈɒksɪz');
      expect(say('waiting'), 'wˈAtɪŋ');
      expect(say('wander'), 'wˈɒndə');
      expect(say('wandering'), 'wˈɒndəɹɪŋ');
    });

    test('unknown names are guessed in the same accent', () {
      expect(say('Vorngard'), 'vˈɔːnɡɑːd');
      expect(say('Shirogane'), 'ʃˌiɹQɡˈɑːnA');
      expect(say('Guildmaster'), 'ɡˈɪldmˌɑːstə');
    });
  });
}
