import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:read_aloud/read_aloud.dart';
import 'package:read_aloud/src/online/audio_bytes.dart';

import 'tone_mp3.dart';

void main() {
  late HttpServer server;
  late void Function(HttpRequest request, String body) answer;
  final asked = <(String, Map<String, dynamic>)>[];

  setUp(() async {
    asked.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      if (body.isNotEmpty) {
        asked.add((
          request.headers.value('authorization') ?? '',
          jsonDecode(body) as Map<String, dynamic>,
        ));
      }
      answer(request, body);
      await request.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  String address() => 'http://127.0.0.1:${server.port}/api/v1/';

  final sound = SpeechAudio(Float32List(4800)..fillRange(0, 4800, 0.5), 48000);
  void sendWav(HttpRequest request, String _) => request.response
    ..headers.contentType = ContentType('audio', 'wav')
    ..add(wavBytes(sound));

  OnlineSpeech speech({
    ({double min, double max})? speeds = (min: 0.7, max: 1.2),
  }) {
    final made = OnlineSpeech(
      OnlineSpeechService.openRouter,
      OnlineSpeechModel(
        id: 'maker/voice-1',
        name: 'Voice 1',
        format: 'wav',
        speeds: speeds,
        maxCharacters: 40,
      ),
      apiKey: 'secret',
      address: address(),
      retries: const [Duration.zero],
    );
    addTearDown(made.close);
    return made;
  }

  group('speaking', () {
    test('sends the sentence and reads the audio', () async {
      answer = sendWav;
      final audio = await speech().speak('Hello.', voice: 'eve', speed: 1.5);
      expect(audio!.sampleRate, 48000);
      expect(audio.samples.length, 4800);
      expect(audio.samples.first, closeTo(0.5, 0.001));
      expect(asked.single.$1, 'Bearer secret');
      expect(asked.single.$2, {
        'model': 'maker/voice-1',
        'input': 'Hello.',
        'voice': 'eve',
        'response_format': 'wav',
        // No faster than it can.
        'speed': 1.2,
      });
    });

    test('leaves the speed out for a model with one pace', () async {
      answer = sendWav;
      final one = speech(speeds: null);
      expect(one.hasSpeed, isFalse);
      await one.speak('Hello.', voice: 'eve', speed: 1.5);
      expect(asked.single.$2, isNot(contains('speed')));
    });

    test('does not pay for text without words', () async {
      expect(await speech().speak('…… ***', voice: 'eve'), isNull);
      expect(asked, isEmpty);
    });

    test('tries again after a passing failure', () async {
      answer = (request, body) => asked.length == 1
          ? request.response.statusCode = 503
          : sendWav(request, body);
      expect(await speech().speak('Hello.', voice: 'eve'), isNotNull);
      expect(asked, hasLength(2));
    });

    test('says what is wrong, once, when trying again is no use', () async {
      answer = (request, _) => request.response
        ..statusCode = 402
        ..write('{"error": {"code": 402, "message": "Add more credits"}}');
      await expectLater(
        speech().speak('Hello.', voice: 'eve'),
        throwsA(
          isA<OnlineSpeechError>().having(
            (e) => '$e',
            'message',
            'There is not enough credit at OpenRouter. '
                'It said: Add more credits',
          ),
        ),
      );
      expect(asked, hasLength(1));
    });

    test(
      'asks for a few sentences at a time, and gives them in order',
      () async {
        answer = sendWav;
        const text =
            'The first sentence is this one, here. '
            'The second one comes after it, there. '
            'And the third is the last of the lot.';
        final read = await SpeechReader(
          speech(),
          atOnce: 3,
        ).read(text, voice: 'eve').toList();
        expect(
          [for (final s in read) text.substring(s.start, s.end)],
          [
            'The first sentence is this one, here.',
            'The second one comes after it, there.',
            'And the third is the last of the lot.',
          ],
        );
      },
    );
  });

  group('audio', () {
    test('bare samples have the rate the answer names', () async {
      final bytes = Uint8List.sublistView(
        Int16List.fromList([0, 16384, -32768]),
      );
      final usual = await audioOf(
        bytes,
        contentType: ContentType.parse('audio/pcm'),
      );
      expect(usual.sampleRate, 24000);
      expect(usual.samples, [0, 0.5, -1]);
      final named = await audioOf(
        bytes,
        contentType: ContentType.parse('audio/pcm;rate=44100'),
      );
      expect(named.sampleRate, 44100);
    });

    test('a WAV file that does not know its length', () async {
      final bytes = wavBytes(sound);
      ByteData.sublistView(bytes)
        ..setUint32(4, 0xFFFFFFFF, Endian.little)
        ..setUint32(40, 0xFFFFFFFF, Endian.little);
      expect((await audioOf(bytes)).samples.length, 4800);
    });

    test('the length of an MP3 file', () {
      final (:rate, :samples) = mp3Length(toneMp3);
      expect(rate, 24000);
      // Whole frames, and one that only describes the file.
      expect(samples, inInclusiveRange(9600, 9600 + 4 * 576));
    });

    test('a recording of the user’s is a WAV or MP3 file', () async {
      final wav = await readRecording(wavBytes(sound));
      expect((wav.sampleRate, wav.samples.length), (48000, 4800));
      for (final other in ['fLaC and more', '', 'RIFF']) {
        await expectLater(
          Future.sync(
            () => readRecording(Uint8List.fromList(utf8.encode(other))),
          ),
          throwsFormatException,
        );
      }
    });

    test('anything else is refused', () {
      expect(
        audioOf(
          Uint8List.fromList(utf8.encode('<html>')),
          contentType: ContentType.html,
        ),
        throwsFormatException,
      );
    });
  });

  group('the models', () {
    test('of OpenRouter, with English voices and prices', () async {
      Map<String, Object?> model(
        String id,
        List<String> voices, {
        List<String> formats = const ['mp3', 'pcm'],
        List<String>? languages,
        Object? speed,
      }) => {
        'id': id,
        'name': id.toUpperCase(),
        'input_modalities': [
          {'type': 'text', 'max_characters': 5000},
        ],
        'output_modalities': [
          {
            'type': 'speech',
            'languages': languages,
            'supported_parameters': {
              'voice': {'values': voices},
              'response_format': {'values': formats},
              'speed': ?speed,
            },
          },
        ],
      };
      answer = (request, _) => request.response.write(
        jsonEncode({
          'data': request.uri.path.endsWith('/audio/speech/models')
              ? [
                  model('google/gem', ['Puck'], formats: ['pcm', 'wav']),
                  model(
                    'azure/mai',
                    ['de-DE-Klaus:MAI', 'en-US-Harper:MAI'],
                    speed: {'type': 'range', 'min': 0.5, 'max': 2},
                  ),
                  model('hexgrad/kokoro', ['af_heart', 'jf_alpha']),
                  model('copies/voices', []),
                  model('only/german', ['Klaus'], languages: ['de']),
                ]
              : [
                  for (final (id, text, audio) in [
                    ('google/gem', '0.0000005', '0.00001'),
                    ('azure/mai', '0.00002', '0'),
                    ('hexgrad/kokoro', '0.000001', '0'),
                  ])
                    {
                      'id': id,
                      'pricing': {'prompt': text, 'completion': audio},
                    },
                ],
        }),
      );
      final models = await OnlineSpeechModel.of(
        OnlineSpeechService.openRouter,
        address: address(),
      );
      expect(
        [for (final m in models) (m.id, m.format, m.voices.first.name)],
        [
          ('hexgrad/kokoro', 'mp3', SpeechModel.kokoro.voices.first.name),
          ('google/gem', 'wav', 'Puck'),
          ('azure/mai', 'mp3', 'En US Harper'),
        ],
      );
      expect(models.map((m) => m.voices.length), [1, 1, 1]);
      expect(models[0].dollarsPerHour, closeTo(0.054, 1e-9));
      expect(models[1].dollarsPerHour, closeTo(0.9, 1e-9));
      expect(models[2].speeds, (min: 0.5, max: 2.0));

      final saved = OnlineSpeechModel.fromJson(
        jsonDecode(jsonEncode(models[2])),
      )!;
      expect(
        (saved.id, saved.format, saved.speeds, saved.maxCharacters),
        ('azure/mai', 'mp3', (min: 0.5, max: 2.0), 5000),
      );
    });

    test('of Venice', () async {
      answer = (request, _) => request.response.write(
        jsonEncode({
          'data': [
            {
              'id': 'tts-kokoro',
              'model_spec': {
                'name': 'Kokoro',
                'pricing': {
                  'input': {'usd': 3.5},
                },
                'supported_formats': ['mp3', 'opus', 'wav'],
                'voices': ['zf_xiaobei', 'bf_emma'],
              },
            },
            {
              'id': 'gone',
              'model_spec': {
                'offline': true,
                'supported_formats': ['mp3'],
                'voices': ['a'],
              },
            },
          ],
        }),
      );
      final model = (await OnlineSpeechModel.of(
        OnlineSpeechService.venice,
        address: address(),
      )).single;
      expect((model.format, model.voices.single.id), ('wav', 'bf_emma'));
      expect(model.dollarsPerHour, closeTo(0.189, 1e-9));
    });

    test('that cannot be listed', () async {
      final gone = address();
      await server.close(force: true);
      expect(
        OnlineSpeechModel.of(OnlineSpeechService.venice, address: gone),
        throwsA(
          isA<OnlineSpeechError>().having(
            (e) => e.message,
            'message',
            contains('no connection'),
          ),
        ),
      );
    });
  });
}
