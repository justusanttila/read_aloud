import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'accent.dart';
import 'romaji.dart';

// The numbers the network knows letters and sounds by are their places here.
// The first four are a filler, the start, the end and an unknown letter.
const _letters = {
  EnglishAccent.american:
      '____AIOWYbdfhijklmnpstuvwz\'-.BCDEFGHJKLMNPQRSTUVXZacegoqrxy',
  EnglishAccent.british:
      '____AIQWYabdfhijklmnpstuvwz\'-.BCDEFGHJKLMNOPRSTUVXZcegoqrxy',
};
const _sounds = {
  EnglishAccent.american: '____AIOWYbdfhijklmnpstuvwzæðŋɑɔəɛɜɡɪɹɾʃʊʌʒʔʤʧˈˌθᵊᵻ',
  EnglishAccent.british: '____AIQWYabdfhijklmnpstuvwzðŋɑɒɔəɛɜɡɪɹʃʊʌʒʤʧˈˌːθᵊ',
};
const _start = 1;
const _stop = 2;

const _width = 128;
const _hidden = 1024;
const _symbolCount = 63;
const _positionCount = 66;

/// The network counts places in a word from here.
const _firstPosition = 2;
const _longestWord = 60;

/// Works out how a word sounds from its spelling, for words the dictionary
/// lacks, mostly invented names. Names spelled like Japanese are read by the
/// rules of Japanese; the rest go through a small network trained on
/// Misaki's dictionary, the one Misaki itself falls back on. The answer is a
/// guess: it is always something sayable, not always right.
class WordGuesser {
  WordGuesser._(this._network, this._accent);

  final _Network _network;
  final EnglishAccent _accent;
  final _guesses = <String, String?>{};

  /// Reads the network from the app's assets in [folder], where
  /// [EnglishDictionary.load] finds the dictionary.
  static Future<WordGuesser> load({
    EnglishAccent accent = EnglishAccent.american,
    String folder = 'assets/english',
    AssetBundle? bundle,
  }) async {
    final data = await (bundle ?? rootBundle).load(
      '$folder/${accent.asset}_guesser.bin.gz',
    );
    return WordGuesser.decode(data.buffer.asUint8List(), accent: accent);
  }

  factory WordGuesser.decode(
    List<int> packed, {
    EnglishAccent accent = EnglishAccent.american,
  }) => WordGuesser._(_Network(_Weights(gzip.decode(packed))), accent);

  /// The sound of [word] in Misaki's symbols, or null when it isn't written
  /// in the letters of English.
  String? guess(String word) => _guesses.putIfAbsent(word, () => _guess(word));

  String? _guess(String word) {
    if (word.isEmpty || word.length > _longestWord) return null;
    final romaji = pronounceRomaji(word, accent: _accent);
    if (romaji != null) return romaji;
    final letters = <int>[];
    for (final letter in word.split('')) {
      final number = _letters[_accent]!.indexOf(letter);
      if (number < 4) return null;
      letters.add(number);
    }
    final symbols = _sounds[_accent]!;
    final sounds = _network.read([_start, ...letters, _stop]);
    final result = [
      for (final sound in sounds)
        if (sound >= 4 && sound < symbols.length) symbols[sound],
    ].join();
    return result.isEmpty ? null : result;
  }
}

/// A transformer with one layer on each side, small enough to run in Dart in
/// a few milliseconds a word.
class _Network {
  _Network(_Weights weights)
    : _symbols = weights.take(_symbolCount * _width),
      _encoder = _Layer(weights, readsOther: false),
      _decoder = _Layer(weights, readsOther: true);

  final Float32List _symbols;
  final _Layer _encoder;
  final _Layer _decoder;

  /// The sounds for [letters], the likeliest one at each step.
  List<int> read(List<int> letters) {
    final inputs = [
      for (final (i, letter) in letters.indexed)
        _encoder.embed(_symbols, letter, i),
    ];
    // Every letter looks at the whole word.
    final spelling = _Memory();
    for (final input in inputs) {
      _encoder.self.remember(input, spelling);
    }
    final word = _Memory();
    for (final input in inputs) {
      _decoder.other!.remember(_encoder.apply(input, spelling), word);
    }

    final said = _Memory();
    final sounds = <int>[];
    var last = _start;
    while (sounds.length < _longestWord) {
      final input = _decoder.embed(_symbols, last, sounds.length);
      _decoder.self.remember(input, said);
      final state = _decoder.apply(input, said, word);
      var best = 0;
      var bestScore = double.negativeInfinity;
      for (var symbol = 0; symbol < _symbolCount; symbol++) {
        final score = _dot(_symbols, symbol * _width, state, _width);
        if (score > bestScore) {
          best = symbol;
          bestScore = score;
        }
      }
      if (best == _stop) break;
      sounds.add(best);
      last = best;
    }
    return sounds;
  }
}

class _Layer {
  _Layer(_Weights weights, {required bool readsOther})
    : _positions = weights.take(_positionCount * _width),
      _embedNorm = _Norm(weights),
      self = _Attention(weights),
      _selfNorm = _Norm(weights),
      other = readsOther ? _Attention(weights) : null,
      _otherNorm = readsOther ? _Norm(weights) : null,
      _widen = _Linear(weights, _width, _hidden),
      _narrow = _Linear(weights, _hidden, _width),
      _lastNorm = _Norm(weights);

  final Float32List _positions;
  final _Norm _embedNorm;
  final _Attention self;
  final _Norm _selfNorm;
  final _Attention? other;
  final _Norm? _otherNorm;
  final _Linear _widen;
  final _Linear _narrow;
  final _Norm _lastNorm;

  Float32List embed(Float32List symbols, int symbol, int position) {
    final result = Float32List(_width);
    final at = (position + _firstPosition) * _width;
    for (var i = 0; i < _width; i++) {
      result[i] = symbols[symbol * _width + i] + _positions[at + i];
    }
    return _embedNorm.apply(result);
  }

  Float32List apply(Float32List input, _Memory own, [_Memory? word]) {
    var state = _selfNorm.apply(_sum(self.look(input, own), input));
    if (word != null) {
      state = _otherNorm!.apply(_sum(other!.look(state, word), state));
    }
    final wide = _widen.apply(state);
    for (var i = 0; i < wide.length; i++) {
      wide[i] = _gelu(wide[i]);
    }
    return _lastNorm.apply(_sum(_narrow.apply(wide), state));
  }
}

/// What an attention has seen so far.
class _Memory {
  final keys = <Float32List>[];
  final values = <Float32List>[];
}

class _Attention {
  _Attention(_Weights weights)
    : _query = _Linear(weights, _width, _width),
      _key = _Linear(weights, _width, _width),
      _value = _Linear(weights, _width, _width),
      _out = _Linear(weights, _width, _width);

  final _Linear _query;
  final _Linear _key;
  final _Linear _value;
  final _Linear _out;

  void remember(Float32List state, _Memory memory) {
    memory.keys.add(_key.apply(state));
    memory.values.add(_value.apply(state));
  }

  Float32List look(Float32List state, _Memory memory) {
    final query = _query.apply(state);
    final scores = [
      for (final key in memory.keys) _dot(key, 0, query, _width) / sqrt(_width),
    ];
    final highest = scores.reduce(max);
    final weights = [for (final score in scores) exp(score - highest)];
    final total = weights.reduce((a, b) => a + b);
    final mixed = Float32List(_width);
    for (final (i, value) in memory.values.indexed) {
      final weight = weights[i] / total;
      for (var j = 0; j < _width; j++) {
        mixed[j] += value[j] * weight;
      }
    }
    return _out.apply(mixed);
  }
}

class _Linear {
  _Linear(_Weights weights, int from, this._to)
    : _rows = weights.take(from * _to),
      _bias = weights.take(_to);

  final int _to;
  final Float32List _rows;
  final Float32List _bias;

  Float32List apply(Float32List input) {
    final result = Float32List(_to);
    for (var row = 0; row < _to; row++) {
      result[row] =
          _bias[row] + _dot(_rows, row * input.length, input, input.length);
    }
    return result;
  }
}

class _Norm {
  _Norm(_Weights weights)
    : _scale = weights.take(_width),
      _shift = weights.take(_width);

  final Float32List _scale;
  final Float32List _shift;

  /// Evens out [values] in place.
  Float32List apply(Float32List values) {
    var sum = 0.0;
    for (final value in values) {
      sum += value;
    }
    final mean = sum / _width;
    var squares = 0.0;
    for (final value in values) {
      squares += (value - mean) * (value - mean);
    }
    final spread = sqrt(squares / _width + 1e-5);
    for (var i = 0; i < _width; i++) {
      values[i] = (values[i] - mean) / spread * _scale[i] + _shift[i];
    }
    return values;
  }
}

/// Adds [other] to [values] in place.
Float32List _sum(Float32List values, Float32List other) {
  for (var i = 0; i < values.length; i++) {
    values[i] += other[i];
  }
  return values;
}

/// [length] is a multiple of four, as every array here is.
double _dot(Float32List rows, int from, Float32List input, int length) {
  final a = Float32x4List.sublistView(rows, from, from + length);
  final b = Float32x4List.sublistView(input);
  var sum = Float32x4.zero();
  for (var i = 0; i < a.length; i++) {
    sum += a[i] * b[i];
  }
  return sum.x + sum.y + sum.z + sum.w;
}

double _gelu(double x) {
  // Abramowitz and Stegun's formula for the error function.
  final z = x.abs() / sqrt2;
  final t = 1 / (1 + 0.3275911 * z);
  final tail =
      t *
      (0.254829592 +
          t *
              (-0.284496736 +
                  t * (1.421413741 + t * (-1.453152027 + t * 1.061405429)))) *
      exp(-z * z);
  return x >= 0 ? x * (1 - tail / 2) : x * tail / 2;
}

/// Reads the packed half precision numbers one array after the other, in the
/// order tool/pack_guesser.py writes them.
class _Weights {
  _Weights(List<int> bytes)
    : _data = ByteData.sublistView(Uint8List.fromList(bytes));

  final ByteData _data;
  int _at = 0;

  Float32List take(int count) {
    final result = Float32List(count);
    for (var i = 0; i < count; i++, _at += 2) {
      final half = _data.getUint16(_at, Endian.little);
      final exponent = (half >> 10) & 31;
      final fraction = half & 1023;
      final size = exponent == 0
          ? fraction * pow(2.0, -24)
          : (1024 + fraction) * pow(2.0, exponent - 25);
      result[i] = (half & 0x8000 == 0 ? size : -size).toDouble();
    }
    return result;
  }
}
