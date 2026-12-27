import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_speech/local_speech.dart';

void main() {
  late EnglishPronouncer pronouncer;
  setUpAll(() {
    pronouncer = EnglishPronouncer(
      EnglishDictionary.decode(
        File('assets/english/us_gold.json.gz').readAsBytesSync(),
        File('assets/english/us_silver.json.gz').readAsBytesSync(),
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

  test('numbers are reported apart from words', () {
    final result = pronouncer.pronounce('In 1890 she had 30,000 men.');
    expect(result.unread.map((word) => (word.text, word.reason)), [
      ('1890', UnreadReason.number),
      ('30,000', UnreadReason.number),
    ]);
    expect(result.wordCount, 6);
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
}
