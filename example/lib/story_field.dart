import 'package:local_speech/local_speech.dart';
import 'package:material_ui/material_ui.dart';

/// The text both sides read, with the words Kokoro guesses or skips marked
/// and the sentence being read highlighted.
class StoryController extends TextEditingController {
  StoryController(this._pronouncer, {super.text}) {
    _lookUp();
    addListener(_lookUp);
  }

  /// Whose dictionary the marks go by.
  EnglishPronouncer get pronouncer => _pronouncer;
  EnglishPronouncer _pronouncer;
  set pronouncer(EnglishPronouncer value) {
    if (value == _pronouncer) return;
    _pronouncer = value;
    _lookedUp = null;
    notifyListeners();
  }

  late Pronunciation pronunciation;
  String? _lookedUp;

  /// The sentence the voice is at.
  (int, int)? get spoken => _spoken;
  (int, int)? _spoken;
  set spoken((int, int)? value) {
    if (value == _spoken) return;
    _spoken = value;
    notifyListeners();
  }

  void _lookUp() {
    if (text == _lookedUp) return;
    _lookedUp = text;
    pronunciation = pronouncer.pronounce(text);
  }

  void select(int start, int end) =>
      selection = TextSelection(baseOffset: start, extentOffset: end);

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    _lookUp();
    final colors = Theme.of(context).colorScheme;
    final (from, to) = _spoken ?? (0, 0);
    // Where each marked word is, and whether it is guessed or skipped.
    final marks = [
      for (final word in pronunciation.guessed) (word.start, word.end, true),
      for (final word in pronunciation.unread) (word.start, word.end, false),
    ]..sort((a, b) => a.$1 - b.$1);
    // Every place where the look of the text changes.
    final edges = <int>{
      0,
      text.length,
      for (final edge in [from, to])
        if (edge <= text.length) edge,
      for (final (start, end, _) in marks) ...[start, end],
    }.toList()..sort();
    final spans = <TextSpan>[];
    var next = 0;
    for (var i = 0; i + 1 < edges.length; i++) {
      final start = edges[i];
      final end = edges[i + 1];
      while (next < marks.length && marks[next].$2 <= start) {
        next++;
      }
      final isMarked = next < marks.length && marks[next].$1 <= start;
      final isUnread = isMarked && !marks[next].$3;
      final isSpoken = start >= from && end <= to;
      spans.add(
        TextSpan(
          text: text.substring(start, end),
          style: TextStyle(
            backgroundColor: isSpoken ? colors.primaryContainer : null,
            color: isUnread
                ? colors.error
                : (isSpoken ? colors.onPrimaryContainer : null),
            decoration: isMarked ? TextDecoration.underline : null,
            decorationColor: isUnread ? colors.error : colors.primary,
            decorationStyle: isUnread
                ? TextDecorationStyle.wavy
                : TextDecorationStyle.dotted,
            decorationThickness: 2,
          ),
        ),
      );
    }
    return TextSpan(style: style, children: spans);
  }
}
