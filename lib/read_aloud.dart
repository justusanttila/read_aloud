/// Reads English text aloud, on the device or through a service.
///
/// Pick a [SpeechModel], download its files with a [ModelStore], open it as
/// a [SpeechEngine] and hand the engine to a [SpeechReader], which gives the
/// audio back one sentence at a time. An [OnlineSpeech] takes the engine's
/// place where a service makes the voice.
library;

export 'src/crowd.dart' show crowdLinesIn, CrowdLine, together;
export 'src/english/accent.dart';
export 'src/english/dictionary.dart' show EnglishDictionary;
export 'src/english/pronouncer.dart'
    show EnglishPronouncer, GuessedWord, Pronunciation, UnreadWord;
export 'src/english/readings.dart';
export 'src/english/sentences.dart' show TextSentence, splitSentences;
export 'src/english/word_guesser.dart' show WordGuesser;
export 'src/files/model_store.dart'
    show DownloadCancelled, DownloadProgress, ModelStore;
export 'src/files/speech_model.dart';
export 'src/online/audio_bytes.dart' show readRecording;
export 'src/online/online_model.dart';
export 'src/online/online_speech.dart';
export 'src/pocket/pocket_copier.dart'
    show RecordingTooShort, buildVoice, copyVoice, shortestToCopy;
export 'src/reader.dart';
export 'src/respellings.dart';
export 'src/speech_engine.dart';
export 'src/speech_memory.dart';
export 'src/speech_player.dart';
export 'src/wav.dart' show wavBytes;
