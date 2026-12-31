/// A stretch of a text that is read in one go, by its place in the text.
class TextSentence {
  const TextSentence(this.start, this.end, {this.endsParagraph = false});

  final int start;
  final int end;

  /// Whether a line break follows, where the voice rests a little longer.
  final bool endsParagraph;

  String of(String text) => text.substring(start, end);

  @override
  String toString() => 'TextSentence($start, $end, $endsParagraph)';
}

// The end marks, with any quotes and brackets that close after them, up to
// the white space that follows. Stacked quotes may stand apart, as in !" "",
// but only after a quote that closes: others open what comes next.
final _end = RegExp(
  '[.!?…。！？]+'
  '(?:[”"’\'»)\\]」』]*[”"」』](?:[^\\S\\r\\n]+[”"」』]+(?=\\s|\$))+'
  '|[”"’\'»)\\]」』]*)'
  '(?=\\s|\$)',
);
final _lastWord = RegExp(r'[\p{L}\p{M}.]+$', unicode: true);
final _lowercase = RegExp(r'^\p{Ll}', unicode: true);

const _abbreviations = {
  'mr', 'mrs', 'ms', 'dr', 'prof', 'sr', 'jr', 'st', 'lt', 'col', 'gen', //
  'sgt', 'capt', 'rev', 'hon', 'vs', 'e.g', 'i.e', 'etc', 'no', 'vol', 'lv',
  'lvl',
};

/// Abbreviations that also end sentences: "etc." or a plain "No." does so
/// unless a small letter or a number follows.
const _mayEnd = {'etc', 'no', 'vol', 'jr', 'sr', 'lv', 'lvl'};

/// Cuts [text] into sentences. A line break always ends one. What a speaker
/// says and the "he asked" after it stay together.
List<TextSentence> splitSentences(String text) {
  final sentences = <TextSentence>[];
  for (final line in RegExp(r'[^\r\n]+').allMatches(text)) {
    final paragraph = line[0]!;
    var from = 0;
    final cuts = <int>[
      for (final match in _end.allMatches(paragraph))
        if (_endsSentence(paragraph, match)) match.end,
      paragraph.length,
    ];
    final found = <TextSentence>[];
    for (final cut in cuts) {
      final piece = paragraph.substring(from, cut);
      final trimmed = piece.trim();
      if (trimmed.isNotEmpty) {
        final start = line.start + from + piece.indexOf(trimmed);
        found.add(TextSentence(start, start + trimmed.length));
      }
      from = cut;
    }
    if (found.isEmpty) continue;
    final last = found.removeLast();
    sentences
      ..addAll(found)
      ..add(TextSentence(last.start, last.end, endsParagraph: true));
  }
  return sentences;
}

/// Words that no name after an initial is, so the letter before them ended
/// its sentence.
const _starters = {
  'a', 'after', 'all', 'an', 'and', 'as', 'at', 'because', 'before', 'but', //
  'can', 'do', 'even', 'for', 'from', 'he', 'her', 'his', 'how', 'i', 'if',
  'in', 'is', 'it', 'its', 'maybe', 'my', 'no', 'not', 'now', 'of', 'on', 'or',
  'our', 'perhaps', 'she', 'so', 'still', 'that', 'the', 'their', 'then',
  'there', 'these', 'they', 'this', 'those', 'to', 'was', 'we', 'what', 'when',
  'where', 'which', 'while', 'who', 'why', 'with', 'yes', 'you', 'your',
};

/// What a letter names, as in "Plan B".
final _lettered = RegExp(
  r'(?<!\p{L})(?:class|exhibit|grade|group|letter|level|option|plan|point|'
  r'rank|section|size|type|vitamin)s?\s+["“‘]?$',
  caseSensitive: false,
  unicode: true,
);
final _nextWord = RegExp(r'\.\S*\s+[^\p{L}\p{N}]*(\p{L}+)', unicode: true);

/// Whether the letter at [at] of [paragraph], with a full stop after it, is
/// short for a name, as in "J. Smith". It isn't in "It was I.", nor in "I
/// need an M. She has one." and "Plan B. Kael nodded."
bool isInitial(String paragraph, int at) {
  if (paragraph[at] == 'I') return false;
  final next = _nextWord.matchAsPrefix(paragraph, at + 1)?.group(1);
  if (next == null) return false;
  return !_starters.contains(next.toLowerCase()) &&
      !_lettered.hasMatch(paragraph.substring(0, at));
}

bool _endsSentence(String paragraph, Match end) {
  final next = paragraph.substring(end.end).trimLeft();
  if (next.isEmpty) return true;
  if (_lowercase.hasMatch(next)) return false;
  if (end[0] != '.') return true;
  final word = _lastWord
      .firstMatch(paragraph.substring(0, end.start))
      ?.group(0);
  if (word == null) return true;
  if (word.length == 1 && word == word.toUpperCase()) {
    return !isInitial(paragraph, end.start - 1);
  }
  final lower = word.toLowerCase();
  if (_mayEnd.contains(lower)) return !next.startsWith(RegExp('[0-9]'));
  return !_abbreviations.contains(lower);
}

final _quotes = RegExp('[“”"«»「」『』](?:[^\\S\\r\\n]*[“”"«»「」『』])+');

/// [text] with a stack of quotes made into one. Novels put """these""" around
/// what several people say at once, sometimes with spaces between, and the
/// voices stumble over them. Between two speakers one closes and one opens.
String withoutStackedQuotes(String text) =>
    text.replaceAllMapped(_quotes, (match) {
      final stack = match[0]!;
      bool isText(int at) =>
          at >= 0 && at < text.length && text[at].trim().isNotEmpty;
      final after = isText(match.end);
      if (!after) return stack[0];
      final last = stack[stack.length - 1];
      return isText(match.start - 1) && stack.contains(RegExp(r'\s'))
          ? '${stack[0]} $last'
          : last;
    });

/// A sentence shorter than this is read together with its neighbour.
const _short = 40;

/// The longest text that sentences are joined into, so the place in the text
/// stays close to the voice and the next audio is never long in the making.
const _joined = 160;

/// Joins short sentences of a paragraph with the ones beside them. Alone they
/// come out clipped and with a full stop's rest around each; together the
/// voice runs through "Angry? No." as a person would.
List<TextSentence> joinShort(
  String text,
  List<TextSentence> sentences,
  bool Function(String piece) fits,
) {
  final joined = <TextSentence>[];
  for (final sentence in sentences) {
    final last = joined.lastOrNull;
    if (last != null &&
        !last.endsParagraph &&
        (last.end - last.start < _short ||
            sentence.end - sentence.start < _short) &&
        sentence.end - last.start <= _joined &&
        fits(text.substring(last.start, sentence.end))) {
      joined.last = TextSentence(
        last.start,
        sentence.end,
        endsParagraph: sentence.endsParagraph,
      );
    } else {
      joined.add(sentence);
    }
  }
  return joined;
}

/// Joins [sentences] into passages, each as long as it can be while it
/// [fits]. A paragraph is only cut when it is too long for one. A line without
/// a mark at its end, such as a title, ends its passage: the voice would run
/// on into the next.
List<TextSentence> joinPassages(
  String text,
  List<TextSentence> sentences,
  bool Function(String piece) fits,
) {
  final passages = <TextSentence>[];
  void add(int start, TextSentence last) => passages.add(
    TextSentence(start, last.end, endsParagraph: last.endsParagraph),
  );
  bool joins(TextSentence next) {
    final last = passages.lastOrNull;
    if (last == null || !fits(text.substring(last.start, next.end))) {
      return false;
    }
    if (last.endsParagraph && !_endMark.hasMatch(last.of(text))) return false;
    add(passages.removeLast().start, next);
    return true;
  }

  for (var i = 0; i < sentences.length;) {
    var end = i;
    while (end < sentences.length - 1 && !sentences[end].endsParagraph) {
      end++;
    }
    final paragraph = sentences.sublist(i, end + 1);
    i = end + 1;
    if (joins(paragraph.last)) continue;
    if (fits(text.substring(paragraph.first.start, paragraph.last.end))) {
      add(paragraph.first.start, paragraph.last);
      continue;
    }
    for (final (at, sentence) in paragraph.indexed) {
      if (at == 0 || !joins(sentence)) add(sentence.start, sentence);
    }
  }
  return passages;
}

final _endMark = RegExp('[.!?…。！？][”"’\'»)\\]」』]*\$');

final _clause = RegExp('(?:[,;:，、]|[—–]|--)[”"’\']*\\s*|\\s+');

/// Cuts the sentence at [sentence] into pieces that each satisfy [fits]: at
/// commas and dashes where it can, between words where it must.
List<TextSentence> cutToFit(
  String text,
  TextSentence sentence,
  bool Function(String piece) fits,
) {
  if (fits(sentence.of(text))) return [sentence];
  final pieces = <TextSentence>[];
  var start = sentence.start;
  while (start < sentence.end) {
    final rest = text.substring(start, sentence.end);
    if (fits(rest)) {
      pieces.add(
        TextSentence(
          start,
          sentence.end,
          endsParagraph: sentence.endsParagraph,
        ),
      );
      break;
    }
    int? atClause;
    int? atWord;
    for (final match in _clause.allMatches(rest)) {
      if (match.start == 0) continue;
      final isClause = match[0]!.trim().isNotEmpty;
      if (!fits(rest.substring(0, match.end).trimRight())) break;
      if (isClause) {
        atClause = match.end;
      } else {
        atWord = match.end;
      }
    }
    // A comma right at the start would leave a scrap of a word or two.
    if (atClause != null && atWord != null && atClause * 4 < atWord) {
      atClause = null;
    }
    var cut = atClause ?? atWord;
    if (cut == null) {
      // One endless word: as much of it as fits.
      cut = rest.length;
      while (cut! > 1 && !fits(rest.substring(0, cut))) {
        cut = (cut / 2).ceil();
      }
    }
    pieces.add(
      TextSentence(start, start + rest.substring(0, cut).trimRight().length),
    );
    start += cut;
  }
  return pieces;
}
