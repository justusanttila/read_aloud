import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_speech/local_speech.dart';
import 'package:local_speech/src/rests.dart';

/// Sound of 1000 samples a second that is loud and quiet in turn, for the
/// given milliseconds each.
SpeechAudio sound(List<int> turns) => SpeechAudio(
  Float32List.fromList([
    for (final (i, length) in turns.indexed)
      for (var n = 0; n < length; n++) i.isEven ? 0.5 : 0.0,
  ]),
  1000,
);

/// The lengths of the loud and quiet turns of [audio].
List<int> turns(SpeechAudio audio) {
  final lengths = <int>[];
  double? last;
  for (final sample in audio.samples) {
    if (sample == last) {
      lengths.last++;
    } else {
      lengths.add(1);
      last = sample;
    }
  }
  return lengths;
}

void main() {
  test('each mark asks for its own rest', () {
    List<Rest> rests(String text) => [for (final r in restsIn(text)) r.$2];
    expect(rests('Mr. Smith paid 3.50, then left.'), [
      Rest.comma,
      Rest.sentence,
    ]);
    expect(rests('"What?" he asked. "I... I know…" Oh—no: wait!'), [
      Rest.comma,
      Rest.sentence,
      Rest.ellipsis,
      Rest.ellipsis,
      Rest.dash,
      Rest.colon,
      Rest.sentence,
    ]);
    expect(rests('He was... late'), [Rest.hesitation]);
  });

  test('an ellipsis and a paragraph rest longer than a full stop', () {
    double rest(String text, {bool sentence = true, bool paragraph = false}) =>
        restAfter(
          text,
          TextSentence(0, text.length, endsParagraph: paragraph),
          endsSentence: sentence,
        );
    expect(rest('Well…”'), greaterThan(rest('Well.”')));
    expect(rest('Well.', paragraph: true), greaterThan(rest('Well.')));
    expect(rest('Well,', sentence: false), lessThan(rest('Well.')));
  });

  test('rests inside the sound grow to what their marks ask for', () {
    // The voice stops as long at the comma as at the full stop.
    const text = 'Oh yes, I know. It is late.';
    final audio = sound([500, 200, 500, 200, 800]);
    expect(turns(stretchRests(audio, text)), [500, 200, 500, 420, 800]);
    expect(turns(stretchRests(audio, text, scale: 2)), [
      500,
      200,
      500,
      840,
      800,
    ]);
    expect(turns(stretchRests(audio, text, scale: 0.1)), turns(audio));
  });

  test('a mark the voice ran through changes nothing', () {
    final audio = sound([2000]);
    expect(turns(stretchRests(audio, 'Oh yes—I know it is late.')), [2000]);
  });
}
