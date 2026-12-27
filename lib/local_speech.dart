/// Reads English text aloud on the device.
///
/// Pick a [SpeechModel], download its files with a [ModelStore], open it as
/// a [SpeechEngine] and hand the engine to a [SpeechReader], which gives the
/// audio back one sentence at a time.
library;

export 'src/english/accent.dart';
export 'src/english/dictionary.dart' show EnglishDictionary;
export 'src/english/pronouncer.dart'
    show
        EnglishPronouncer,
        GuessedWord,
        Pronunciation,
        UnreadReason,
        UnreadWord;
export 'src/english/sentences.dart' show TextSentence, splitSentences;
export 'src/english/word_guesser.dart' show WordGuesser;
export 'src/files/model_store.dart'
    show DownloadCancelled, DownloadProgress, ModelStore;
export 'src/files/speech_model.dart';
export 'src/reader.dart';
export 'src/speech_engine.dart';
export 'src/speech_player.dart';
export 'src/wav.dart' show wavBytes;
