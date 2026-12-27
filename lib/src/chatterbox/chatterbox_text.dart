import 'dart:convert';

/// Tidies [text] the way Chatterbox's own reader does: it was trained on
/// plain punctuation and on text that starts and ends like a sentence.
String chatterboxText(String text) {
  var result = text
      .replaceAll(RegExp('[“”„«»]'), '"')
      .replaceAll(RegExp('[‘’´`]'), "'")
      .replaceAll('…', '...')
      // It runs straight through a dash, but stops at a comma.
      .replaceAll(RegExp('\\s*(?:[—―]|--)(?=["\'])'), ',')
      .replaceAll(RegExp(r'\s*(?:[—―]|--)\s*'), ', ')
      .replaceAll('–', '-')
      .replaceAll(':', ',')
      .replaceAllMapped(RegExp(' ([,.!?])'), (match) => match[1]!)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (result.isEmpty) return result;
  result = result[0].toUpperCase() + result.substring(1);
  return RegExp('[.!?,-]["\')]*\$').hasMatch(result) ? result : '$result.';
}

/// Cuts text into the numbered pieces Chatterbox reads, as GPT-2 does: a
/// word's bytes are joined pair by pair, the most common pairs first.
class ChatterboxTokenizer {
  ChatterboxTokenizer._(this._pieces, this._ranks, this._commands);

  /// Reads the model's `tokenizer.json`.
  factory ChatterboxTokenizer.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final model = json['model'] as Map<String, dynamic>;
    final ranks = <String, int>{};
    for (final (rank, merge) in (model['merges'] as List).indexed) {
      ranks[merge is List ? merge.join(' ') : merge as String] = rank;
    }
    return ChatterboxTokenizer._(
      (model['vocab'] as Map<String, dynamic>).cast<String, int>(),
      ranks,
      {
        for (final token
            in (json['added_tokens'] as List).cast<Map<String, dynamic>>())
          token['content'] as String: token['id'] as int,
      },
    );
  }

  final Map<String, int> _pieces;
  final Map<String, int> _ranks;

  /// Pieces that stand for something other than their letters: the end of
  /// the text, and sounds such as "[laugh]".
  final Map<String, int> _commands;

  static const _end = '<|endoftext|>';

  static final _words = RegExp(
    r"'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+"
    r'|\s+(?!\S)|\s+',
    unicode: true,
  );

  /// GPT-2 writes each byte as a letter that can be seen.
  static final List<String> _letters = () {
    bool shown(int byte) =>
        byte >= 33 && byte <= 126 ||
        byte >= 161 && byte <= 172 ||
        byte >= 174 && byte <= 255;
    var next = 256;
    return [
      for (var byte = 0; byte < 256; byte++)
        String.fromCharCode(shown(byte) ? byte : next++),
    ];
  }();

  List<int> encode(String text) {
    final ids = <int>[];
    final commands = RegExp(
      _commands.keys.where((it) => it != _end).map(RegExp.escape).join('|'),
    );
    void plain(String part) {
      for (final word in _words.allMatches(part)) {
        ids.addAll(_split(word[0]!));
      }
    }

    var from = 0;
    if (commands.pattern.isNotEmpty) {
      for (final match in commands.allMatches(text)) {
        plain(text.substring(from, match.start));
        ids.add(_commands[match[0]]!);
        from = match.end;
      }
    }
    plain(text.substring(from));
    final end = _commands[_end];
    return [...ids, ?end, ?end];
  }

  Iterable<int> _split(String word) {
    final parts = [for (final byte in utf8.encode(word)) _letters[byte]];
    while (parts.length > 1) {
      int? best;
      var bestRank = _ranks.length;
      for (var i = 0; i + 1 < parts.length; i++) {
        final rank = _ranks['${parts[i]} ${parts[i + 1]}'];
        if (rank != null && rank < bestRank) {
          bestRank = rank;
          best = i;
        }
      }
      if (best == null) break;
      // Every place of the pair, not only the first.
      final (left, right) = (parts[best], parts[best + 1]);
      for (var i = best; i + 1 < parts.length; i++) {
        if (parts[i] == left && parts[i + 1] == right) {
          parts.replaceRange(i, i + 2, [left + right]);
        }
      }
    }
    return [for (final part in parts) ?_pieces[part]];
  }
}
