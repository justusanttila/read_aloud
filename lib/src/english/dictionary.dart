import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import 'accent.dart';

/// How English words are pronounced in one accent, from Misaki: about 180,000
/// words in two lists, one checked by hand and one that isn't.
class EnglishDictionary {
  /// Values are the sound symbols, or a map of them by part of speech for
  /// words like "read" that sound different in different sentences.
  const EnglishDictionary(this._gold, this._silver);

  final Map<String, Object?> _gold;
  final Map<String, Object?> _silver;

  /// Reads the dictionary from the app's assets in [folder], off the UI
  /// thread. The package leaves its files to the apps that need them: they are
  /// in `example/assets/english`.
  static Future<EnglishDictionary> load({
    EnglishAccent accent = EnglishAccent.american,
    String folder = 'assets/english',
    AssetBundle? bundle,
  }) async {
    final assets = bundle ?? rootBundle;
    final files = [
      for (final name in ['gold', 'silver'])
        (await assets.load(
          '$folder/${accent.asset}_$name.json.gz',
        )).buffer.asUint8List(),
    ];
    return Isolate.run(() => EnglishDictionary.decode(files[0], files[1]));
  }

  factory EnglishDictionary.decode(List<int> gold, List<int> silver) {
    Map<String, Object?> read(List<int> bytes) =>
        (jsonDecode(utf8.decode(gzip.decode(bytes))) as Map)
            .cast<String, Object?>();
    return EnglishDictionary(read(gold), read(silver));
  }

  bool has(String word) => gold(word) != null || silver(word) != null;

  Object? gold(String word) => _find(_gold, word);

  Object? silver(String word) => _find(_silver, word);

  /// The sound of [word] if it is an everyday word written just like this and
  /// always sounds the same.
  String? plain(String word) {
    final sound = _gold[word];
    return sound is String ? sound : null;
  }

  /// A word at the start of a sentence is found by its small letters, and a
  /// name written small by its capital.
  static Object? _find(Map<String, Object?> words, String word) {
    final exact = words[word];
    if (exact != null || word.length < 2) return exact;
    final lower = word.toLowerCase();
    final capitalised = capitalise(lower);
    if (word == lower) return words[capitalised];
    return word == capitalised ? words[lower] : null;
  }

  static String capitalise(String word) =>
      word.substring(0, 1).toUpperCase() + word.substring(1);
}
