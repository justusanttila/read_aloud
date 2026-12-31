import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';

/// Makes a sentence when the test says so.
class _Maker implements SpeechMaker {
  final asked = <String>[];
  final making = <String, Completer<SpeechAudio?>>{};

  @override
  bool hasSpeed = true;

  @override
  bool get readsApart => false;

  @override
  bool get readsPassages => false;

  @override
  bool get stopsAtEllipsis => true;

  @override
  bool get variesByTake => true;

  @override
  bool fits(String text, {required String voice}) => true;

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
  }) {
    asked.add(text);
    return (making[text] = Completer()).future;
  }

  void finish(String text) => making[text]!.complete(
    SpeechAudio(Float32List(100)..fillRange(0, 100, 0.25), 24000),
  );
}

void main() {
  late _Maker maker;
  setUp(() => maker = _Maker());

  test('a sentence is made once for each voice and speed', () async {
    final speech = SpeechMemory().over(maker, name: 'm');
    final both = [
      speech.speak('One.', voice: 'a'),
      // Asked for again while it is being made.
      speech.speak('One.', voice: 'a'),
    ];
    maker.finish('One.');
    for (final audio in await Future.wait(both)) {
      expect(audio!.samples.first, closeTo(0.25, 0.0001));
    }
    await speech.speak('One.', voice: 'a');
    expect(maker.asked, ['One.']);

    for (final (voice, speed) in [('b', 1.0), ('a', 1.2)]) {
      final other = speech.speak('One.', voice: voice, speed: speed);
      maker.finish('One.');
      await other;
    }
    expect(maker.asked, hasLength(3));
  });

  test('forgets the audio used longest ago when it is full', () async {
    // Two sentences of 100 samples fit.
    final speech = SpeechMemory(maxBytes: 400).over(maker, name: 'm');
    Future<void> say(String text) async {
      final before = maker.asked.length;
      final audio = speech.speak(text, voice: 'a');
      if (maker.asked.length > before) maker.finish(text);
      await audio;
    }

    await say('1');
    await say('2');
    await say('1');
    await say('3');
    await say('1');
    expect(maker.asked, ['1', '2', '3']);
    await say('2');
    expect(maker.asked, ['1', '2', '3', '2']);
  });

  test('a failure is not kept', () async {
    final speech = SpeechMemory().over(maker, name: 'm');
    final failing = speech.speak('One.', voice: 'a');
    maker.making['One.']!.completeError('no');
    await expectLater(failing, throwsA('no'));
    final again = speech.speak('One.', voice: 'a');
    maker.finish('One.');
    expect(await again, isNotNull);
  });

  test('one at a time, only the latest waits', () async {
    final memory = SpeechMemory();
    final speech = memory.over(maker, name: 'm', oneAtATime: true);
    final first = speech.speak('1', voice: 'a');
    final second = speech.speak('2', voice: 'a');
    final failed = expectLater(second, throwsStateError);
    final third = speech.speak('3', voice: 'a');
    await failed;
    expect(maker.asked, ['1']);
    var settled = false;
    unawaited(memory.settle().then((_) => settled = true));
    maker.finish('1');
    await first;
    await pumpEventQueue();
    expect(maker.asked, ['1', '3']);
    expect(settled, isFalse);
    maker.finish('3');
    await third;
    await pumpEventQueue();
    expect(settled, isTrue);
  });
}
