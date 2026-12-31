import 'english/pronouncer.dart';
import 'files/speech_model.dart';
import 'speech_engine.dart';

/// Words that a voice says wrong, with how they sound written out in plain
/// letters: "Omui" as "oh-moo-ee". Any voice can read those, so they suit the
/// models that work from the text itself and those of a service.
class Respellings {
  /// Takes words, or a few words together, with how each is written out.
  /// Capitals and accents make no difference to which words are meant.
  ///
  /// The syllables are [joined] for most voices; [SpeechModel.joinsSyllables]
  /// says whether for one on the device.
  Respellings(Map<String, String> words, {bool joined = true}) {
    for (final MapEntry(key: word, value: written) in words.entries) {
      final key = _fold(word.trim()).text;
      final said = spoken(written, joined: joined);
      if (key.isNotEmpty && said.isNotEmpty) _said[key] = said;
    }
    if (_said.isEmpty) return;
    // The longer of two that start alike is meant where all of it stands.
    final keys = _said.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    _words = RegExp(
      '(?<!$_letter)(?:${keys.map(RegExp.escape).join('|')})(?!$_letter)',
      unicode: true,
    );
  }

  static const _letter = r'[\p{L}\p{N}]';

  final _said = <String, String>{};
  RegExp? _words;

  bool get isEmpty => _words == null;

  /// [written] as it is given to a voice. The syllables are joined: a voice
  /// makes one word of "ohmooee", but may stop within "oh-moo-ee", and spells
  /// out syllables in capitals. Single letters stay apart, to be spelled out.
  /// A voice that isn't given them [joined] keeps the hyphens: it says
  /// "chee-yoo-kee" whole, and loses a syllable of "cheeyookee".
  static String spoken(String written, {bool joined = true}) => written
      .trim()
      .split(RegExp(r'\s+'))
      .map((word) {
        final parts = word.split(RegExp('[-‐‑]+'))
          ..removeWhere((part) => part.isEmpty);
        return parts.length < 2 || parts.every((part) => part.length == 1)
            ? parts.join()
            : parts.join(joined ? '' : '-').toLowerCase();
      })
      .join(' ');

  /// [text] with the words written out. What hangs on a word stays: "Omui’s"
  /// and "Omui-sama" follow "Omui".
  String apply(String text) {
    final words = _words;
    if (words == null) return text;
    final folded = _fold(text);
    final result = StringBuffer();
    var from = 0;
    for (final match in words.allMatches(folded.text)) {
      result
        ..write(text.substring(from, folded.places[match.start]))
        ..write(_said[match[0]]);
      from = folded.places[match.end];
    }
    if (from == 0) return text;
    return (result..write(text.substring(from))).toString();
  }

  /// [text] in small letters without accents, with where each letter of it
  /// was, and the end.
  static ({String text, List<int> places}) _fold(String text) {
    final folded = StringBuffer();
    final places = <int>[];
    var at = 0;
    for (final rune in text.runes) {
      final letter = String.fromCharCode(rune);
      final plain = rune < 128
          ? letter.toLowerCase()
          : switch (letter) {
              '’' => "'",
              '‐' || '‑' => '-',
              _ => EnglishPronouncer.bare(letter).toLowerCase(),
            };
      folded.write(plain);
      for (var i = 0; i < plain.length; i++) {
        places.add(at);
      }
      at += letter.length;
    }
    return (text: folded.toString(), places: places..add(at));
  }
}

/// A voice that is given some words written out as they sound. The text its
/// reader works with stays as it is, so the sentences keep their places.
///
/// It goes around a [SpeechMemory]'s maker, not inside: a word written out
/// another way is then other audio.
class RespellingMaker implements SpeechMaker {
  const RespellingMaker(this._maker, this._respellings);

  final SpeechMaker _maker;
  final Respellings _respellings;

  @override
  bool get hasSpeed => _maker.hasSpeed;

  @override
  bool get stopsAtEllipsis => _maker.stopsAtEllipsis;

  @override
  bool get readsApart => _maker.readsApart;

  @override
  bool get readsPassages => _maker.readsPassages;

  @override
  bool get variesByTake => _maker.variesByTake;

  @override
  bool fits(String text, {required String voice}) =>
      _maker.fits(_respellings.apply(text), voice: voice);

  @override
  String soundOf(String text, {required String voice}) =>
      _maker.soundOf(_respellings.apply(text), voice: voice);

  @override
  bool remembers(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) => _maker.remembers(
    _respellings.apply(text),
    voice: voice,
    speed: speed,
    steps: steps,
  );

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) => _maker.speak(
    _respellings.apply(text),
    voice: voice,
    speed: speed,
    steps: steps,
    take: take,
  );
}
