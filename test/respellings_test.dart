import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';

class _Maker implements SpeechMaker {
  final spoken = <String>[];

  @override
  bool get hasSpeed => false;
  @override
  bool get readsApart => false;

  @override
  bool get readsPassages => false;

  @override
  bool get stopsAtEllipsis => true;
  @override
  bool get variesByTake => false;
  @override
  bool fits(String text, {required String voice}) => text.length < 60;
  @override
  String soundOf(String text, {required String voice}) => text;

  @override
  bool remembers(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) => false;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) async {
    spoken.add(text);
    return SpeechAudio(Float32List(2400)..fillRange(0, 2400, 0.5), 24000);
  }
}

void main() {
  test('syllables are joined, spelled out letters are not', () {
    expect(Respellings.spoken('oh-moo-ee'), 'ohmooee');
    expect(Respellings.spoken(' shee-roh-GAH-nay '), 'sheerohgahnay');
    expect(Respellings.spoken('a-KEE-ra'), 'akeera');
    expect(Respellings.spoken('lahn  jahn'), 'lahn jahn');
    expect(Respellings.spoken('N P C'), 'N P C');
    expect(Respellings.spoken('NPC'), 'NPC');
    expect(Respellings.spoken('-'), '');
  });

  test('a voice can be given the syllables apart', () {
    String apart(String written) => Respellings.spoken(written, joined: false);
    expect(apart(' shee-roh-GAH‑nay '), 'shee-roh-gah-nay');
    expect(apart('-lahn  jahn'), 'lahn jahn');
    expect(apart('N-P-C'), 'NPC');
    final words = Respellings({'Omui': 'oh-moo-ee'}, joined: false);
    expect(words.apply('Omui’s Omui-sama'), 'oh-moo-ee’s oh-moo-ee-sama');
  });

  test('a word is found with what hangs on it, but not in another', () {
    final words = Respellings({'Omui': 'oh-moo-ee', 'onee': 'oh-neh'});
    expect(
      words.apply('“Omui-sama!” Omui’s Onee-san, OMUI. Omuiko, komui.'),
      '“ohmooee-sama!” ohmooee’s ohneh-san, ohmooee. Omuiko, komui.',
    );
  });

  test('accents make no difference, and the letters after them stay', () {
    final words = Respellings({'Ryuu': 'ryoo', 'Shō': 'show'});
    expect(
      words.apply('Sho, Sho\u0304 and Shō’s ﬁnal ō'),
      'show, show and show’s ﬁnal ō',
    );
    expect(words.apply('Ryūu'), 'ryoo');
  });

  test('the longer of two that start alike is meant', () {
    final words = Respellings({'Lan': 'lahn', 'Lan Zhan': 'lahn jahn'});
    expect(words.apply('Lan Zhan and Lan.'), 'lahn jahn and lahn.');
  });

  test('signs in a word are only signs', () {
    final words = Respellings({'S.O.S': 'help', "T'Pol": 'tuh-poll', ' ': 'x'});
    expect(words.apply('SxOxS S.O.S T’Pol'), 'SxOxS help tuhpoll');
    expect(Respellings({'': 'x', 'Kael': ' '}).isEmpty, isTrue);
  });

  test(
    'the sentences keep their places, and a new spelling is new audio',
    () async {
      const text =
          'Then Omui-sama came all the way home. '
          'Everyone was glad to see her there again.';
      final maker = _Maker();
      final memory = SpeechMemory().over(maker, name: 'fake');
      Future<List<String>> read(Map<String, String> words) =>
          SpeechReader(RespellingMaker(memory, Respellings(words)))
              .read(text, voice: 'a')
              .map((s) => text.substring(s.start, s.end))
              .toList();

      final plain = await read({});
      expect(await read({'omui': 'oh-moo-ee'}), plain);
      expect(plain.first, startsWith('Then Omui-sama'));
      expect(maker.spoken, hasLength(plain.length + 1));
      expect(maker.spoken.last, 'Then ohmooee-sama came all the way home.');
    },
  );
}
