import 'package:local_speech/local_speech.dart';
import 'package:material_ui/material_ui.dart';

/// The text both sides read, with the words the dictionary lacks marked and
/// the sentence being read highlighted.
class StoryController extends TextEditingController {
  StoryController(this.pronouncer, {super.text}) {
    _lookUp();
    addListener(_lookUp);
  }

  final EnglishPronouncer pronouncer;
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

  void select(UnreadWord word) =>
      selection = TextSelection(baseOffset: word.start, extentOffset: word.end);

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    _lookUp();
    final colors = Theme.of(context).colorScheme;
    final (from, to) = _spoken ?? (0, 0);
    // Every place where the look of the text changes.
    final edges = <int>{
      0,
      text.length,
      for (final edge in [from, to])
        if (edge <= text.length) edge,
      for (final word in pronunciation.unread) ...[word.start, word.end],
    }.toList()..sort();
    final spans = <TextSpan>[];
    var next = 0;
    for (var i = 0; i + 1 < edges.length; i++) {
      final start = edges[i];
      final end = edges[i + 1];
      final unread = pronunciation.unread;
      while (next < unread.length && unread[next].end <= start) {
        next++;
      }
      final isUnread = next < unread.length && unread[next].start <= start;
      final isSpoken = start >= from && end <= to;
      spans.add(
        TextSpan(
          text: text.substring(start, end),
          style: TextStyle(
            backgroundColor: isSpoken ? colors.primaryContainer : null,
            color: isUnread
                ? colors.error
                : (isSpoken ? colors.onPrimaryContainer : null),
            decoration: isUnread ? TextDecoration.underline : null,
            decorationColor: colors.error,
            decorationStyle: TextDecorationStyle.wavy,
          ),
        ),
      );
    }
    return TextSpan(style: style, children: spans);
  }
}
