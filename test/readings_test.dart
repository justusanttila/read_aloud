import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';

void main() {
  late WordReadings readings;
  late EnglishPronouncer pronouncer;

  EnglishPronouncer load(EnglishAccent accent) => EnglishPronouncer(
    EnglishDictionary.decode(
      File(
        'example/assets/english/${accent.asset}_gold.json.gz',
      ).readAsBytesSync(),
      File(
        'example/assets/english/${accent.asset}_silver.json.gz',
      ).readAsBytesSync(),
    ),
    guesser: WordGuesser.decode(
      File(
        'example/assets/english/${accent.asset}_guesser.bin.gz',
      ).readAsBytesSync(),
      accent: accent,
    ),
    readings: readings,
    accent: accent,
  );

  setUp(() {
    readings = WordReadings();
    pronouncer = load(EnglishAccent.american);
  });
  String say(String text) => pronouncer.pronounce(text).symbols;

  test('a learned word is said so everywhere, before the dictionary', () {
    readings.addAll({'Ysolde': 'ɪzˈOldə', 'Rōse': 'ɹOzˈA'});
    expect(say('Ysolde.'), 'ɪzˈOldə.');
    expect(say('YSOLDE!'), 'ɪzˈOldə!');
    expect(say("Ysolde's"), 'ɪzˈOldəz');
    expect(say('rose'), 'ɹOzˈA');
    expect(pronouncer.pronounce('Ysolde').guessed, isEmpty);
    readings.replaceAll({});
    expect(say('Ysolde.'), isNot('ɪzˈOldə.'));
  });

  test('a British voice says it its own way', () {
    readings.addAll({'Vorngard': 'vˈɔɹnɡˌɑɹd', 'Kazuo': 'kˈɑzuO'});
    final british = load(EnglishAccent.british);
    expect(british.pronounce('Vorngard').symbols, 'vˈɔːnɡˌɑːd');
    expect(british.pronounce('Kazuo').symbols, 'kˈɑːzuːQ');
  });

  test('finds the words nothing is known of, once each', () async {
    readings.addAll({'Aldric': 'ˈɔldɹɪk'});
    const text =
        "Aldric met Ysolde. Ysolde's guildmaster sighed. "
        '"Gwaaaaah!" said Tamriel in the hall.';
    final words = await unknownWordsIn(text, pronouncer);
    expect([for (final word in words) word.text], ['Ysolde', 'Tamriel']);
    expect(words.first.sentence, 'Aldric met Ysolde.');
    expect(words.first.guess, isNotNull);
  });

  group('the answer of a model', () {
    const words = [
      UnknownWord('Ysolde', 'Aldric met Ysolde.'),
      UnknownWord('Shirogane', 'Shirogane bowed.'),
    ];

    test('is asked for with what is known', () {
      expect(
        askForReadings(words, hints: {'shirogane': 'original: しろがね'}),
        '1 | Ysolde | Aldric met Ysolde.\n'
        '2 | Shirogane | Shirogane bowed. | original: しろがね',
      );
    });

    test('is taken line by line, without what cannot be said', () {
      expect(
        readingsFrom(
          'Here:\n1 | Ysolde | ɪzˈOldə\n2. | **Shirogane** | /ˌʃiroʊˈɡɑːneɪ/',
          words,
        ),
        {'Ysolde': 'ɪzˈOldə', 'Shirogane': 'ʃˌiɹOɡˈɑnA'},
      );
      expect(readingsFrom('1 | Ysolde | ɪzˈøldə', words), isEmpty);
      expect(readingsFrom('1 | Shirogane | ʃˌiɹOɡˈɑnA', words), isEmpty);
      expect(readingsFrom('nothing', words), isEmpty);
    });
  });

  test('a reading has one strong vowel and only known symbols', () {
    expect(checkedReading('kɑzujə'), 'kˈɑzujə');
    expect(checkedReading('kˈɑzˈujə'), 'kˈɑzˌujə');
    expect(checkedReading('dʒɔɪ'), 'ʤˈY');
    expect(checkedReading('ks'), isNull);
    expect(checkedReading('カズヤ'), isNull);
  });

  test('a word can be written as it sounds', () {
    expect(readingOfRespelling('shee-roh-GAH-nay', pronouncer), 'ʃiɹOɡˈɑnA');
    expect(readingOfRespelling('tor ya', pronouncer), startsWith('tˈɔɹ'));
    expect(readingOfRespelling('kale', pronouncer), 'kˈAl');
    expect(readingOfRespelling(' - ', pronouncer), isNull);
  });
}
