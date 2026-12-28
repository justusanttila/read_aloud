import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../english/numbers.dart';

final _unspoken = RegExp(
  r'[\u{1f000}-\u{1faff}\u{2600}-\u{27bf}\u{2b00}-\u{2bff}\u{fe0f}\u{200d}'
  r'*~〜～_\[\]{}|#<>•‣◦·♪]+',
  unicode: true,
);
final _marked = RegExp(r'[\u{100}-\u{1eff}]', unicode: true);
final _accents = RegExp(r'\p{M}', unicode: true);
final _range = RegExp(r'(?<![\d,.-])(\d+)\s?[-–]\s?(\d+)(?![\d-]|[,.]\d)');
final _number = RegExp(
  r'(?<![\p{L}\d:.,-])([$€£¥]?)(\d{1,3}(?:,\d{3})+|\d+)((?:\.\d+)?)(\p{L}*)'
  r'(?![\d:-]|[,.]\d)(?: (hundred|thousand|million|billion|trillion)\b)?',
  unicode: true,
);
final _stretched = RegExp(r'([aeiouyhw])\1{2,}', caseSensitive: false);

const _currencies = {
  r'$': ('dollar', 'dollars'), '€': ('euro', 'euros'), //
  '£': ('pound', 'pounds'), '¥': ('yen', 'yen'),
};

/// Tidies [text] towards what Phonon was trained to read: plain letters, few
/// kinds of punctuation, and text that starts and ends like a sentence.
String phononText(String text) {
  var result = text
      .replaceAll(RegExp('[“”„‟«»″]'), '"')
      .replaceAll(RegExp('[‘’‚‛′´`]'), "'")
      .replaceAll(RegExp('[‐‑‒]'), '-')
      .replaceAllMapped(
        _marked,
        (match) => unorm.nfd(match[0]!).replaceAll(_accents, ''),
      )
      .replaceAll(_unspoken, ' ')
      .replaceAllMapped(_range, (match) {
        final (from, to) = (BigInt.parse(match[1]!), BigInt.parse(match[2]!));
        return '${match[1]}${from < to ? ' to ' : ' '}${match[2]}';
      })
      .replaceAllMapped(_number, _spoken)
      .replaceAllMapped(_stretched, (match) => match[1]!)
      .replaceAll('@', ' at ')
      .replaceAll('%', ' percent')
      .replaceAll('&', ' and ')
      .replaceAll('+', ' plus ')
      .replaceAll('=', ' equals ')
      .replaceAll(RegExp(r'…|\.{2,}'), '.')
      // It stops at a comma, and knows none of these.
      .replaceAll(RegExp('\\s*(?:[—―–]|--+)(?=["\'])'), ',')
      .replaceAll(RegExp(r'\s*(?:[—―–]|--+)\s*'), ', ')
      .replaceAll(RegExp(r'\s+-\s+'), ', ')
      .replaceAll(RegExp(r'[;()]|:(?!\S)'), ', ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(' ([,.!?])'), (match) => match[1]!)
      // Of marks in a row, the one that says most is kept.
      .replaceAllMapped(RegExp('([.!?])[,.]+'), (match) => match[1]!)
      .replaceAllMapped(RegExp(',+([.!?,]?)'), (match) {
        return match[1]!.isEmpty ? ',' : match[1]!;
      })
      .replaceAll(RegExp(r'^[\s,.]+'), '')
      .replaceAll(RegExp(r'[\s"]+$'), '');
  if (result.isEmpty) return result;
  result = result[0].toUpperCase() + result.substring(1);
  if (RegExp(r'[\p{L}\p{N}]$', unicode: true).hasMatch(result)) result += '.';
  return result;
}

String _spoken(Match match) {
  final words = numberWords('${match[2]}${match[3]}${match[4]}');
  if (words == null) return match[0]!;
  final scale = match[5];
  final currency = _currencies[match[1]];
  return [
    ...words,
    ?scale,
    if (currency != null)
      match[2] == '1' && match[3]!.isEmpty && scale == null
          ? currency.$1
          : currency.$2,
  ].join(' ');
}

/// Cuts text into the numbered pieces Phonon reads: of all the ways to put a
/// word together from the pieces it knows, the likeliest one.
class PhononTokenizer {
  PhononTokenizer._(this._pieces, this._unknown, this._unknownScore)
    : _longest = _pieces.keys.fold(
        0,
        (longest, piece) => piece.length > longest ? piece.length : longest,
      );

  /// Reads the model's `tokenizer.json`.
  factory PhononTokenizer.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final model = json['model'] as Map<String, dynamic>;
    final pieces = <String, (int, double)>{};
    var lowest = 0.0;
    for (final (id, piece)
        in (model['vocab'] as List).cast<List<dynamic>>().indexed) {
      final score = (piece[1] as num).toDouble();
      pieces[piece[0] as String] = (id, score);
      if (score < lowest) lowest = score;
    }
    return PhononTokenizer._(pieces, model['unk_id'] as int, lowest - 10);
  }

  final Map<String, (int id, double score)> _pieces;
  final int _unknown;
  final double _unknownScore;
  final int _longest;

  List<int> encode(String text) => [
    if (text.isNotEmpty)
      for (final word in text.split(' ')) ..._split('▁$word'),
  ];

  List<int> _split(String word) {
    final letters = [for (final rune in word.runes) String.fromCharCode(rune)];
    final count = letters.length;
    // For each place in the word, the best way there: its score, where its
    // last piece starts and that piece's number.
    final scores = List.filled(count + 1, double.negativeInfinity)..[0] = 0;
    final starts = List.filled(count + 1, 0);
    final ids = List.filled(count + 1, _unknown);
    for (var from = 0; from < count; from++) {
      void offer(int to, int id, double score) {
        if (scores[from] + score <= scores[to]) return;
        scores[to] = scores[from] + score;
        starts[to] = from;
        ids[to] = id;
      }

      var piece = '';
      for (var to = from + 1; to <= count; to++) {
        piece += letters[to - 1];
        if (piece.length > _longest) break;
        if (_pieces[piece] case (final id, final score)?) offer(to, id, score);
      }
      if (!_pieces.containsKey(letters[from])) {
        offer(from + 1, _unknown, _unknownScore);
      }
    }
    final parts = <List<int>>[];
    for (var end = count; end > 0; end = starts[end]) {
      parts.add(
        ids[end] == _unknown
            ? _bytes(letters.sublist(starts[end], end).join())
            : [ids[end]],
      );
    }
    return [for (final part in parts.reversed) ...part];
  }

  /// A letter it doesn't know is read byte by byte.
  List<int> _bytes(String letter) => [
    for (final byte in utf8.encode(letter))
      _pieces['<0x${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}>']
              ?.$1 ??
          _unknown,
  ];
}
