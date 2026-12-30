import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';
import 'package:read_aloud/src/rests.dart';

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

  test('a wide gap between words is a rest, one after a mark is not', () {
    List<String> parts(String text) => [
      for (final part in cutAtGaps(text, TextSentence(0, text.length)))
        part.of(text),
    ];
    const heading =
        'Day 37\u3000Noon\u3000\u3000Omui Town    “Front\u00a0Gate”';
    expect(parts(heading), [
      'Day 37',
      'Noon',
      'Omui Town',
      '“Front\u00a0Gate”',
    ]);
    expect(
      restAfter(heading, const TextSentence(0, 6), endsSentence: false),
      Rest.gap.seconds,
    );
    const typed = 'He left.  She stayed,  though.';
    expect(parts(typed), [typed]);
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

  test('no rest is put inside a word', () {
    // The mouth is shut before the "c", where the voice hurries on.
    expect(turns(stretchRests(sound([900, 100, 1500]), 'Is it? Coming now.')), [
      900,
      100,
      1500,
    ]);

    // A soft "th" is quiet for longer, but not silent.
    final samples = sound([700, 200, 1600]).samples;
    samples.fillRange(700, 900, 0.015);
    expect(
      turns(stretchRests(SpeechAudio(samples, 1000), 'Is it? Thirty now.')),
      [700, 200, 1600],
    );
  });

  test('a number counts for as long as it takes to say', () {
    // The voice also rests after "Chapter".
    final audio = sound([600, 200, 900, 200, 800]);
    const text = 'Chapter 777: Go on now, he said.';
    expect(turns(stretchRests(audio, text)), [600, 200, 900, 320, 800]);
  });
}
