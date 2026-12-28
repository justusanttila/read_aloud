import 'dart:convert';

/// Cuts text into the numbered pieces a model reads: of all the ways to put a
/// word together from the pieces it knows, the likeliest one.
class PieceTokenizer {
  PieceTokenizer._(this._pieces, this._unknown, this._unknownScore)
    : _longest = _pieces.keys.fold(
        0,
        (longest, piece) => piece.length > longest ? piece.length : longest,
      );

  /// Reads the model's `tokenizer.json`.
  factory PieceTokenizer.decode(String source) {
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
    return PieceTokenizer._(pieces, model['unk_id'] as int, lowest - 10);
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
