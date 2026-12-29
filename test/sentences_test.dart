import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/src/english/sentences.dart';

List<String> split(String text) => [
  for (final sentence in splitSentences(text)) sentence.of(text),
];

void main() {
  test('sentences end at end marks, with the quotes that close after them', () {
    expect(split('"Stop!" She ran. Was it over? Yes…'), [
      '"Stop!"',
      'She ran.',
      'Was it over?',
      'Yes…',
    ]);
  });

  test('what is said and who says it stay together', () {
    expect(split('"Why?" he asked. "Well... because."'), [
      '"Why?" he asked.',
      '"Well... because."',
    ]);
  });

  test('a letter that is no initial ends one', () {
    expect(split('A size S... Or maybe M. I can’t decide. Ask J. Smith.'), [
      'A size S...',
      'Or maybe M.',
      'I can’t decide.',
      'Ask J. Smith.',
    ]);
    expect(split('We need plan B. Kael nodded at “rank C.” It’s fine.'), [
      'We need plan B.',
      'Kael nodded at “rank C.”',
      'It’s fine.',
    ]);
  });

  test('titles and initials do not end a sentence', () {
    expect(split('Mr. Okabe met Dr. J. Smith. It was I. No. 5 won.'), [
      'Mr. Okabe met Dr. J. Smith.',
      'It was I.',
      'No. 5 won.',
    ]);
    expect(split('A Lv. 5 mage. Max Lv. He left.'), [
      'A Lv. 5 mage.',
      'Max Lv.',
      'He left.',
    ]);
    expect(split('No. He left.'), ['No.', 'He left.']);
  });

  test('a line break ends a sentence and a paragraph', () {
    const text = 'Chapter One\n\n  One. Two.\n';
    final sentences = splitSentences(text);
    expect(split(text), ['Chapter One', 'One.', 'Two.']);
    expect(sentences.map((s) => s.endsParagraph), [true, false, true]);
  });

  group('a sentence too long for the model', () {
    List<String> cut(String text, int longest) => [
      for (final piece in cutToFit(
        text,
        TextSentence(0, text.length, endsParagraph: true),
        (piece) => piece.length <= longest,
      ))
        piece.of(text),
    ];

    test('is cut at the last comma that fits', () {
      expect(cut('One two, three four, five six seven.', 22), [
        'One two, three four,',
        'five six seven.',
      ]);
    });

    test('is cut between words when there is no comma', () {
      expect(cut('one two three four', 9), ['one two', 'three', 'four']);
    });

    test('is cut inside a word that alone is too long', () {
      final pieces = cut('a' * 25, 10);
      expect(pieces.join(), 'a' * 25);
      expect(pieces.every((piece) => piece.length <= 10), isTrue);
    });
  });

  test('short sentences are joined with their neighbours', () {
    List<String> joined(String text, {int fits = 500}) => [
      for (final sentence in joinShort(
        text,
        splitSentences(text),
        (piece) => piece.length <= fits,
      ))
        sentence.of(text),
    ];
    const long = 'The guards were already lowering the heavy chains.';
    expect(joined('"Angry? No." She turned a page.'), [
      '"Angry? No." She turned a page.',
    ]);
    expect(joined('$long $long'), [long, long]);
    expect(joined('$long Yes. $long'), ['$long Yes.', long]);
    expect(joined('Yes.\nNo.'), ['Yes.', 'No.'], reason: 'paragraphs');
    expect(joined('One two. Three.', fits: 10), ['One two.', 'Three.']);
    for (final piece in joined('Yes. ' * 100)) {
      expect(piece.length, lessThanOrEqualTo(160));
    }
  });

  test('stacked quotes around what several people say count as one', () {
    expect(withoutStackedQuotes('"""Yes, Captain!"""'), '"Yes, Captain!"');
    expect(withoutStackedQuotes('"" "Yes!" ""'), '"Yes!"');
    expect(
      withoutStackedQuotes('“ “ “Yes!” ” ” they said.'),
      '“Yes!” they said.',
    );
    expect(withoutStackedQuotes('He sat. """Yes!"""'), 'He sat. "Yes!"');
    expect(withoutStackedQuotes('『「Yes!」』'), '「Yes!」');
  });

  test('two speakers after one another keep their own quotes', () {
    expect(withoutStackedQuotes('"Yes!" "No!"'), '"Yes!" "No!"');
    expect(withoutStackedQuotes('“Yes!”” ““No!”'), '“Yes!” “No!”');
  });

  test('stacked quotes that stand apart stay with what they close', () {
    const text = 'He turned. "" "We are ready!" "" Nobody moved.';
    expect(
      [for (final sentence in splitSentences(text)) sentence.of(text)],
      ['He turned.', '"" "We are ready!" ""', 'Nobody moved.'],
    );
  });
}
