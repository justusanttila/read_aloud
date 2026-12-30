import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';

/// Makes a second of sound with half a second of silence on both sides.
class _Engine extends SpeechEngine {
  final read = <String>[];

  @override
  SpeechModel get model => SpeechModel.kokoro;

  @override
  bool stopsAtEllipsis = false;

  @override
  bool readsApart = false;

  @override
  bool get variesByTake => true;

  @override
  bool fits(String text, {required String voice}) => text.length <= 20;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) async {
    if (text == '***') return null;
    read.add(text);
    return SpeechAudio(Float32List(2000)..fillRange(500, 1500, 0.5), 1000);
  }

  @override
  Future<void> close() async {}
}

/// Rests for a moment soon after it begins.
class _Halting extends _Engine {
  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) async => SpeechAudio(
    Float32List(2000)
      ..fillRange(100, 300, 0.5)
      ..fillRange(450, 1900, 0.5),
    1000,
  );
}

void main() {
  test(
    'reads a text sentence by sentence, knowing where each one is',
    () async {
      const text = 'One two. Three four five, six seven.\n***\nEight.';
      final engine = _Engine();
      final sentences = await SpeechReader(
        engine,
      ).read(text, voice: 'v').toList();

      expect(engine.read, [
        'One two.',
        'Three four five,',
        'six seven.',
        'Eight.',
      ]);
      expect([
        for (final sentence in sentences)
          text.substring(sentence.start, sentence.end),
      ], engine.read);
      final pauses = [for (final s in sentences) s.pauseAfter];
      expect(pauses[1], lessThan(pauses[0]), reason: 'mid-sentence');
      expect(pauses[2], greaterThan(pauses[0]), reason: 'end of a paragraph');
    },
  );

  test(
    'a dash is stopped at, and the voice stays up for what follows',
    () async {
      const text = 'The sword—his father’s – was gone. “I—” A well-known one—';
      final engine = _Engine();
      final sentences = await SpeechReader(
        engine,
      ).read(text, voice: 'v').toList();
      expect(engine.read.take(3), ['The sword,', 'his father’s,', 'was gone.']);
      expect(engine.read.last, endsWith('A well-known one—'));
      expect(
        text.substring(sentences[0].start, sentences[0].end),
        'The sword—',
      );
      expect(
        sentences[0].pauseAfter,
        greaterThan(sentences[2].pauseAfter * 0.8),
      );

      final other = _Engine()..stopsAtEllipsis = true;
      await SpeechReader(other).read('He was late—again.', voice: 'v').toList();
      expect(other.read, ['He was late—again.']);
    },
  );

  test('the part before a semicolon or a colon is read by itself', () async {
    final engine = _Engine();
    await SpeechReader(engine)
        .read('Never ask him; he did it. One way: run. It is 3:50.', voice: 'v')
        .toList();
    expect(engine.read, [
      'Never ask him;',
      'he did it.',
      'One way:',
      'run.',
      'It is 3:50.',
    ]);
  });

  test('a line set apart with wide gaps is read piece by piece', () async {
    const text = 'Day 37\u3000Noon\u3000\u3000Omui Town\nEight.';
    final engine = _Engine()..stopsAtEllipsis = true;
    final sentences = await SpeechReader(
      engine,
    ).read(text, voice: 'v').toList();
    expect(engine.read, ['Day 37', 'Noon', 'Omui Town', 'Eight.']);
    expect(sentences[2].pauseAfter, greaterThan(sentences[1].pauseAfter));
  });

  test('a voice that runs through an ellipsis is stopped at it', () async {
    const text = 'I… know. “No…” Yes.';
    Future<List<SpokenSentence>> read(_Engine engine) =>
        SpeechReader(engine).read(text, voice: 'v').toList();
    final engine = _Engine();
    final sentences = await read(engine);
    expect(engine.read, ['I…', 'know. “No…”', 'Yes.']);
    expect(sentences[0].pauseAfter, lessThan(sentences[1].pauseAfter));
    expect(sentences[0].pauseAfter, greaterThan(sentences[2].pauseAfter * 0.5));

    final other = _Engine()..stopsAtEllipsis = true;
    await read(other);
    expect(other.read, [text]);
  });

  test('a voice that reads short sentences well is given each alone', () async {
    const text = 'I… know. No. Yes: go!';
    final engine = _Engine()..readsApart = true;
    final sentences = await SpeechReader(
      engine,
    ).read(text, voice: 'v').toList();
    expect(engine.read, ['I…', 'know.', 'No.', 'Yes:', 'go!']);
    expect(sentences[0].pauseAfter, greaterThan(sentences[1].pauseAfter));
    expect(sentences[3].pauseAfter, lessThan(sentences[2].pauseAfter));
  });

  test('nothing is put into the sound of a voice that reads apart', () async {
    // The dash has no word before it, so it stays with what follows.
    const text = '—“What?” he asked.';
    Future<SpeechAudio> audio({required bool apart}) async {
      final sentences = await SpeechReader(
        _Halting()..readsApart = apart,
      ).read(text, voice: 'v').toList();
      return sentences.single.audio;
    }

    final together = await audio(apart: false);
    final apart = await audio(apart: true);
    expect(apart.duration, lessThan(together.duration));
  });

  test('the rests follow the speed and what the listener wants', () async {
    Future<Duration> rest({
      double speed = 1,
      double pauses = 1,
    }) async => (await SpeechReader(
      _Engine(),
    ).read('One.', voice: 'v', speed: speed, pauses: pauses).single).pauseAfter;
    expect(await rest(speed: 1.5), lessThan(await rest()));
    expect(await rest(pauses: 1.5), greaterThan(await rest()));
  });

  test('takes away the silence around a sentence', () async {
    final sentence = await SpeechReader(
      _Engine(),
    ).read('One.', voice: 'v').single;
    expect(sentence.audio.duration.inMilliseconds, closeTo(1080, 2));
  });

  test('a WAV file holds the sound and the pause after it', () {
    final bytes = wavBytes(
      SpeechAudio(Float32List.fromList([0, 1, -2]), 1000),
      pauseAfter: const Duration(milliseconds: 5),
    );
    expect(bytes.length, 44 + 8 * 2);
    final data = ByteData.sublistView(bytes);
    expect(data.getInt16(46, Endian.little), 32767);
    expect(data.getInt16(48, Endian.little), -32767);
  });
}
