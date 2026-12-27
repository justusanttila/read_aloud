import 'package:flutter_test/flutter_test.dart';
import 'package:local_speech/src/english/numbers.dart';

void main() {
  test('numbers in words', () {
    for (final (number, words) in [
      ('0', 'zero'),
      ('12', 'twelve'),
      ('40', 'forty'),
      ('105', 'one hundred five'),
      ('1000', 'one thousand'),
      ('1,250', 'one thousand two hundred fifty'),
      ('2,000,001', 'two million one'),
      ('1066', 'one thousand sixty-six'),
      ('1905', 'nineteen oh five'),
      ('1900', 'nineteen hundred'),
      ('2025', 'twenty twenty-five'),
      ('1980s', 'nineteen eighties'),
      ('21st', 'twenty-first'),
      ('20th', 'twentieth'),
      ('100th', 'one hundredth'),
      ('1234th', 'one thousand two hundred thirty-fourth'),
      ('3.14', 'three point one four'),
      ('007', 'zero zero seven'),
      ('10km', 'ten kilometers'),
      ('3D', 'three D'),
    ]) {
      expect(numberWords(number)?.join(' '), words, reason: number);
    }
    expect(numberWords('1,2'), isNull);
  });

  test('a British hundred has an "and" after it', () {
    expect(numberWords('105', and: true)!.join(' '), 'one hundred and five');
    expect(numberWords('2001', and: true)!.join(' '), 'two thousand and one');
  });
}
