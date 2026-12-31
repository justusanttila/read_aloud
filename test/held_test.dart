import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/src/held.dart';
import 'package:read_aloud/src/speech_engine.dart';

const _rate = 24000;

/// A voice that swells once for each of [vowels], with a hiss at the end.
SpeechAudio _voice(List<int> vowels, {bool hisses = false}) {
  final chance = Random(1);
  final samples = <double>[...List.filled(_rate ~/ 10, 0)];
  for (final milliseconds in vowels) {
    final length = milliseconds * _rate ~/ 1000;
    for (var i = 0; i < length; i++) {
      samples.add(0.4 * sin(pi * i / length) * sin(2 * pi * 200 * i / _rate));
    }
  }
  if (hisses) {
    for (var i = 0; i < _rate ~/ 5; i++) {
      samples.add(0.3 * (chance.nextDouble() * 2 - 1));
    }
  }
  samples.addAll(List.filled(_rate ~/ 10, 0));
  return SpeechAudio(Float32List.fromList(samples), _rate);
}

/// How long each swell of [audio] is louder than a quarter, in milliseconds.
List<int> _swells(SpeechAudio audio) {
  final swells = <int>[];
  var length = 0;
  for (var at = 0; at + 240 <= audio.samples.length; at += 240) {
    final loudest = audio.samples.sublist(at, at + 240).reduce(max);
    if (loudest > 0.2) {
      length += 10;
    } else if (length > 0) {
      swells.add(length);
      length = 0;
    }
  }
  return [...swells, if (length > 0) length];
}

void main() {
  List<(String, int, int)> parts(String text) => [
    for (final part in heldParts(text)) (part.text, part.letters, part.after),
  ];

  test('a voice that reads hums and cries holds them by itself', () {
    List<(String, int)> parts(String text) => [
      for (final part in heldParts(text, readsSounds: true))
        (part.text, part.letters),
    ];
    expect(parts('Mmmm. Kyaaaa!'), [('Mmmm. Kyaaaa!', 0)]);
    expect(parts('Nooooo!'), [('Nooooo!', 5)]);
  });

  test('a long hum is held, a short one is not', () {
    expect(parts('She sighed. “Mmmmm...” Hmm, nice.'), [
      ('She sighed. ', 0, 0),
      ('“Hm...”', 5, 0),
      (' Hmm, nice.', 0, 0),
    ]);
    expect(parts('Nooo! Hmmm.'), [('Nooo! ', 3, 0), ('Hm.', 3, 0)]);
  });

  test('a word that ends what is said is cut out and written short', () {
    expect(parts('He ran. "Oh, Kyaaaa!" she screamed.'), [
      ('He ran. "Oh, ', 0, 0),
      ('Kya!"', 4, 0),
      (' she screamed.', 0, 0),
    ]);
    expect(parts('Gwaaaah... Dogaaan!'), [
      ('Gwah... ', 4, 0),
      ('Dogan!', 3, 0),
    ]);
    expect(parts('Pleeease!').single.$3, 0);
    expect(parts('Sooorry!').single.$3, 1);
  });

  test('other words are left alone', () {
    for (final text in ['It was soooo good.', 'Hmm. The zoo, at 1000!']) {
      expect(parts(text), [(text, 0, 0)]);
    }
  });

  test('the vowel is held, and longer with more letters', () {
    final voice = _voice([200]);
    final [usual] = _swells(voice);
    final [short] = _swells(hold(voice, letters: 3));
    final [long] = _swells(hold(voice, letters: 6));
    expect(short, greaterThan(usual + 200));
    expect(long, greaterThan(short + 200));
    // However long it is written.
    expect(
      hold(voice, letters: 80).samples.length,
      lessThan(voice.samples.length + _rate),
    );
  });

  test('the voice keeps its pitch all through, without a jump', () {
    final held = hold(_voice([200]), letters: 6).samples;
    int? last;
    var waves = 0;
    for (var i = 1; i < held.length; i++) {
      if (held[i - 1] >= 0 || held[i] < 0) continue;
      final loudest = held.sublist(i, min(i + 60, held.length)).reduce(max);
      if (loudest > 0.05 && last != null) {
        expect(i - last, closeTo(_rate / 200, 6), reason: 'at $i');
        waves++;
      }
      last = i;
    }
    expect(waves, greaterThan(100));
  });

  test('only the right vowel is held, and never a hiss', () {
    final voice = _voice([200, 200], hisses: true);
    final usual = _swells(voice);
    final last = _swells(hold(voice, letters: 5));
    expect(last[0], closeTo(usual[0], 20));
    expect(last[1], greaterThan(usual[1] + 250));
    final first = _swells(hold(voice, letters: 5, after: 1));
    expect(first[0], greaterThan(usual[0] + 250));
    expect(first[1], closeTo(usual[1], 20));
  });

  test('text without long vowels is read in one go', () async {
    final asked = <String>[];
    Future<SpeechAudio?> speak(String part) async {
      asked.add(part);
      return _voice([200]);
    }

    await speakHeld('No! Come back.', speak);
    expect(asked, ['No! Come back.']);
    asked.clear();
    final audio = await speakHeld('Nooooo! Come back.', speak);
    expect(asked, ['Nooooo! ', 'Come back.']);
    expect(_swells(audio!), hasLength(2));
    expect(await speakHeld('Nooooo!', (_) async => null), isNull);
  });
}
