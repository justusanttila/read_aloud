import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';

/// Each voice hums at a pitch of its own, some for longer than others.
class _Choir implements SpeechMaker {
  final said = <String>[];
  var _busy = 0;
  var mostAtOnce = 0;

  @override
  bool get hasSpeed => true;

  @override
  bool get stopsAtEllipsis => true;

  @override
  bool fits(String text, {required String voice}) => text.length < 300;

  @override
  String soundOf(String text, {required String voice}) => text;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) async {
    mostAtOnce = max(mostAtOnce, ++_busy);
    await Future<void>.delayed(Duration.zero);
    _busy--;
    said.add('$voice: $text');
    return hum(200 + 100 * voice.length, 1 + voice.length / 10);
  }
}

SpeechAudio hum(int pitch, double seconds) => SpeechAudio(
  Float32List.fromList([
    for (var i = 0; i < seconds * 24000; i++)
      0.5 * sin(2 * pi * pitch * i / 24000),
  ]),
  24000,
);

/// How strongly [pitch] is heard in [audio].
double strength(SpeechAudio audio, int pitch) {
  var a = 0.0;
  var b = 0.0;
  for (final (i, sample) in audio.samples.indexed) {
    a += sample * cos(2 * pi * pitch * i / audio.sampleRate);
    b += sample * sin(2 * pi * pitch * i / audio.sampleRate);
  }
  return 2 * sqrt(a * a + b * b) / audio.samples.length;
}

void main() {
  List<String> lines(String text) => [
    for (final line in crowdLinesIn(text))
      '${line.voices} ${text.substring(line.start, line.end)}',
  ];

  test('stacked quotes are around what several people say', () {
    expect(lines('He sat. """Yes, sir!""" they said.'), ['3 """Yes, sir!"""']);
    expect(lines('““Yes!”” “No!”'), ['2 ““Yes!””']);
    expect(lines('"Who?" ""We!"" "Oh."'), ['2 ""We!""']);
    expect(lines('"" "Ready!" ""'), ['3 "" "Ready!" ""']);
    expect(lines('""""Go!""""'), ['3 """"Go!""""']);
    expect(lines('""Go! Now!""\n""Yes!""'), ['2 ""Go! Now!""', '2 ""Yes!""']);
  });

  test('a number of speakers beside a line makes it a crowd', () {
    expect(lines('"Yes!" (4 people) "No!"'), ['3 "Yes!"']);
    expect(lines('“Yes!”(x2)'), ['2 “Yes!”']);
    expect(lines('He rose. "Go!" (Five voices in unison)'), ['3 "Go!"']);
    expect(lines('(Two people) "Go!" he heard.'), ['2 "Go!"']);
    expect(lines('"Who?" "Us! (×4)"'), ['3 "Us! (×4)"']);
    expect(lines('""We!"" (both speaking at once) “Oh.”'), isNotEmpty);
    expect(lines('"Yes!" (4)\n"No!"'), ['3 "Yes!"']);
    expect(lines('"A!" (3 people) "B!" (2 people)'), ['3 "A!"', '2 "B!"']);
  });

  test('other words in brackets are a part of the story', () {
    for (final other in [
      'four days later',
      '1 person',
      '1999',
      'two men ran',
    ]) {
      expect(lines('"Yes!" ($other)'), isEmpty, reason: other);
    }
    expect(lines('He counted (4 people) and left.'), isEmpty);
  });

  test('the number of speakers is not read out', () async {
    Future<(List<String>, List<SpokenSentence>)> read(String text) async {
      final choir = _Choir();
      final read = await SpeechReader(
        choir,
      ).read(text, voice: 'n', crowd: ['aa', 'bbb']).toList();
      return (choir.said, read);
    }

    final (after, spoken) = await read('"Yes!" (4 people)\nHe sat.');
    expect(after, ['aa: "Yes!"', 'bbb: "Yes!"', 'n: He sat.']);
    expect(spoken[0].pauseAfter, spoken[1].pauseAfter, reason: 'paragraph');
    final (told, _) = await read('"Yes!" (4 people) they said. He sat.');
    expect(told, ['aa: "Yes!"', 'bbb: "Yes!"', 'n: they said. He sat.']);
    final (before, _) = await read('(4 people) "Yes!"');
    expect(before, ['aa: "Yes!"', 'bbb: "Yes!"']);
    final (inside, _) = await read('"Yes! (x4)"');
    expect(inside, ['aa: "Yes!', 'bbb: "Yes!']);
  });

  test('one speaker, two in turn or a slip is no crowd', () {
    expect(lines('"Yes!" "No!" “Oh?” “Well.”'), isEmpty);
    expect(lines('""Yes!" he said.'), isEmpty);
    expect(lines('""Yes!\nNo!""'), isEmpty);
    expect(lines('He said "" and left.'), isEmpty);
  });

  test('a crowd is read by its voices, and the rest by the narrator', () async {
    const text =
        'The men rose. They cried, """Yes! We go!""" and so it was. Done.';
    final choir = _Choir();
    final read = await SpeechReader(
      choir,
    ).read(text, voice: 'n', crowd: ['aa', 'bbb', 'cccc', 'd']).toList();
    expect(choir.said, [
      'n: The men rose. They cried,',
      'aa: "Yes!',
      'bbb: "Yes!',
      'cccc: "Yes!',
      'aa: We go!"',
      'bbb: We go!"',
      'cccc: We go!"',
      'n: and so it was. Done.',
    ]);
    expect(choir.mostAtOnce, 1, reason: 'a model takes one after another');
    expect(
      [for (final s in read) text.substring(s.start, s.end)],
      [
        'The men rose. They cried,',
        '"""Yes!',
        'We go!"""',
        'and so it was. Done.',
      ],
    );
    // Told on in the same sentence, there is no full stop's rest.
    expect(read[2].pauseAfter, lessThan(read[1].pauseAfter));

    choir.said.clear();
    await SpeechReader(choir).read(text, voice: 'n').drain<void>();
    expect(choir.said.any((said) => !said.startsWith('n:')), isFalse);
  });

  test('started inside what a crowd says, it is still a crowd', () async {
    const text = 'They cried. ""Yes! We go!""';
    final choir = _Choir();
    final read = await SpeechReader(choir, atOnce: 3)
        .read(
          text,
          voice: 'n',
          crowd: ['aa', 'bbb'],
          from: text.indexOf('We go'),
        )
        .toList();
    expect(choir.said, ['aa: We go!"', 'bbb: We go!"']);
    expect(choir.mostAtOnce, 2, reason: 'a service makes them together');
    expect(read.single.start, text.indexOf('We go'));
  });

  test('all voices are heard to the end, no louder than one', () {
    final mixed = together([hum(300, 1), hum(400, 1.2), hum(500, 1.1)]);
    expect(mixed.duration.inMilliseconds, closeTo(1145, 5));
    final end = SpeechAudio(
      Float32List.sublistView(mixed.samples, 21600, 26000),
      24000,
    );
    for (final pitch in [300, 400, 500]) {
      expect(strength(mixed, pitch), greaterThan(0.2), reason: '$pitch');
      expect(strength(end, pitch), greaterThan(0.15), reason: '$pitch');
    }
    expect(mixed.samples.reduce(max), lessThanOrEqualTo(0.951));
  });

  test('the crowd leaves the narrator out and differs in sound', () {
    final kokoro = SpeechModel.kokoro.voices;
    expect(crowdFor(kokoro, 'af_heart'), [
      'am_michael',
      'af_bella',
      'am_fenrir',
    ]);
    expect(crowdFor(kokoro, 'am_michael'), [
      'af_bella',
      'am_fenrir',
      'af_sarah',
    ]);
    expect(crowdFor(kokoro, 'bf_emma').first, 'bm_george');
    final phonon = SpeechModel.phononCompressed.voices;
    expect(crowdFor(phonon, 'freya'), ['hugh', 'pippa', 'alfie']);
    expect(crowdFor(phonon, 'harper'), ['trevor', 'easton', 'zoey']);
    final others = [
      for (final id in ['f1', 'f2', 'f3', 'm1', 'm2']) SpeechVoice(id, id),
    ];
    expect(crowdFor(others, 'f1'), ['f2', 'f3', 'm2']);
    expect(crowdFor(others.take(2).toList(), 'f1'), isEmpty);
  });
}
