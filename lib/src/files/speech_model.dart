import '../english/accent.dart';
import '../speech_engine.dart' show SpeechVoice;

/// Which engine a model runs in.
enum SpeechModelKind { kokoro, supertonic, chatterbox, phonon, pocket }

/// One file of a model, checked against its size and SHA-256 after download.
class ModelFile {
  const ModelFile(
    this.path,
    this.bytes,
    this.sha256, {
    String? remotePath,
    this.source,
  }) : remotePath = remotePath ?? path;

  /// Where it is kept, under the model's directory.
  final String path;

  /// Where it is under [source].
  final String remotePath;

  /// The address it is downloaded from, where that isn't its model's.
  final String? source;

  final int bytes;
  final String sha256;
}

/// A voice model that can be downloaded and opened.
class SpeechModel {
  const SpeechModel._({
    required this.id,
    required this.name,
    required this.kind,
    required this.directory,
    required this.mainFile,
    required this.source,
    required this.licence,
    required this.licenceUrl,
    required this.voices,
    required this.files,
    this.usualSteps,
    this.hasSpeed = true,
    this.slowest = 0.5,
    this.fastest = 2,
    this.joinsSyllables = true,
    this.copier,
  });

  /// Stable, so apps can save which model was chosen.
  final String id;
  final String name;
  final SpeechModelKind kind;

  /// Models with the same directory share the files they have in common.
  final String directory;

  /// The file that tells this model from others in the same [directory].
  final String mainFile;

  /// The address the files are downloaded from, at one fixed revision, so a
  /// later upload there can't change what an app gets.
  final String source;
  final String licence;
  final String licenceUrl;

  /// The first is the default.
  final List<SpeechVoice> voices;
  final List<ModelFile> files;

  /// How many times it refines the sound unless told otherwise. More takes
  /// longer and sounds cleaner. Null for a model that makes it in one go.
  final int? usualSteps;

  /// Whether the voice can be made faster or slower.
  final bool hasSpeed;

  /// The speeds between which it changes pace. Beyond them it stays at the
  /// nearest.
  final double slowest;
  final double fastest;

  /// Whether a word that is written out for it as it sounds is read best with
  /// the syllables in one, as "ohmooee". Otherwise it is given "oh-moo-ee"
  /// (see `Respellings`).
  final bool joinsSyllables;

  /// The network that hears a voice in a recording, for a model that can copy
  /// one (see `copyVoice`). It isn't among the [files], as only that needs it:
  /// `ModelStore.downloadCopier` gets it.
  final ModelFile? copier;

  /// Whether it can read in the voice of a recording.
  bool get copiesVoices => copier != null;

  int get bytes => files.fold(0, (sum, file) => sum + file.bytes);

  /// Whether it reads sound symbols rather than plain text.
  bool get needsPronouncer => kind == SpeechModelKind.kokoro;

  static const all = [
    kokoro,
    kokoroCompressed,
    phonon,
    phononCompressed,
    pocket,
    supertonic3,
    chatterboxTurbo,
  ];

  static const kokoro = SpeechModel._(
    id: 'kokoro',
    name: 'Kokoro',
    kind: SpeechModelKind.kokoro,
    directory: 'kokoro',
    mainFile: 'model.onnx',
    source: _kokoroSource,
    licence: 'Apache 2.0',
    licenceUrl: 'https://huggingface.co/hexgrad/Kokoro-82M',
    voices: _kokoroVoices,
    files: [
      ModelFile(
        'model.onnx',
        325532232,
        '8fbea51ea711f2af382e88c833d9e288c6dc82ce5e98421ea61c058ce21a34cb',
        remotePath: 'onnx/model.onnx',
      ),
      ..._kokoroVoiceFiles,
    ],
  );

  /// Smaller to download and lighter on memory, not always faster.
  static const kokoroCompressed = SpeechModel._(
    id: 'kokoro-compressed',
    name: 'Kokoro, compressed',
    kind: SpeechModelKind.kokoro,
    directory: 'kokoro',
    mainFile: 'model_quantized.onnx',
    source: _kokoroSource,
    licence: 'Apache 2.0',
    licenceUrl: 'https://huggingface.co/hexgrad/Kokoro-82M',
    voices: _kokoroVoices,
    files: [
      ModelFile(
        'model_quantized.onnx',
        92361116,
        'fbae9257e1e05ffc727e951ef9b9c98418e6d79f1c9b6b13bd59f5c9028a1478',
        remotePath: 'onnx/model_quantized.onnx',
      ),
      ..._kokoroVoiceFiles,
    ],
  );

  /// Its licence travels with the files: an app that offers this model has
  /// to pass the licence and its use restrictions on to its users.
  static const supertonic3 = SpeechModel._(
    id: 'supertonic-3',
    name: 'Supertonic 3',
    kind: SpeechModelKind.supertonic,
    directory: 'supertonic-3',
    mainFile: 'onnx/vector_estimator.onnx',
    usualSteps: 5,
    source:
        'https://huggingface.co/Supertone/supertonic-3/resolve/'
        '3cadd1ee6394adea1bd021217a0e650ede09a323',
    licence: 'OpenRAIL-M',
    licenceUrl:
        'https://huggingface.co/Supertone/supertonic-3/blob/main/LICENSE',
    // Described as in Supertone's own guide to its voices, in fewer words.
    voices: [
      SpeechVoice(
        'F1',
        'F1, female',
        description: 'Calm and steady, slightly low.',
      ),
      SpeechVoice(
        'F2',
        'F2, female',
        description: 'Bright and cheerful; playful and youthful.',
      ),
      SpeechVoice(
        'F3',
        'F3, female',
        description: 'Clear and professional, like an announcer.',
      ),
      SpeechVoice(
        'F4',
        'F4, female',
        description: 'Crisp and confident, with expressive delivery.',
      ),
      SpeechVoice(
        'F5',
        'F5, female',
        description: 'Kind and gentle; soft-spoken and soothing.',
      ),
      SpeechVoice(
        'M1',
        'M1, male',
        description: 'Lively and upbeat, with a clear, confident tone.',
      ),
      SpeechVoice(
        'M2',
        'M2, male',
        description: 'Deep and robust; calm, composed and serious.',
      ),
      SpeechVoice(
        'M3',
        'M3, male',
        description: 'Polished and authoritative, like a presenter.',
      ),
      SpeechVoice(
        'M4',
        'M4, male',
        description: 'Soft, gentle and friendly, with a youthful tone.',
      ),
      SpeechVoice(
        'M5',
        'M5, male',
        description: 'Warm, soft-spoken and soothing, like a storyteller.',
      ),
    ],
    files: [
      ModelFile(
        'LICENSE',
        15007,
        '0d944a9110fed9a9602d60e0423a272903e7bd21ab060490774efc77c2275e9f',
      ),
      ModelFile(
        'onnx/duration_predictor.onnx',
        3700147,
        'c3eb91414d5ff8a7a239b7fe9e34e7e2bf8a8140d8375ffb14718b1c639325db',
      ),
      ModelFile(
        'onnx/text_encoder.onnx',
        36416150,
        'c7befd5ea8c3119769e8a6c1486c4edc6a3bc8365c67621c881bbb774b9902ff',
      ),
      ModelFile(
        'onnx/vector_estimator.onnx',
        256534781,
        '883ac868ea0275ef0e991524dc64f16b3c0376efd7c320af6b53f5b780d7c61c',
      ),
      ModelFile(
        'onnx/vocoder.onnx',
        101424195,
        '085de76dd8e8d5836d6ca66826601f615939218f90e519f70ee8a36ed2a4c4ba',
      ),
      ModelFile(
        'onnx/tts.json',
        8253,
        '42078d3aef1cd43ab43021f3c54f47d2d75ceb4e75f627f118890128b06a0d09',
      ),
      ModelFile(
        'onnx/unicode_indexer.json',
        277676,
        '9bf7346e43883a81f8645c81224f786d43c5b57f3641f6e7671a7d6c493cb24f',
      ),
      ModelFile(
        'voice_styles/F1.json',
        292046,
        'bbdec6ee00231c2c742ad05483df5334cab3b52fda3ba38e6a07059c4563dbc2',
      ),
      ModelFile(
        'voice_styles/F2.json',
        292423,
        '7c722c6a72707b1a77f035d67f0d1351ba187738e06f7683e8c72b1df3477fc6',
      ),
      ModelFile(
        'voice_styles/F3.json',
        290794,
        '12f6ef2573baa2defa1128069cb59f203e3ab67c92af77b42df8a0e3a2f7c6ab',
      ),
      ModelFile(
        'voice_styles/F4.json',
        291808,
        'c2fa764c1225a76dfc3e2c73e8aa4f70d9ee48793860eb34c295fff01c2e032b',
      ),
      ModelFile(
        'voice_styles/F5.json',
        291479,
        '45966e73316415626cf41a7d1c6f3b4c70dbc1ba2bee5c1978ef0ce33244fc8d',
      ),
      ModelFile(
        'voice_styles/M1.json',
        291748,
        'e35604687f5d23694b8e91593a93eec0e4eca6c0b02bb8ed69139ab2ea6b0a5b',
      ),
      ModelFile(
        'voice_styles/M2.json',
        292055,
        'b76cbf62bac707c710cf0ae5aba5e31eea1a6339a9734bfae33ab98499534a50',
      ),
      ModelFile(
        'voice_styles/M3.json',
        290198,
        'ea1ac35ccb91b0d7ecad533a2fbd0eec10c91513d8951e3b25fbba99954e159b',
      ),
      ModelFile(
        'voice_styles/M4.json',
        291522,
        'ca8eefad4fcd989c9379032ff3e50738adc547eeb5e221b82593a6d7b3bac303',
      ),
      ModelFile(
        'voice_styles/M5.json',
        291469,
        'dd22b92740314321f8ae11c5e87f8dd60d060f15dd3a632b5adf77f471f77af2',
      ),
    ],
  );

  /// The 4-bit version. It reads in the voice of a recording; the one here
  /// comes from its makers.
  static const chatterboxTurbo = SpeechModel._(
    id: 'chatterbox-turbo-q4',
    name: 'Chatterbox Turbo',
    kind: SpeechModelKind.chatterbox,
    directory: 'chatterbox-turbo',
    mainFile: 'onnx/language_model_q4.onnx',
    hasSpeed: false,
    source:
        'https://huggingface.co/ResembleAI/chatterbox-turbo-ONNX/resolve/'
        'd21799bd0354adb85e348b8a0442a8405110a2cf',
    licence: 'MIT',
    licenceUrl: 'https://huggingface.co/ResembleAI/chatterbox-turbo-ONNX',
    voices: [
      SpeechVoice(
        'default',
        'Default',
        description: 'Low and bright, with a lot of expression.',
      ),
    ],
    files: [
      ModelFile(
        'onnx/embed_tokens_q4.onnx',
        2844,
        'fd6ba1d22902e8f539d3dd6d7c1c44b98ebb4c84ebbb5e47fcb826ddcf667561',
      ),
      ModelFile(
        'onnx/embed_tokens_q4.onnx_data',
        37286384,
        'f54a51e234b509b64c3a03bb79e1149fba7e2eba6c2d9c222f18883379e1f5d8',
      ),
      ModelFile(
        'onnx/language_model_q4.onnx',
        274572,
        'b39d03d3f8b943b9e60c6fce3fb41191dbc1df4589f913291db1e214eef669b1',
      ),
      ModelFile(
        'onnx/language_model_q4.onnx_data',
        204456572,
        '2c029dc0acf48752473d8c74c72b5ceaaad76b9886fe106eaf2022142d5b5d5e',
      ),
      ModelFile(
        'onnx/conditional_decoder_q4.onnx',
        2179022,
        'dccb7a6cea3472dc7f7d070eeb70ade18e6327fb4ec61a3d62cf211bfed90ea2',
      ),
      ModelFile(
        'onnx/conditional_decoder_q4.onnx_data',
        246397384,
        'b5c5317e0b79a1a19dd3d5e2b2091ea06b15716716ab801a54eaeb906c6971ec',
      ),
      ModelFile(
        'onnx/speech_encoder_q4.onnx',
        1200346,
        '37956c20b67bed85a0da4bc83509d67b5969a1b257d1c546516a5236a17ad71e',
      ),
      ModelFile(
        'onnx/speech_encoder_q4.onnx_data',
        229560112,
        '58956db217c6443e49c91bdd54d7cf76b4a243f225c748b7bf746459fc27bc7d',
      ),
      ModelFile(
        'tokenizer.json',
        3562272,
        '3f04e34bea22f9144d1a19151154095bc9ce0430bf421304f5797e716288a906',
      ),
      ModelFile(
        'voices/default.wav',
        714320,
        '3ebc531cdaba358a327099c1c4f0448026719957bcf4d8e9868767f227e02f4e',
        remotePath: 'default_voice.wav',
        source:
            'https://huggingface.co/onnx-community/chatterbox-ONNX/resolve/'
            '3cab09af388d3f02bba43443fce88c1f4525ac43',
      ),
    ],
  );

  /// The smaller English model, the only one of Phonon's that may be used in
  /// an app that earns money.
  static const phonon = SpeechModel._(
    id: 'phonon',
    name: 'Phonon',
    kind: SpeechModelKind.phonon,
    directory: 'phonon',
    mainFile: 'onnx/flow_lm_main.onnx',
    slowest: 0.78,
    fastest: 1.25,
    source: _phononSource,
    licence: 'Apache 2.0',
    licenceUrl: 'https://huggingface.co/gradium/phonon-31m-en',
    voices: _phononVoices,
    files: [
      ModelFile(
        'onnx/flow_lm_main.onnx',
        75640448,
        '9bca8eb396488324085d73e828d82efed87b3ae0b5eb8e3467abe043a7f02ddc',
      ),
      ModelFile(
        'onnx/flow_lm_flow.onnx',
        38344551,
        'b1ba8f822c286fa437091f38ed7209b8920e23590f37d9de5e0cb415e92dfbd3',
      ),
      ..._phononSharedFiles,
    ],
  );

  /// Smaller to download, and faster on some processors.
  static const phononCompressed = SpeechModel._(
    id: 'phonon-compressed',
    name: 'Phonon, compressed',
    kind: SpeechModelKind.phonon,
    directory: 'phonon',
    mainFile: 'onnx/flow_lm_main_quantized.onnx',
    slowest: 0.78,
    fastest: 1.25,
    source: _phononSource,
    licence: 'Apache 2.0',
    licenceUrl: 'https://huggingface.co/gradium/phonon-31m-en',
    voices: _phononVoices,
    files: [
      ModelFile(
        'onnx/flow_lm_main_quantized.onnx',
        21379520,
        '01c9bacead89ee18991ef883fc6d41d64d47da004cc61e5fb60d1017f166863c',
      ),
      ModelFile(
        'onnx/flow_lm_flow_quantized.onnx',
        11076003,
        '0b48afdbebfe9ed51ef6ed2b581525927f26205510f0d98b098ece6683519ee0',
      ),
      ..._phononSharedFiles,
    ],
  );

  /// It may be used in apps that are sold, if they name Kyutai.
  static const pocket = SpeechModel._(
    id: 'pocket',
    name: 'Pocket TTS',
    kind: SpeechModelKind.pocket,
    directory: 'pocket',
    mainFile: 'onnx/flow_lm_main_int8.onnx',
    hasSpeed: false,
    joinsSyllables: false,
    source: _pocketSource,
    licence: 'CC BY 4.0',
    licenceUrl: 'https://huggingface.co/kyutai/pocket-tts',
    voices: _pocketVoices,
    copier: ModelFile(
      'onnx/mimi_encoder.onnx',
      39768446,
      '853e2ca623b8782d94c3745ec6133bfdff7ce33d9b11128bd29ea03f28d76e3d',
      remotePath: 'mimi_encoder.onnx',
      source: _pocketCopierSource,
    ),
    files: [
      ModelFile(
        'onnx/text_conditioner.onnx',
        16388343,
        '3406d572f8976c3d5e631582a09d1020070e8b1ed946ea88f8522c8ccd7e455a',
        remotePath: 'text_conditioner.onnx',
      ),
      ModelFile(
        'onnx/flow_lm_main_int8.onnx',
        76341079,
        '7ff11f5d6d9910ad55d7f0db3a1e059207b73b70158a80472e69ae95b176b33f',
        remotePath: 'flow_lm_main_int8.onnx',
      ),
      ModelFile(
        'onnx/flow_lm_flow.onnx',
        39097094,
        'a689a0d10530719fe729db5ee2c01677a3b2fbecb9cc9d36b8e4aeab8b83f627',
        remotePath: 'flow_lm_flow.onnx',
      ),
      ModelFile(
        'onnx/mimi_decoder.onnx',
        41471925,
        'cac8c3e042ed4fbd9a719742fee44b1c735909945528e91c9f1f05d562dd57ec',
        remotePath: 'mimi_decoder.onnx',
      ),
      ModelFile(
        'tokenizer.json',
        245020,
        'f498428e1eafee50492f7be13dc9bfafcfc12e508cd0eb1b01c92ecd5d8c6687',
        source: _pocketMakersSource,
      ),
      ..._pocketVoiceFiles,
    ],
  );
}

const _kokoroSource =
    'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/'
    '1939ad2a8e416c0acfeecc08a694d14ef25f2231';

/// The American voices. British ones need a dictionary of their own.
/// The descriptions come from measuring each voice on the same passage: how
/// high it is, how much its pitch moves, how bright and how fast it is. High
/// and low are among voices of the same sex. The grades are from the makers'
/// VOICES.md and stand for how good and how plentiful the training speech was.
const _kokoroVoices = [
  SpeechVoice(
    'af_heart',
    'Heart, US female',
    description:
        'Fairly high, with some melody. The best of all by its makers’ own grades (A).',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_alloy',
    'Alloy, US female',
    description: 'Low and even. Makers’ grade C.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_aoede',
    'Aoede, US female',
    description: 'Mid-pitched and mellow, with some melody. Makers’ grade C+.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_bella',
    'Bella, US female',
    description:
        'Fairly high, mellow and even. Trained on many hours of speech; makers’ grade A-.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_jessica',
    'Jessica, US female',
    description: 'High, bright and quick. Makers’ grade D.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_kore',
    'Kore, US female',
    description: 'Low and mellow, with a lot of melody. Makers’ grade C+.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_nicole',
    'Nicole, US female',
    description: 'Slow and breathy, close to a whisper. Makers’ grade B-.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_nova',
    'Nova, US female',
    description: 'Low and mellow. Makers’ grade C.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_river',
    'River, US female',
    description:
        'Mid-pitched, bright and even, a little quick. Makers’ grade D.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_sarah',
    'Sarah, US female',
    description:
        'Fairly high and bright, with a lot of melody. Makers’ grade C+.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'af_sky',
    'Sky, US female',
    description:
        'Low and soft, with some melody. Made from only minutes of speech; makers’ grade C-.',
    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_adam',
    'Adam, US male',
    description:
        'Mid-pitched and slightly rough. The lowest of all by its makers’ grades (F+).',
    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_echo',
    'Echo, US male',
    description: 'Low, with some melody. Makers’ grade D.',
    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_eric',
    'Eric, US male',
    description: 'High for a man, clear and quick. Makers’ grade D.',
    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_fenrir',
    'Fenrir, US male',
    description: 'Mid-pitched and very lively. Makers’ grade C+.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_liam',
    'Liam, US male',
    description: 'Mid-pitched, bright, quick and lively. Makers’ grade D.',
    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_michael',
    'Michael, US male',
    description: 'Mid-pitched and bright, at a calm pace. Makers’ grade C+.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_onyx',
    'Onyx, US male',
    description: 'Very deep, soft and even. Makers’ grade D.',
    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_puck',
    'Puck, US male',
    description: 'Low and lively. Makers’ grade C+.',
    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'am_santa',
    'Santa, US male',
    description:
        'High for a man, rough and the liveliest of all: a character voice. Makers’ grade D-.',

    accent: EnglishAccent.american,
  ),
  SpeechVoice(
    'bf_emma',
    'Emma, UK female',
    description:
        'Mid-pitched, bright and even. The best British voice by its makers’ grades (B-).',
    accent: EnglishAccent.british,
  ),
  SpeechVoice(
    'bf_alice',
    'Alice, UK female',
    description: 'The highest of all, and lively. Makers’ grade D.',

    accent: EnglishAccent.british,
  ),
  SpeechVoice(
    'bf_isabella',
    'Isabella, UK female',
    description: 'High and even. Makers’ grade C.',

    accent: EnglishAccent.british,
  ),
  SpeechVoice(
    'bf_lily',
    'Lily, UK female',
    description: 'Mid-pitched and lively. Makers’ grade D.',
    accent: EnglishAccent.british,
  ),
  SpeechVoice(
    'bm_george',
    'George, UK male',
    description: 'High for a man, clear and unhurried. Makers’ grade C.',

    accent: EnglishAccent.british,
  ),
  SpeechVoice(
    'bm_daniel',
    'Daniel, UK male',
    description: 'Mid-pitched, soft and even, a little quick. Makers’ grade D.',

    accent: EnglishAccent.british,
  ),
  SpeechVoice(
    'bm_fable',
    'Fable, UK male',
    description: 'Mid-pitched, very bright and lively. Makers’ grade C.',
    accent: EnglishAccent.british,
  ),
  SpeechVoice(
    'bm_lewis',
    'Lewis, UK male',
    description:
        'The deepest of all, slow and slightly rough. Makers’ grade D+.',
    accent: EnglishAccent.british,
  ),
];

const _kokoroVoiceFiles = [
  ModelFile(
    'voices/af_alloy.bin',
    522240,
    'c4a6b876047fd7fb472edf4ebd63cfac7c3b958a7cae7c106e8f038ca6308c45',
  ),
  ModelFile(
    'voices/af_aoede.bin',
    522240,
    '4a004c33430762e2461eedb2013fad808ef4ab3121f5300f554476caf58d8361',
  ),
  ModelFile(
    'voices/af_bella.bin',
    522240,
    'f69d836209b78eb8c66e75e3cda491e26ea838a3674257e9d4e5703cbaf55c8b',
  ),
  ModelFile(
    'voices/af_heart.bin',
    522240,
    'd583ccff3cdca2f7fae535cb998ac07e9fcb90f09737b9a41fa2734ec44a8f0b',
  ),
  ModelFile(
    'voices/af_jessica.bin',
    522240,
    'a240a5e3c15b43563d6e923bdca8ef5613a23471d9b77653694012435df23bd8',
  ),
  ModelFile(
    'voices/af_kore.bin',
    522240,
    '9be5221b6a941c04b561959b8ff0b06e809444dcc4ab7e75a7b23606f691819e',
  ),
  ModelFile(
    'voices/af_nicole.bin',
    522240,
    'cd2191ab31b914ed7b318416b0e4440fdf392ddad9106a060819aa600a64f59a',
  ),
  ModelFile(
    'voices/af_nova.bin',
    522240,
    '18778272caa0d0eebaea251c35fd635f038434f9eee5e691d02a174bd328414f',
  ),
  ModelFile(
    'voices/af_river.bin',
    522240,
    '00a2bcf82b1d86e8f19902ede58c65ccf6c0e43b44b7d74fad54e5d8933c9c30',
  ),
  ModelFile(
    'voices/af_sarah.bin',
    522240,
    '4409fbc125afabacc615d94db5398d847006a737b0247d6892b7a9a0007a2f0a',
  ),
  ModelFile(
    'voices/af_sky.bin',
    522240,
    '4435255c9744f3f31659e0d714ab7689bf65d9e77ec1cce060f083912614f0b9',
  ),
  ModelFile(
    'voices/am_adam.bin',
    522240,
    '162b035ed91cfc48b6046982184c645f72edcdd1b82843347f605d7bf7b15716',
  ),
  ModelFile(
    'voices/am_echo.bin',
    522240,
    '3968b92c3c4cd1c4416dbded36c13eaa388a90d5788d02a13e4d781f5f8cf3c3',
  ),
  ModelFile(
    'voices/am_eric.bin',
    522240,
    'e8b5be17edd1e3636901ce7598baafe2dc8dd8ff707a0c23bf9e461add7e2832',
  ),
  ModelFile(
    'voices/am_fenrir.bin',
    522240,
    'c27989f741f7ee34d273a39d8a595cc0837d35f5ced9a29b7cc162614616df43',
  ),
  ModelFile(
    'voices/am_liam.bin',
    522240,
    '52403be32fd047c6a44517cb0bcd6b134f2a18baa73e70ef41651e0eab921ade',
  ),
  ModelFile(
    'voices/am_michael.bin',
    522240,
    '1d1f21dd8da39c30705cd4c75d039d265e9bc4a2a93ed09bc9e1b1225eb95ba1',
  ),
  ModelFile(
    'voices/am_onyx.bin',
    522240,
    'da5d135b424164916d75a68ffb4c2abce3d7d5ccc82dd1ee6cf447ce286145e6',
  ),
  ModelFile(
    'voices/am_puck.bin',
    522240,
    'fcf73c989033e9233e0b98713eca600c8c74dcc1614b37009d5450ff4a2274a0',
  ),
  ModelFile(
    'voices/am_santa.bin',
    522240,
    '61150cf726ab6c5ed7a99f90a304f91f5a72c00c592e89ec94e5df11c319227a',
  ),
  ModelFile(
    'voices/bf_alice.bin',
    522240,
    '08afa6ba24da61ea5e8efa139e5aadc938d83f0a6da5a900adaf763ac1da5573',
  ),
  ModelFile(
    'voices/bf_emma.bin',
    522240,
    '669fe0647f9dd04fcab92f1439a40eeb4c8b4ab1f82e4996fe3d918ce4a63b73',
  ),
  ModelFile(
    'voices/bf_isabella.bin',
    522240,
    '3754352c4aaa46d17f27654ab7518d65b62ad6163a0f55a5f4330c2da2c4e94f',
  ),
  ModelFile(
    'voices/bf_lily.bin',
    522240,
    '5e0ee32ebe64a467124976b14e69590746f1c4ce41a12b587a50c862edfea335',
  ),
  ModelFile(
    'voices/bm_daniel.bin',
    522240,
    '6b3194bbceffb746733cbc22c8f593dd44e401a71d53895a2dca891bc595a1e8',
  ),
  ModelFile(
    'voices/bm_fable.bin',
    522240,
    'f889083196807b4adb15e9204252165f503b8d33d3982e681c52443c49d798f1',
  ),
  ModelFile(
    'voices/bm_george.bin',
    522240,
    'c4b235a4c1f2cd3b939fed08b899ce9385638b763f7b73a59616c4fc9bd6c9bc',
  ),
  ModelFile(
    'voices/bm_lewis.bin',
    522240,
    'b8f671cef828c30e66fdf0b0756a76bba58f6bb3398cbbf27058642acbcedb97',
  ),
];

const _phononSource =
    'https://huggingface.co/ai-ecoverse/phonon-31m-en-ONNX/resolve/'
    '1305012835866c6c0c0ccc518f40f17610b8222f';

/// The makers' own files, for the voices that the converted model lacks.
const _phononVoiceSource =
    'https://huggingface.co/gradium/phonon-voices/resolve/'
    '48cc4f312168a83651a71485b58640f09ad4bc36/voices';

const _phononSharedFiles = [
  ModelFile(
    'onnx/text_conditioner.onnx',
    8462330,
    '212cc38fc81c42b3e770ea739a0ff6391b20a6a7b864ce16d0a1b4f0ecca9858',
  ),
  ModelFile(
    'onnx/mimi_decoder.onnx',
    41277021,
    '0f14b6a05174e91f36e865053c32f8782cd7e6c75cb15a572707e3439c30a558',
  ),
  ModelFile(
    'tokenizer.json',
    277967,
    '691a00068fa7b989f2f3e5ae5daa2d1a5bb319f2d5360deafcfb19a8bb6e7936',
  ),
  ..._phononVoiceFiles,
];

/// Described as by their makers, in fewer words.
const _phononVoices = [
  SpeechVoice(
    'freya',
    'Freya, UK female',
    description:
        'A young British voice, glossy and confident with fast, girly chatter and bubbly sparkle.',
  ),
  SpeechVoice(
    'zoey',
    'Zoey, US female',
    description:
        'Playful, upbeat and Gen Z energy voice with a standard American accent.',
  ),
  SpeechVoice(
    'juniper',
    'Juniper, US female',
    description:
        'Cheerful presence with real resonance under it, personable when the copy turns intimate and decisive on the final line.',
  ),
  SpeechVoice(
    'everly',
    'Everly, US female',
    description:
        'Rounded, soft-edged tone with gentle lift at the end of phrases and an easy, relaxed delivery.',
  ),
  SpeechVoice(
    'harper',
    'Harper, US female',
    description:
        'Modern, confident and friendly voice with a standard American accent.',
  ),
  SpeechVoice(
    'hadley',
    'Hadley, US female',
    description:
        'Settled, even-toned and genuinely kind, with crisp consonants that hold up over a handset.',
  ),
  SpeechVoice(
    'delia',
    'Delia, US female',
    description:
        'Low, grounded and quick to the point, with a sincerity that keeps an apology honest.',
  ),
  SpeechVoice(
    'easton',
    'Easton, US male',
    description:
        'Punchy and close in, with crisp consonant attack that cuts through a music bed and pitch that lifts across each line.',
  ),
  SpeechVoice(
    'micah',
    'Micah, US male',
    description:
        'Buoyant and high in energy, with a playful lift at the ends of phrases and clean attack that survives a loud mix.',
  ),
  SpeechVoice(
    'trevor',
    'Trevor, US male',
    description:
        'Buoyant energy over a resonant mid-low core, phrases landing softly and consonants cutting through a handset.',
  ),
  SpeechVoice(
    'russell',
    'Russell, US male',
    description:
        'A high-energy American adult voice that pushes and encourages with the intensity of someone who genuinely believes in you.',
  ),
  SpeechVoice(
    'preston',
    'Preston, US male',
    description:
        'Trim, focused delivery with clean edges on every consonant and a steady, low-set core that carries through phone bandwidth.',
  ),
  SpeechVoice(
    'miles',
    'Miles, US male',
    description:
        'Resonant and decisive, with genuine dynamic range, dropping right down for one clause then driving back up.',
  ),
  SpeechVoice(
    'sterling',
    'Sterling, US male',
    description:
        'A warm energetic American adult voice with theatrical flair that makes every sentence feel like the start of something big.',
  ),
  SpeechVoice(
    'marlowe',
    'Marlowe, US female',
    description:
        'A bubbly, warm young American voice full of girly charm and a laugh under every word.',
  ),
  SpeechVoice(
    'brooklyn',
    'Brooklyn, US female',
    description:
        'A warm, effusive young American voice with girly charm and contagious laughter, greeting customers and making everyone feel at home.',
  ),
  SpeechVoice(
    'maeve',
    'Maeve, UK female',
    description:
        'A sparky, attentive British English adult voice that gets to the point with a smile.',
  ),
  SpeechVoice(
    'pippa',
    'Pippa, UK female',
    description:
        'A confident, upbeat British English adult voice with infectious energy.',
  ),
  SpeechVoice(
    'elodie-rose',
    'Elodie-Rose, UK female',
    description:
        'A young British voice with sharp, enthusiastic energy and crisp articulation, sparky and to the point for customer support and care.',
  ),
  SpeechVoice(
    'imogen',
    'Imogen, UK female',
    description:
        'A bubbly, friendly British English adult voice that puts callers instantly at ease.',
  ),
  SpeechVoice(
    'lottie',
    'Lottie, UK female',
    description:
        'Sparky and to the point, high forward energy with clean edges on the consonants and the range to drop low for one line then climb back.',
  ),
  SpeechVoice(
    'alfie',
    'Alfie, UK male',
    description:
        'Punchy and forward, with crisp consonant attack and a pitch that lifts across a line, sitting high over a music bed.',
  ),
  SpeechVoice(
    'hugh',
    'Hugh, UK male',
    description:
        'Soft and close, airy in texture, with lively pitch movement and an attentive, sincere delivery.',
  ),
  SpeechVoice(
    'edwin',
    'Edwin, UK male',
    description:
        'Efficient and firm, sincere in attention, with tidy articulation that holds up at phone bandwidth.',
  ),
  SpeechVoice(
    'spencer',
    'Spencer, UK male',
    description:
        'Light and airy, sitting a touch higher, with crisp consonants and a slow, patient delivery.',
  ),
  SpeechVoice(
    'toby',
    'Toby, UK male',
    description:
        'A sparky, attentive British English adult voice that gets to the point with a smile.',
  ),
  SpeechVoice(
    'teddy',
    'Teddy, UK male',
    description:
        'Sparky and close in, quick off the mark, with firm consonants and the range to drop right down for a clause then come back up.',
  ),
  SpeechVoice(
    'bryony',
    'Bryony, UK female',
    description:
        'Full, rich mid-range tones, softly relaxed and spoken close to the mic, moving briskly with light pitch play.',
  ),
  SpeechVoice(
    'reuben',
    'Reuben, UK male',
    description:
        'A confident, upbeat British English adult voice with infectious energy.',
  ),
  SpeechVoice(
    'tilly',
    'Tilly, UK female',
    description:
        'A bright, welcoming British English adult voice with the warmth of a great receptionist.',
  ),
  SpeechVoice(
    'captain-silas-blackwater',
    'Captain Silas Blackwater, character',
    description:
        'An old pirate captain from the West Country: deep, gravelly and booming, roguish and hearty.',
  ),
  SpeechVoice(
    'morwenna-of-the-deep',
    'Morwenna of the Deep, character',
    description:
        'A sultry woman, low and husky, close to the microphone and almost whispered; slow and teasing.',
  ),
  SpeechVoice(
    'old-mortlake',
    'Old Mortlake, character',
    description:
        'An elderly gravedigger: low, raspy and half whispered, melancholic, with heavy pauses.',
  ),
  SpeechVoice(
    'azgorath',
    'Azgorath, character',
    description:
        'An enormous ancient demon: impossibly deep and rasping, calm, slow and amused.',
  ),
  SpeechVoice(
    'fennick-the-young-elf',
    'Fennick the Young Elf, character',
    description:
        'A kind-hearted elf boy of about ten: warm, soft, earnest and a little breathless.',
  ),
  SpeechVoice(
    'the-thing-under-the-stairs',
    'The Thing Under the Stairs, character',
    description:
        'A lurking monster: gravelly, breathy and very low, a quiet growl with a slow sneer.',
  ),
  SpeechVoice(
    'vyrmathrax-the-ancient',
    'Vyrmathrax the Ancient, character',
    description:
        'An ancient dragon: very low and resonant, slow, with long pauses, dry and unimpressed.',
  ),
  SpeechVoice(
    'grub-the-ogre',
    'Grub the Ogre, character',
    description:
        'A big, good-natured ogre: gruff and rumbling, slow and lumbering, with warm humour.',
  ),
  SpeechVoice(
    'master-aldric',
    'Master Aldric, character',
    description:
        'A wise old British wizard: rich, warm and kindly, with weighted pauses before the words that matter.',
  ),
  SpeechVoice(
    'the-snow-queen',
    'The Snow Queen, character',
    description:
        'A cold-hearted queen of ice: cool, poised and precise, unhurried and quietly commanding.',
  ),
  SpeechVoice(
    'sir-bramwell',
    'Sir Bramwell, character',
    description:
        'A brave but pompous English knight: booming, plummy and theatrical, with a wobble of nerves.',
  ),
  SpeechVoice(
    'fairy-godmother',
    'Fairy Godmother, character',
    description:
        'A kind older woman: low, warm and velvety, unhurried and soothing, with a soft chuckle.',
  ),
];

const _phononVoiceFiles = [
  ModelFile(
    'voices/freya.bin',
    256000,
    '9ce253bd032dcc1d3d2d3f62dd77102de6f119c4fed0e43e3a3c02dc22fb9527',
  ),
  ModelFile(
    'voices/zoey.bin',
    256000,
    '540dfd84b4432f729a0e69670a8a31e4aee23102aaa4413e1a227606fc320511',
  ),
  ModelFile(
    'voices/juniper.bin',
    256000,
    '765f3bcd8e05deff2e15273f22983ddd9574778f3b3a98d37352ab08deda44b1',
  ),
  ModelFile(
    'voices/everly.bin',
    256000,
    'a79ee3cb6f2df74c9bad553bc1374502e27c2fcccd937223c54c9f5b13ce8562',
  ),
  ModelFile(
    'voices/harper.bin',
    256000,
    '58f89de62cf3152369076a999cfc9abd4631e5895b6d37783b54796f47c05fcf',
  ),
  ModelFile(
    'voices/hadley.bin',
    256000,
    '8daca14dc84a887d7656e96ed7699b4965e14cecc51ec8932f7ce0216dba6bd1',
  ),
  ModelFile(
    'voices/delia.bin',
    256000,
    'a58d985166240ded4aaf37a4cbd9a7d54cc7abbaabc99d1aeec7c8c64dce6e83',
  ),
  ModelFile(
    'voices/easton.bin',
    256000,
    '1d6ec67cbd3a45b2bacf84ff7ddfb184fd9e8467c2204f2eac0f4975c354b66b',
  ),
  ModelFile(
    'voices/micah.bin',
    256000,
    '171982b53e35012f8da3a3c6e1d80d9c27b071d518f82a0b49d9bd008ad6b585',
  ),
  ModelFile(
    'voices/trevor.bin',
    256000,
    'a450fdee85078a82a9b696db7911ae0ee901f453b744d2b20c4b7b4e25253b19',
  ),
  ModelFile(
    'voices/russell.bin',
    256000,
    '4037ad8feb90e1bb31364499b2536ee65c5fa6e003ecc513691eff3fa432bbbd',
  ),
  ModelFile(
    'voices/preston.bin',
    256000,
    'ef71231f43264beba629d45367e72f7a654aa4bcf82affd582b6cb33ff66fbb5',
  ),
  ModelFile(
    'voices/miles.bin',
    256000,
    '5d5f3101074c51ce9767f8d06023c8b113176843c4b6d0f05adc2b2ace1c54b9',
  ),
  ModelFile(
    'voices/sterling.safetensors',
    256136,
    '0447c106505097813fd0101518973934e288341b187adbfb2d0bf9b4c9a0c02e',
    remotePath: '6MFfc37kq0sBjBjy.safetensors',
    source: _phononVoiceSource,
  ),
  ModelFile(
    'voices/marlowe.safetensors',
    256136,
    'f739e8c4c76ee7f92e7c94a82002748c8cd22e99582ac49f7b9b94cd63786e18',
    remotePath: 'Bla6SbVMczYnOhfK.safetensors',
    source: _phononVoiceSource,
  ),
  ModelFile(
    'voices/brooklyn.safetensors',
    256136,
    'b7bf782fc1bc8b4f6200becee34d2b40f97a11bdcea0d0385e0880a3d70fda8f',
    remotePath: 'D6COLz20Hw7uh3UK.safetensors',
    source: _phononVoiceSource,
  ),
  ModelFile(
    'voices/maeve.bin',
    256000,
    'f5581b59b128c069b6f65010478bc0f7cdcfdbca9c41da4c8ab1df186b0d9c81',
  ),
  ModelFile(
    'voices/pippa.bin',
    256000,
    '95cf70ec36888b5a761715ae6be81a9738a4faa28ddb1f741f18b587370f0486',
  ),
  ModelFile(
    'voices/elodie-rose.bin',
    256000,
    'b21530163c4dd3ebd65e5a0e05ff0681c44dfc03b3c17838ef4e7e0633116679',
  ),
  ModelFile(
    'voices/imogen.bin',
    256000,
    '9ae0b9b4f3d9bd80e068e735adac7e1e79fc6b2d879c2929b8e605a95afda191',
  ),
  ModelFile(
    'voices/lottie.bin',
    256000,
    '89ff57a0891ad2c92679d038b94a60e01062e715abffbef9899ddcedcfdc5f4c',
  ),
  ModelFile(
    'voices/alfie.bin',
    256000,
    '240858265813383707dd94a5ab3bcce66c3642bc7625042998f91e9b28cb385d',
  ),
  ModelFile(
    'voices/hugh.bin',
    256000,
    '73637da539f9c80907b06d9598a7f049e595602c25e865f644a9e59348f3a00c',
  ),
  ModelFile(
    'voices/edwin.bin',
    256000,
    '79e5309186a7d47bc786039acd00165b0828f7a7c3efa1af926edcb38c876804',
  ),
  ModelFile(
    'voices/spencer.bin',
    256000,
    'c45461c8bae39036d5e3cf70b05efa2e01078bb61a908e1df5fa6226179735e2',
  ),
  ModelFile(
    'voices/toby.bin',
    256000,
    '0ace384799cfafdf12d96e55684f101d4c7bc891d56991e00dfa9501fea3f972',
  ),
  ModelFile(
    'voices/teddy.bin',
    256000,
    'd65657590a92284fafbcf04265760d633bd746cd312f2d8d69fcb2c354a50c32',
  ),
  ModelFile(
    'voices/bryony.bin',
    256000,
    '6e8274a11440a307ddda3d1f6b16c6b7c5ecb5d14c3db2118215428958c3d273',
  ),
  ModelFile(
    'voices/reuben.safetensors',
    256136,
    'dc537478eaadc1a5257fcda2e3501ab81e14c111a5d95a5838f350db2afd0f1a',
    remotePath: 'CF0NgaMwHMMrHZn0.safetensors',
    source: _phononVoiceSource,
  ),
  ModelFile(
    'voices/tilly.safetensors',
    256136,
    '1825368996affd46d115dc77a8e3b0b07dbc375e86109f8e3db44897d842c079',
    remotePath: '4rdlkbxRv4m3UQTW.safetensors',
    source: _phononVoiceSource,
  ),
  ModelFile(
    'voices/captain-silas-blackwater.bin',
    256000,
    '9ff9c4a9a7af69d509c22711ce2a8113cd737ac5152e510369902d04999989d4',
  ),
  ModelFile(
    'voices/morwenna-of-the-deep.bin',
    256000,
    'b7a597a29a973c19acce9992a42a8756e6638d5b5520e7762b1987fcf7d6a3d7',
  ),
  ModelFile(
    'voices/old-mortlake.bin',
    256000,
    '3510e449a71f613294627d73c8be248c9eb27204ed2127bf0d0c1c634e2e5927',
  ),
  ModelFile(
    'voices/azgorath.bin',
    256000,
    'b80cdf3ad2746f386752bac32b418fde76fb4908af8dd170cab8a33f353cbc7e',
  ),
  ModelFile(
    'voices/fennick-the-young-elf.bin',
    256000,
    '9db5eaa9bf8f237c328de91f91d04dc17e732a4b433a88f4a42fee00929d087a',
  ),
  ModelFile(
    'voices/the-thing-under-the-stairs.bin',
    256000,
    'eb20c1302350a8681ab27246818081261855d3dec14e917ee56a309a27872b4e',
  ),
  ModelFile(
    'voices/vyrmathrax-the-ancient.bin',
    256000,
    '5a68d564c37c487e232a425065c79ffb714ac2ba32e56efdbeef0c6e4095e364',
  ),
  ModelFile(
    'voices/grub-the-ogre.bin',
    256000,
    '912767968d9fbe64ae3a2b726bc6a9cd2a61df26a95eda288c438803da59d220',
  ),
  ModelFile(
    'voices/master-aldric.bin',
    256000,
    '768d9e568addbe782186f660fc04f6857abe15dcdc68c05c418621cd0fe914de',
  ),
  ModelFile(
    'voices/the-snow-queen.bin',
    256000,
    '85e858af7b4af34bbf99d62657f61060ea6e9205ce69808a8a2a3c06bd6e5b7f',
  ),
  ModelFile(
    'voices/sir-bramwell.bin',
    256000,
    'c43dbc01176180aaf82224db1dd0af710c8c7e8d0e914c8d87e8f1581a9cca34',
  ),
  ModelFile(
    'voices/fairy-godmother.bin',
    256000,
    '1d02282f9dba3d0a3d9e0dcb53c767c5bdc09f7f54f2dc6dc17e513086a1a4f7',
  ),
];

const _pocketSource =
    'https://huggingface.co/theoracleguy/pocket-tts-onnx-v2/resolve/'
    '0c029662c84b23f8c61496528a9379884984670f/onnx/english_2026-10';

/// The makers' own files, which the converted model lacks.
const _pocketMakersSource =
    'https://huggingface.co/kyutai/pocket-tts-without-voice-cloning/resolve/'
    '0fc18535ef60b43603130f82832a2b6dbbe6b04b/languages/english';

/// The conversion above leaves out what hears a voice. This one is of the
/// April model, whose ear is the same but for a small difference in the last
/// step: a voice copied with it comes out as the makers' own file of it does.
const _pocketCopierSource =
    'https://huggingface.co/KevinAHM/pocket-tts-onnx/resolve/'
    '58a6d00cf13d239b6748cb0769f35c580a8f606c/onnx/english_2026-04';

/// Voices of Kokoro's that others had the model listen to.
const _pocketKokoroSource =
    'https://huggingface.co/lineofflight/pocket-tts-kokoro-voices/resolve/'
    'e430d39794bfb25f8f7ad099d3c9f594947ff00e/english_2026-10';

/// Two of the makers' English voices, Cosette and Jean, are left out: their
/// recordings may not be used commercially. The descriptions come from
/// measuring each voice on the same passage; the places are the speakers' own,
/// from the VCTK recordings.
const _pocketVoices = [
  SpeechVoice(
    'bill_boerst',
    'Bill Boerst',
    description: 'Low and steady, with some melody. An audiobook reader.',
  ),
  SpeechVoice(
    'caro_davy',
    'Caro Davy',
    description: 'Slow and mellow, with some melody. An audiobook reader.',
  ),
  SpeechVoice(
    'peter_yearsley',
    'Peter Yearsley',
    description: 'Low, with a lot of melody. An audiobook reader.',
  ),
  SpeechVoice(
    'stuart_bell',
    'Stuart Bell',
    description: 'Bright, with the most melody of all. An audiobook reader.',
  ),
  SpeechVoice(
    'alba',
    'Alba',
    description: 'Low, with a lot of melody. An actor.',
  ),
  SpeechVoice(
    'anna',
    'Anna, UK female',
    description: 'High and mellow, from the south of England.',
  ),
  SpeechVoice(
    'vera',
    'Vera, UK female',
    description: 'Mid-pitched and very even, from the south of England.',
  ),
  SpeechVoice(
    'fantine',
    'Fantine, UK female',
    description: 'High and mellow, from Manchester.',
  ),
  SpeechVoice(
    'eponine',
    'Eponine, UK female',
    description: 'Low and bright, from Edinburgh.',
  ),
  SpeechVoice(
    'azelma',
    'Azelma, Canadian female',
    description: 'High and even, from Toronto.',
  ),
  SpeechVoice(
    'eve',
    'Eve, US female',
    description: 'Mid-pitched, from New Jersey.',
  ),
  SpeechVoice(
    'mary',
    'Mary, US female',
    description: 'Mid-pitched and mellow, from Indiana.',
  ),
  SpeechVoice(
    'jane',
    'Jane, US female',
    description: 'High, from Pennsylvania.',
  ),
  SpeechVoice(
    'charles',
    'Charles, UK male',
    description: 'Very low, from Surrey.',
  ),
  SpeechVoice(
    'paul',
    'Paul, UK male',
    description: 'Slow and very even, from Nottingham.',
  ),
  SpeechVoice(
    'george',
    'George, US male',
    description: 'Quick, with some melody, from New England.',
  ),
  SpeechVoice(
    'michael',
    'Michael, US male',
    description: 'Low and even, from New Jersey.',
  ),
  SpeechVoice(
    'javert',
    'Javert',
    description: 'Very low, bright and slow. A donated voice.',
  ),
  SpeechVoice(
    'marius',
    'Marius',
    description: 'High, quick and lively. A donated voice.',
  ),
  SpeechVoice(
    'af_heart',
    'Heart, from Kokoro',
    description: 'Kokoro’s American Heart, as Pocket TTS copies it.',
  ),
  SpeechVoice(
    'af_nicole',
    'Nicole, from Kokoro',
    description:
        'Kokoro’s whispering American Nicole, as Pocket TTS copies it.',
  ),
  SpeechVoice(
    'bf_emma',
    'Emma, from Kokoro',
    description: 'Kokoro’s British Emma, as Pocket TTS copies it.',
  ),
  SpeechVoice(
    'bm_fable',
    'Fable, from Kokoro',
    description: 'Kokoro’s British Fable, as Pocket TTS copies it.',
  ),
];

const _pocketVoiceFiles = [
  ModelFile(
    'voices/bill_boerst.safetensors',
    6539064,
    'a4510681c5ca6ac978b9fee83fc8a0d6569f7627b380caab0c5d23c53e4c0607',
    remotePath: 'embeddings/bill_boerst.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/caro_davy.safetensors',
    5064504,
    '90309a130521328aa79f33b5ccc6008ba26163f621967455c0ed5c7b9e2854fd',
    remotePath: 'embeddings/caro_davy.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/peter_yearsley.safetensors',
    3639088,
    'f0eb3f23bb8e2ce5203a27ee4369ebeba07eda564cecebd84ccbdb4d9507cbca',
    remotePath: 'embeddings/peter_yearsley.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/stuart_bell.safetensors',
    5064504,
    '5f1131db588c711127179a65f9eaaeb23b1ff0f5d460352e066c447858abdeb8',
    remotePath: 'embeddings/stuart_bell.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/alba.safetensors',
    6244152,
    '5850f417028fb2bf6de31e5e395e56ee7a21ac0e52ef31aebd4a6a2847d72e9c',
    remotePath: 'embeddings/alba.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/anna.safetensors',
    7620408,
    '626a19a37e3cbf5cac1e6893748c3f0dd2081b26b1ce787ae0deb42cb1ddb7f6',
    remotePath: 'embeddings/anna.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/vera.safetensors',
    6686520,
    'fe136ebb9c88b65803e73ab8fc04fcc7faaa5aa790559bdab3d2382826eea44a',
    remotePath: 'embeddings/vera.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/fantine.safetensors',
    6440760,
    '2c3cde0d2324a9bf4d77dc28f9bfb9fe78e8e1f8c29a412f035fb4855b09fda3',
    remotePath: 'embeddings/fantine.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/eponine.safetensors',
    6932280,
    'ea923ff050147966af1c7ebd0978fd16f099ead813dfcd1fd2f927d709307f50',
    remotePath: 'embeddings/eponine.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/azelma.safetensors',
    7178040,
    '3073cbb90cd659fbfe15aa38449ddd4588c6d6c1a1de64fa36422bbb95f96b4e',
    remotePath: 'embeddings/azelma.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/eve.safetensors',
    6145848,
    '4444e6c2671a068ce385bba95fa6dd079e6432e51979ad1bfccd48d618363412',
    remotePath: 'embeddings/eve.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/mary.safetensors',
    5949240,
    'fc75f7c7cefa8c0b1957ac564037dfaac053dd067ceeffff27982f87314b5a35',
    remotePath: 'embeddings/mary.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/jane.safetensors',
    7325496,
    'f802b7b0ce91578dc5448e1cdf4827695e64a34cc6b2f95989dc335082522887',
    remotePath: 'embeddings/jane.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/charles.safetensors',
    6195000,
    '007c66f069aa3a564139974e5d4e1e1902ae95d91e76963bee64f4309a75cf8f',
    remotePath: 'embeddings/charles.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/paul.safetensors',
    6833976,
    '940ebd4c051aec0a9f7802f5ba36f3265be68029f5ae01c4b1322d50cfb4e03d',
    remotePath: 'embeddings/paul.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/george.safetensors',
    5900088,
    '566330f66e20f95efd4fbea1e399e26dd84cf8e3ab1606e0114604e473dbc9fd',
    remotePath: 'embeddings/george.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/michael.safetensors',
    7128888,
    '9f6538650ed3b664ab847d05244f51f04db22ce7ea00e2b285f51d91d6308ce0',
    remotePath: 'embeddings/michael.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/javert.safetensors',
    6145848,
    '2bfe465c053195e9650cbdee889de3c941971ced3f2c69f71ad3e91cde202948',
    remotePath: 'embeddings/javert.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/marius.safetensors',
    6244152,
    '05621a1fa88bfe110063dd6fd206d0262891e374a36a04edc309317e961f14c9',
    remotePath: 'embeddings/marius.safetensors',
    source: _pocketMakersSource,
  ),
  ModelFile(
    'voices/af_heart.safetensors',
    5211960,
    '9b7d5e371ff836a117aae9f2cf9e9291b1dcbdd6c778201fab04fe2d5889a7fd',
    remotePath: 'af_heart.safetensors',
    source: _pocketKokoroSource,
  ),
  ModelFile(
    'voices/af_nicole.safetensors',
    5359416,
    '6351a2b387e352e48254b9fe5fdb94d5254322f3221c168857abbfb6cff7a132',
    remotePath: 'af_nicole.safetensors',
    source: _pocketKokoroSource,
  ),
  ModelFile(
    'voices/bf_emma.safetensors',
    12240696,
    '43526b1969f4c3f53052b7b30c77bb644fc2e6908ba8fda016905587e27dc4ec',
    remotePath: 'bf_emma.safetensors',
    source: _pocketKokoroSource,
  ),
  ModelFile(
    'voices/bm_fable.safetensors',
    6047544,
    'd1251667686ed8f3ce1e3a27e59602e30b344697da15aa8ffcfb3bef28166e5c',
    remotePath: 'bm_fable.safetensors',
    source: _pocketKokoroSource,
  ),
];
