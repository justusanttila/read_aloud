import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:read_aloud/read_aloud.dart';
import 'package:read_aloud/src/chatterbox/chatterbox_text.dart';
import 'package:read_aloud/src/chatterbox/sound_picker.dart';
import 'package:read_aloud/src/frames.dart' show resampled;
import 'package:read_aloud/src/phonon/phonon_text.dart';
import 'package:read_aloud/src/phonon/phonon_voice.dart';
import 'package:read_aloud/src/piece_tokenizer.dart';
import 'package:read_aloud/src/pocket/pocket_copier.dart' show soundToCopy;
import 'package:read_aloud/src/pocket/pocket_engine.dart';
import 'package:read_aloud/src/pocket/pocket_text.dart';
import 'package:read_aloud/src/runtime/neural_runtime.dart';
import 'package:read_aloud/src/supertonic/supertonic_text.dart';

class _Tensor implements Tensor {
  _Tensor(this.values, this.runtime) {
    runtime.held++;
  }

  final List<num> values;
  final _Runtime runtime;

  @override
  Future<Float32List> toFloats() async => Float32List.fromList([
    for (final value in values) value.toDouble(),
    // What the plugin gives can't be changed.
  ]).asUnmodifiableView();

  @override
  Future<List<int>> toIntegers() async => [
    for (final value in values) value.toInt(),
  ];

  @override
  Future<void> dispose() async => runtime.held--;
}

class _Runtime implements NeuralRuntime {
  int held = 0;
  final runs = <(String, Map<String, List<num>>)>[];

  /// What a model gives back, by its file name.
  final answers = <String, List<num>>{};

  /// The same for a model that has named outputs or answers to its inputs.
  final replies =
      <String, Map<String, List<num>> Function(Map<String, List<num>>)>{};

  @override
  Future<NeuralModel> open(String path, {int? threads}) async =>
      _Model(p.basename(path), this);

  @override
  Future<Tensor> floats(Float32List values, List<int> shape) async {
    expect(values.length, shape.fold(1, (a, b) => a * b));
    return _Tensor(values, this);
  }

  @override
  Future<Tensor> integers(Int64List values, List<int> shape) async {
    expect(values.length, shape.fold(1, (a, b) => a * b));
    return _Tensor(values, this);
  }

  @override
  Future<Tensor> flags(List<bool> values, List<int> shape) async =>
      _Tensor([for (final value in values) value ? 1 : 0], this);
}

class _Model implements NeuralModel {
  _Model(this.name, this.runtime);

  final String name;
  final _Runtime runtime;

  @override
  Future<Map<String, Tensor>> run(Map<String, Tensor> inputs) async {
    runtime.runs.add((
      name,
      inputs.map((key, value) => MapEntry(key, (value as _Tensor).values)),
    ));
    if (runtime.replies[name] case final reply?) {
      return reply(
        runtime.runs.last.$2,
      ).map((name, values) => MapEntry(name, _Tensor(values, runtime)));
    }
    return {
      'out': _Tensor(runtime.answers[name] ?? [0], runtime),
    };
  }

  @override
  Future<void> close() async {}
}

void main() {
  late Directory root;
  late _Runtime runtime;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('engines');
    runtime = _Runtime();
  });
  tearDown(() => root.delete(recursive: true));

  Future<void> write(String path, List<int> bytes) async {
    final file = File(p.join(root.path, path));
    await file.create(recursive: true);
    await file.writeAsBytes(bytes);
  }

  test('Kokoro gets the symbols and the voice for a text that long', () async {
    // Each row of the voice holds its own number.
    final voice = Float32List(510 * 256);
    for (var i = 0; i < voice.length; i++) {
      voice[i] = (i ~/ 256).toDouble();
    }
    await write('kokoro/voices/af_heart.bin', voice.buffer.asUint8List());
    runtime.answers['model.onnx'] = [0.1, 0.2];
    final engine = await SpeechEngine.open(
      SpeechModel.kokoro,
      ModelStore(root),
      pronouncers: const {
        EnglishAccent.american: EnglishPronouncer(
          EnglishDictionary({'cat': 'kˈæt'}, {}),
        ),
      },
      runtime: runtime,
    );

    final audio = await engine.speak('cat.', voice: 'af_heart', speed: 1.5);

    final (_, inputs) = runtime.runs.single;
    expect(inputs['input_ids'], [0, 53, 156, 72, 62, 4, 0]);
    expect(inputs['style'], everyElement(5));
    expect(inputs['speed'], [1.5]);
    expect(audio!.sampleRate, 24000);
    expect(audio.samples, hasLength(2));
    expect(runtime.held, 0, reason: 'everything is given back');

    expect(await engine.speak('Aldric!', voice: 'af_heart'), isNull);
    // Only an American pronouncer was given.
    await expectLater(
      engine.speak('cat.', voice: 'bf_emma'),
      throwsA(isA<StateError>()),
    );
  });

  test('Supertonic refines noise of the right length in five steps', () async {
    final characters = List.filled(65536, -1);
    for (var i = 32; i < 127; i++) {
      characters[i] = i;
    }
    await write(
      'supertonic-3/onnx/unicode_indexer.json',
      utf8.encode(jsonEncode(characters)),
    );
    await write(
      'supertonic-3/onnx/tts.json',
      utf8.encode(
        '{"ae": {"sample_rate": 100, "base_chunk_size": 5}, '
        '"ttl": {"chunk_compress_factor": 2, "latent_dim": 3}}',
      ),
    );
    await write(
      'supertonic-3/voice_styles/F1.json',
      utf8.encode(
        '{"style_ttl": {"data": [[[1, 2]]], "dims": [1, 1, 2]}, '
        '"style_dp": {"data": [[[3]]], "dims": [1, 1, 1]}}',
      ),
    );
    runtime.answers['duration_predictor.onnx'] = [2.1];
    runtime.answers['vocoder.onnx'] = List.filled(210, 0.5);
    final engine = await SpeechEngine.open(
      SpeechModel.supertonic3,
      ModelStore(root),
      runtime: runtime,
    );

    final audio = await engine.speak('Hi', voice: 'F1');

    expect(runtime.runs.first.$2['text_ids'], '<en>Hi.</en>'.codeUnits);
    final steps = [
      for (final (name, inputs) in runtime.runs)
        if (name == 'vector_estimator.onnx') inputs,
    ];
    expect(
      [for (final step in steps) step['current_step']!.single],
      [
        0, 1, 2, 3, 4, //
      ],
    );
    // 2.1 s at the makers' pace of 1.05 is 2 s, so 200 samples in 20 frames.
    expect(steps.first['noisy_latent'], hasLength(6 * 20));
    expect(audio!.samples.length, closeTo(200, 1));
    expect(runtime.held, 0, reason: 'everything is given back');

    runtime.runs.clear();
    await SpeechReader(engine).read('Hi', voice: 'F1', steps: 2).drain<void>();
    expect(
      [
        for (final (name, inputs) in runtime.runs)
          if (name == 'vector_estimator.onnx')
            (inputs['current_step']!.single, inputs['total_step']!.single),
      ],
      [(0, 2), (1, 2)],
      reason: 'fewer steps when asked',
    );
  });

  test('Supertonic gets tidy text without anything it takes as a command', () {
    expect(
      supertonicText('“Wait”—he said… <laugh> 😀 at [once]'),
      '<en>"Wait", he said... laugh at once.</en>',
    );
  });

  test(
    'Phonon goes on from the voice, frame after frame, to the end',
    () async {
      await write('phonon/tokenizer.json', utf8.encode(_phononTokenizer));
      await write(
        'phonon/voices/freya.bin',
        Float32List(2 * 512).buffer.asUint8List(),
      );
      runtime.replies['text_conditioner.onnx'] = (_) => {
        'inputs_embeds': [71],
        'bos_embeds': [72],
      };
      var step = 0;
      runtime.replies['flow_lm_main.onnx'] = (_) {
        step++;
        return {
          'hidden': [step],
          // The voice, the text, and then sure of the end at the third frame.
          'eos_logit': [step == 5 ? 5 : 0],
          for (var layer = 0; layer < 6; layer++)
            for (final part in ['key', 'value']) 'present.$layer.$part': [step],
        };
      };
      runtime.replies['flow_lm_flow.onnx'] = (inputs) => {
        'latent': List.filled(32, inputs['hidden']!.single),
        'next_embeds': [100 + inputs['hidden']!.single],
      };
      runtime.replies['mimi_decoder.onnx'] = (_) => {
        'audio': List.filled(1000, 0.5),
        'next_offset': [0],
      };
      final engine = await SpeechEngine.open(
        SpeechModel.phonon,
        ModelStore(root),
        runtime: runtime,
      );

      final audio = await engine.speak('hi', voice: 'freya', speed: 9);

      List<Map<String, List<num>>> runsOf(String name) => [
        for (final (run, inputs) in runtime.runs)
          if (run == name) inputs,
      ];
      final heard = runsOf('flow_lm_main.onnx');
      expect(
        [for (final inputs in heard.skip(1)) inputs['inputs_embeds']!.single],
        // A short text gets three frames after the end.
        [71, 72, 103, 104, 105, 106, 107],
      );
      expect(
        [
          for (final inputs in heard.skip(1))
            inputs['past_key_values.5.value']!.single,
        ],
        [1, 2, 3, 4, 5, 6, 7],
      );
      expect(runsOf('text_conditioner.onnx').single['input_ids'], [3, 4, 2]);
      final fastest = -1.2 * log(SpeechModel.phonon.fastest);
      expect(
        runsOf('flow_lm_flow.onnx').first['duration_delta']!.single,
        closeTo(fastest, 1e-6),
        reason: 'no faster than the model can say it',
      );
      expect(runsOf('mimi_decoder.onnx').single['latent'], hasLength(6 * 32));
      expect(audio!.samples.first, 0, reason: 'the click is faded out');
      expect(audio.samples.last, 0.5);

      runtime.runs.clear();
      await engine.speak('hi', voice: 'freya');
      expect(runsOf('flow_lm_main.onnx').first['past_key_values.0.key'], [
        1,
      ], reason: 'the voice is heard only once');
      expect(await engine.speak('“…”', voice: 'freya'), isNull);

      await engine.close();
      expect(runtime.held, 0, reason: 'everything is given back');
    },
  );

  test('Phonon takes a voice in as its makers publish it', () {
    // Two frames; the first of the 512 numbers is 1 and 2, the last 3 and 4.
    final header = utf8.encode(
      '{"speaker_wavs": {"dtype": "F32", "shape": [1, 512, 2], '
      '"data_offsets": [0, 4096]}}',
    );
    final values = Float32List(1024)
      ..setAll(0, [1, 2])
      ..setAll(1022, [3, 4]);
    final file = BytesBuilder()
      ..add(
        (ByteData(
          8,
        )..setUint64(0, header.length, Endian.little)).buffer.asUint8List(),
      )
      ..add(header)
      ..add(values.buffer.asUint8List());
    // The upper half of 1.0 where the first number is made from the last, and
    // of 2.0 where the second is made from the first.
    final weights = Uint16List(512 * 512);
    weights[511] = 0x3f80;
    weights[512] = 0x4000;

    final voice = phononVoice(file.toBytes(), weights.buffer.asUint8List());

    expect(voice.sublist(0, 3), [3, 2, 0]);
    expect(voice.sublist(512, 515), [4, 4, 0]);
  });

  test('Phonon gets plain words and rests it knows', () {
    expect(phononText('“wait—” she said—oh…'), '"wait," she said, oh.');
    expect(
      phononText('He was gone; the door (oak) was shut'),
      'He was gone, the door, oak, was shut.',
    );
    expect(phononText('“No!”'), '"No!');
    expect(
      phononText('A size S... Or maybe M. I can’t decide.'),
      "A size ess. Or maybe em. I can't decide.",
    );
    expect(phononText('Mmm, nice. Hmm? Nn.'), 'Hm, nice. Hm? Hm.');
    expect(phononText('“Mm-hmm,” I said. Mhm!'), '"Hm, hm," I said. Hm, hm!');
    expect(phononText('Nngh, damnnn, yummm.'), 'Ugh, damn, yumm.');
    expect(phononText('N-No, a 5 mm M-Mm'), contains('mm'));
    expect(phononText('But I... I ate it.'), 'But eye. I ate it.');
    expect(phononText('It was I. W... what?'), 'It was I. W. what?');
    expect(phononText('J. Smith took plan B.'), 'J. Smith took plan B.');
    expect(phononText('Ryūnosuke~ ♥ ran'), 'Ryunosuke ran.');
    expect(phononText('Noooo way'), 'No way.');
    expect(
      phononText('Kyaaaa! Gwaaaah! Dogaaaan!'),
      'Kyaa-aah! Gwaa-aah! Dogan!',
    );
    expect(
      phononText('BOOOOM! Wooosh, eeeek, yeees, hmmmm, soooo looong'),
      'BOoM! Woosh, eek, yes, hm, so long.',
    );
    expect(
      phononText('Ufufufu. "Hehehe!" Fu fu fu, kukuku, nihihi, ohohoho'),
      'Oo-foo-foo-foo. "Heh-heh-heh!" Foo-foo-foo, koo-koo-koo, '
      'nee-hee-hee, oh-ho-ho-ho.',
    );
    expect(phononText('U${'fu' * 20}!'), 'Oo${'-foo' * 6}!');
    expect(
      phononText('He heard the hi-hi of a cuckoo. Hahaha! Hohenheim, Fuji'),
      'He heard the hi-hi of a cuckoo. Hahaha! Hohenheim, Fuji.',
    );
    // The hyphen was read out as "dash", and "Lv" as "Liv".
    expect(
      phononText('I saw omui-sama, Ai‑chan and a half-elf, who re-entered.'),
      'I saw omui sama, Ai chan and a half elf, who re-entered.',
    );
    expect(
      phononText('Lv.5 vs. Lv 99, LV10, Lvl. 3 and two Lvs. Max Lv. Silver'),
      'Level five versus level ninety-nine, level ten, level three and two '
      'levels. Max level. Silver.',
    );
    expect(phononText('50 HP, no MP. MPH'), 'Fifty HP, no em pee. MPH.');
    expect(
      phononText('W-What? Th-th-that, I-I... a T-shirt, re-read'),
      'What? that, I. a T-shirt, re-read.',
    );
    expect(
      phononText(r'1,250 coins, 21st, $5 million, £1 at 10:30, 10–12 men.'),
      'One thousand two hundred fifty coins, twenty-first, '
      'five million dollars, one pound at 10:30, ten to twelve men.',
    );
    // Left as digits, "122-meter" was read as "one twenty-two meter".
    expect(
      phononText(
        r'A 122-meter wall, a 122-year-old elf, 10-12-year-olds, '
        r'a 2.5-meter gap, a $100-dress',
      ),
      'A one hundred twenty-two meter wall, a one hundred twenty-two year old '
      'elf, ten to twelve year olds, a two point five meter gap, '
      'a one hundred dollar dress.',
    );
    expect(
      phononText('HP:122, STR122, mid-1980s, No.122, total 122: HP -122'),
      'HP, one hundred twenty-two, STR one hundred twenty-two, '
      'mid nineteen eighties, No. one hundred twenty-two, '
      'total one hundred twenty-two, HP minus one hundred twenty-two.',
    );
    expect(
      phononText('At 10:30 on 2024-12-30, 3:2 in B122, F-22, 5x5, v1.2.3'),
      'At 10:30 on 2024-12-30, 3:2 in B122, F-22, 5x5, v1.2.3.',
    );
  });

  test('Phonon splits words into the likeliest pieces it knows', () {
    final tokenizer = PieceTokenizer.decode(_phononTokenizer);
    expect(tokenizer.encode('Hi.'), [3, 4, 2]);
    expect(tokenizer.encode('i é'), [1, 4, 1, 5, 6]);
  });

  test(
    'Pocket goes on from the voice, frame after frame, to the end',
    () async {
      await write('pocket/tokenizer.json', utf8.encode(_phononTokenizer));
      await write('pocket/voices/alba.safetensors', _pocketVoice());
      const said = [10, 2, 8, 2, 10, 2, 8, 1, 10, 3, 8, 232, 7, 10, 2, 8, 16];
      await write('pocket/onnx/flow_lm_main_int8.onnx', [
        ...[8, 232, 7],
        ...said,
        ...[10, 2, 8, 64, 1],
      ]);
      Map<String, List<num>> remembered(int count, int value) => {
        for (var i = 0; i < count; i++) 'out_state_$i': [value],
      };
      runtime.replies['text_conditioner.onnx'] = (_) => {
        'embeddings': [71],
      };
      var step = 0;
      runtime.replies['flow_lm_main_int8.onnx'] = (_) {
        step++;
        return {
          'conditioning': [step],
          // The text, and then sure of the end at the 40th frame.
          'eos_logit': [step == 41 ? -3 : -9],
          ...remembered(18, step),
        };
      };
      runtime.replies['flow_lm_flow.onnx'] = (inputs) => {
        'flow_dir': [
          for (final number in inputs['x']!) inputs['c']!.single - number,
        ],
      };
      var part = 0;
      runtime.replies['mimi_decoder.onnx'] = (inputs) {
        part++;
        return {
          'audio_frame': List.filled(inputs['latent']!.length, part / 4),
          ...remembered(56, 100 + part),
        };
      };
      final engine = await SpeechEngine.open(
        SpeechModel.pocket,
        ModelStore(root),
        runtime: runtime,
      );

      // Long enough for more frames than are made into audio at once.
      final text = List.filled(6, 'hi hi.').join(' ');
      final audio = await engine.speak(text, voice: 'alba');

      List<Map<String, List<num>>> runsOf(String name) => [
        for (final (run, inputs) in runtime.runs)
          if (run == name) inputs,
      ];
      expect(
        await File(
          p.join(root.path, 'pocket/onnx/flow_lm_main_int8.onnx'),
        ).readAsBytes(),
        [
          ...[8, 232, 7],
          ...[...said.take(10), 0x12, 1, 0x78, ...said.skip(13)],
          ...[10, 2, 8, 64, 1],
        ],
        reason: 'the room in its memory is left open',
      );
      final heard = runsOf('flow_lm_main_int8.onnx');
      expect(heard, hasLength(1 + 42 + 1));
      expect(heard[0]['text_embeddings'], [71]);
      expect(heard[0]['sequence'], isEmpty);
      expect(heard[0]['state_2'], [2], reason: 'the voice is two steps long');
      expect(heard[1]['sequence'], everyElement(isNaN));
      expect(heard[1]['text_embeddings'], isEmpty);
      expect(heard[2]['sequence']!.first, closeTo(2, 1e-5));
      expect(heard[2]['state_17'], [2]);
      final decoded = runsOf('mimi_decoder.onnx');
      expect(
        [for (final inputs in decoded) inputs['latent']!.length ~/ 32],
        [40, 2],
      );
      expect(decoded[0]['state_0'], [1]);
      expect(decoded[0]['state_20'], [0]);
      expect(decoded[1]['state_55'], [101]);
      expect(audio!.samples, hasLength(42 * 32));
      expect(audio.samples.last, 0.5);
      step = 38;
      final short = await engine.speak('hi', voice: 'alba');
      expect(short!.samples.first, 0, reason: 'it fades in');
      expect(await engine.speak('“…”', voice: 'alba'), isNull);

      await engine.close();
      expect(runtime.held, 0, reason: 'everything is given back');
    },
  );

  test('Pocket copies the voice of a recording', () async {
    final other = SpeechModel.pocket.voices.first.id;
    await write('pocket/voices/$other.safetensors', _pocketVoice());
    await write('pocket/onnx/flow_lm_main_int8.onnx', [1]);
    // Two moments of what is heard, and then all that is remembered of them.
    runtime.replies['mimi_encoder.onnx'] = (_) => {
      'latents': List.filled(2 * 1024, 3),
    };
    runtime.replies['flow_lm_main_int8.onnx'] = (_) => {
      'conditioning': [0],
      'eos_logit': [0],
      for (var i = 0; i < 18; i++)
        'out_state_$i': List.filled(2 * 3 * 1024, i / 2),
    };
    final store = ModelStore(root);
    const rate = 48000;
    final speech = Float32List(rate * 6);
    for (var i = rate; i < rate * 5.5; i++) {
      speech[i] = 0.01 * sin(i / 40);
    }

    final copy = await copyVoice(
      SpeechModel.pocket,
      store,
      'mine',
      SpeechAudio(speech, rate),
      runtime: runtime,
    );

    final [(_, ear), (_, listener)] = runtime.runs;
    final heard = ear.values.single;
    expect(heard.length % 1920, 0);
    expect(heard.length / 24000, closeTo(4.6, 0.1), reason: 'no silence');
    expect(heard.fold<num>(0, max), greaterThan(0.1));
    expect(heard.skip(heard.length - 1920), everyElement(0));
    expect(listener['text_embeddings'], hasLength(2 * 1024));
    expect(listener['state_2'], [1], reason: 'after the beginning');
    final memory = listener['state_3']!;
    expect(memory, hasLength(2 * 3 * 1024));
    expect(memory.take(2), [1, 1], reason: 'the first moment of another');
    expect(memory[1024], 0);
    expect(memory[3 * 1024], 1, reason: 'the values start anew');
    expect(runtime.held, 0, reason: 'everything is given back');

    expect(await store.hasVoice(SpeechModel.pocket, 'mine'), isTrue);
    final voice = PocketVoice.decode(
      await File(
        p.join(root.path, 'pocket/voices/mine.safetensors'),
      ).readAsBytes(),
    );
    expect(voice.length, 3);
    expect(voice.layer(4, 3), everyElement(6));

    // Another device makes the same voice of what was heard.
    expect(copy.length, lessThan(2 * 1024 * 2 + 100));
    runtime.runs.clear();
    await buildVoice(
      SpeechModel.pocket,
      store,
      'there',
      copy,
      runtime: runtime,
    );
    final (_, again) = runtime.runs.single;
    expect(again['text_embeddings'], listener['text_embeddings']);
    expect(again['text_embeddings'], everyElement(closeTo(3, 0.001)));
    expect(await store.hasVoice(SpeechModel.pocket, 'there'), isTrue);
    for (final wrong in [
      copy.sublist(0, copy.length - 1),
      Uint8List.fromList([...copy]..[13] = 50),
      Uint8List(0),
    ]) {
      await expectLater(
        buildVoice(SpeechModel.pocket, store, 'x', wrong, runtime: runtime),
        throwsFormatException,
      );
    }
  });

  test('a voice is copied from whole words, and enough of them', () {
    SpeechAudio said(List<(double seconds, bool loud)> parts) {
      final samples = <double>[];
      for (final (seconds, loud) in parts) {
        for (var i = 0; i < seconds * 24000; i++) {
          samples.add(loud ? 0.3 * sin(i / 20) : 0);
        }
      }
      return SpeechAudio(Float32List.fromList(samples), 24000);
    }

    final long = soundToCopy(said([(9, true), (0.3, false), (9, true)]));
    expect(long.length / 24000, closeTo(9.1, 0.1), reason: 'ends at the rest');
    final endless = soundToCopy(said([(30, true)]));
    expect(endless.length / 24000, closeTo(12.1, 0.1));
    for (final short in [
      said([(5, false), (2, true), (5, false)]),
      said([(9, false)]),
      said([]),
    ]) {
      expect(() => soundToCopy(short), throwsA(isA<RecordingTooShort>()));
    }
  });

  test(
    'another number of samples keeps the tone, and what is too high goes',
    () {
      double loudness(int hertz) {
        final sound = Float32List(48000);
        for (var i = 0; i < sound.length; i++) {
          sound[i] = sin(2 * pi * hertz * i / 48000);
        }
        final made = resampled(sound, 48000, 24000);
        expect(made, hasLength(24000));
        return made.skip(1000).take(20000).fold(0.0, (a, b) => max(a, b.abs()));
      }

      expect(loudness(1000), closeTo(1, 0.02));
      expect(loudness(14000), lessThan(0.02));
    },
  );

  test('Pocket takes a voice in with room for what follows', () {
    final voice = PocketVoice.decode(_pocketVoice());
    expect(voice.length, 2);
    final layer = voice.layer(5, 3);
    const moment = 16 * 64;
    expect(layer, hasLength(2 * 3 * moment));
    expect(layer.sublist(0, 2), [5, 1]);
    expect(layer.sublist(2 * moment, 3 * moment), everyElement(0));
    expect(layer.sublist(3 * moment, 3 * moment + 2), [5, 2049]);
  });

  test('Pocket gets plain words and the rests it knows', () {
    expect(pocketText('“wait—” she said—oh…'), '"wait..." she said — oh...');
    expect(
      pocketText('he was gone; the door (oak) was shut:'),
      'He was gone; the door (oak) was shut.',
    );
    expect(pocketText('“No!”'), '"No!"');
    expect(
      pocketText('21 of them, “they say,”'),
      'Twenty-one of them, "they say."',
    );
    expect(pocketText('—'), isNot(contains(RegExp('[a-z]'))));
  });

  test('Pocket gets hums, cries and hyphens as they are written', () {
    expect(pocketText('Mmm, nice. Hmmmmm? Nn.'), 'Mmm, nice. Hmmm? Hm.');
    expect(pocketText('Kyaaaaaah! Gwaaah!'), 'Kyaaa! Gwaaa!');
    expect(pocketText('Soooo yummm, Dogaaaan'), 'So yumm, Dogan.');
    expect(
      pocketText('Lv. 5 omui-sama re-entered.'),
      'Level five omui-sama re-entered.',
    );
    expect(pocketText('oh-moo-ee'), 'Oh-moo-ee.');
  });

  test('Chatterbox picks sound after sound until the voice ends', () async {
    await write('chatterbox-turbo/tokenizer.json', utf8.encode(_tokenizer));
    await write(
      'chatterbox-turbo/voices/default.wav',
      wavBytes(SpeechAudio(Float32List(4), 24000)),
    );
    // Two numbers for each token, the token itself first.
    runtime.replies['embed_tokens_q4.onnx'] = (inputs) => {
      'inputs_embeds': [
        for (final token in inputs['input_ids']!) ...[token, 0],
      ],
    };
    runtime.replies['speech_encoder_q4.onnx'] = (_) => {
      'audio_features': [-1, -1],
      'audio_tokens': [11, 12],
      'speaker_embeddings': [21],
      'speaker_features': [31],
    };
    const sounds = [500, 600, 6562];
    var step = 0;
    runtime.replies['language_model_q4.onnx'] = (inputs) {
      final length = inputs['position_ids']!.length;
      final scores = List.filled(6563 * length, 0.0);
      scores[6563 * (length - 1) + sounds[step++]] = 100;
      return {
        'logits': scores,
        for (var layer = 0; layer < 24; layer++)
          for (final part in ['key', 'value']) 'present.$layer.$part': [step],
      };
    };
    runtime.answers['conditional_decoder_q4.onnx'] = [0.1, 0.2, 0.3];
    final engine = await SpeechEngine.open(
      SpeechModel.chatterboxTurbo,
      ModelStore(root),
      runtime: runtime,
    );

    final audio = await engine.speak('hi', voice: 'default');

    final steps = [
      for (final (name, inputs) in runtime.runs)
        if (name == 'language_model_q4.onnx') inputs,
    ];
    // The speaker's manner, "Hi." and the end marks, then each sound alone.
    expect(steps[0]['inputs_embeds'], [-1, -1, 7, 0, 2, 0, 9, 0, 9, 0]);
    expect(steps[1]['inputs_embeds'], [500, 0]);
    expect(steps[2]['inputs_embeds'], [600, 0]);
    expect(steps[2]['position_ids'], [6]);
    expect(steps[2]['attention_mask'], hasLength(7));
    expect(steps[2]['past_key_values.23.value'], [2]);
    final (_, decoded) = runtime.runs.last;
    expect(decoded['speech_tokens'], [11, 12, 500, 600, 4299, 4299, 4299]);
    expect(decoded['speaker_features'], [31]);
    expect(audio!.samples, hasLength(3));

    await engine.close();
    expect(runtime.held, 0, reason: 'everything is given back');
  });

  test('Chatterbox splits words into the pieces it knows', () {
    final tokenizer = ChatterboxTokenizer.decode(_tokenizer);
    expect(tokenizer.encode('Hi.'), [7, 2, 9, 9]);
    expect(tokenizer.encode('H[laugh]i i'), [0, 8, 1, 3, 1, 9, 9]);
  });

  test('Chatterbox gets text that starts and ends like a sentence', () {
    expect(chatterboxText('“wait—” she said—oh…'), '"wait," she said, oh...');
    expect(chatterboxText('two  words'), 'Two words.');
  });

  test('sounds are picked by chance among the likely ones', () {
    final scores = Float32List(100)
      ..[3] = 20
      ..[4] = 20;
    final picker = SoundPicker(Random(1));
    final picked = {for (var i = 0; i < 50; i++) picker.pick(scores)};
    expect(picked, {3, 4});
  });
}

/// Knows the letters "H", "i" and ".", and "Hi" as one piece.
const _tokenizer = '''
{"model": {"vocab": {"H": 0, "i": 1, ".": 2, "Ġ": 3, "Hi": 7},
           "merges": ["H i"]},
 "added_tokens": [{"id": 8, "content": "[laugh]"},
                  {"id": 9, "content": "<|endoftext|>"}]}
''';

/// A voice of two steps. Each layer's numbers count up from the second, and
/// the first is the layer's own.
Uint8List _pocketVoice() {
  const count = 2 * 2 * 16 * 64;
  final header = utf8.encode(
    jsonEncode({
      for (var layer = 0; layer < 6; layer++)
        'transformer.layers.$layer.self_attn/cache': {
          'dtype': 'F32',
          'shape': [2, 1, 2, 16, 64],
          'data_offsets': [layer * count * 4, (layer + 1) * count * 4],
        },
    }),
  );
  final values = Float32List(6 * count);
  for (var i = 0; i < values.length; i++) {
    final at = i % count;
    values[i] = (at % 2048 == 0 ? i ~/ count : at).toDouble();
  }
  return (BytesBuilder()
        ..add(
          (ByteData(
            8,
          )..setUint64(0, header.length, Endian.little)).buffer.asUint8List(),
        )
        ..add(header)
        ..add(values.buffer.asUint8List()))
      .takeBytes();
}

/// "▁Hi" has a piece, but the two shorter ones are likelier together.
const _phononTokenizer = '''
{"model": {"unk_id": 0, "vocab": [
  ["<unk>", 0], ["▁", -3], [".", -2], ["▁H", -2], ["i", -2],
  ["<0xC3>", -9], ["<0xA9>", -9], ["▁Hi", -5]
]}}
''';
