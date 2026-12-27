import '../english/accent.dart';
import '../speech_engine.dart' show SpeechVoice;

/// Which engine a model runs in.
enum SpeechModelKind { kokoro, supertonic, chatterbox }

/// One file of a model, checked against its size and SHA-256 after download.
class ModelFile {
  const ModelFile(
    this.path,
    this.bytes,
    this.sha256, {
    String? remotePath,
    this.source,
  }) : remotePath = remotePath ?? path,
       asset = null;

  /// A file that comes with the package, compressed, and is only unpacked.
  const ModelFile.bundled(this.path, this.bytes, this.sha256, this.asset)
    : remotePath = path,
      source = null;

  /// Where it is kept, under the model's directory.
  final String path;

  /// Where it is under [source].
  final String remotePath;

  /// The address it is downloaded from, where that isn't its model's.
  final String? source;

  /// Where it is among the package's assets, if it isn't downloaded.
  final String? asset;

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

  int get bytes => files.fold(0, (sum, file) => sum + file.bytes);

  /// Whether it reads sound symbols rather than plain text.
  bool get needsPronouncer => kind == SpeechModelKind.kokoro;

  static const all = [
    kokoro,
    kokoroHalf,
    kokoroCompressed,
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

  /// The full model with its weights stored at half precision: half the
  /// download, the same speed, and hardly a difference to hear. The published
  /// half precision file goes silent now and then when it is run as it is, so
  /// it only gives the weights here and the calculation comes with the
  /// package (tool/make_half_kokoro.py).
  static const kokoroHalf = SpeechModel._(
    id: 'kokoro-fp16',
    name: 'Kokoro, fp16',
    kind: SpeechModelKind.kokoro,
    directory: 'kokoro',
    mainFile: 'model_fp16_graph.onnx',
    source: _kokoroSource,
    licence: 'Apache 2.0',
    licenceUrl: 'https://huggingface.co/hexgrad/Kokoro-82M',
    voices: _kokoroVoices,
    files: [
      ModelFile(
        'model_fp16.onnx',
        163234740,
        'ba4527a874b42b21e35f468c10d326fdff3c7fc8cac1f85e9eb6c0dfc35c334a',
        remotePath: 'onnx/model_fp16.onnx',
      ),
      ModelFile.bundled(
        'model_fp16_graph.onnx',
        1264054,
        'df1b0252a54a2a35f13ab7073583ab1dd8bfebba8e0784896344927a3c1fa6ef',
        'packages/local_speech/assets/kokoro/model_fp16_graph.onnx.gz',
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
