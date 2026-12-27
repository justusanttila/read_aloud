import 'dart:convert';
import 'dart:io';

import '../files/speech_model.dart';
import '../speech_engine.dart' show SpeechVoice;
import 'online_speech.dart';

/// A service that makes speech, paid with the user's own key.
enum OnlineSpeechService {
  openRouter('openrouter', 'OpenRouter', 'https://openrouter.ai/api/v1/'),
  venice('venice', 'Venice', 'https://api.venice.ai/api/v1/');

  const OnlineSpeechService(this.id, this.label, this.address);

  /// Stable, so apps can save which one was chosen.
  final String id;
  final String label;

  /// Where its API is.
  final String address;
}

/// About how much text a voice reads in an hour.
const _charactersPerHour = 54000;

/// Gemini's voices are paid by the audio, at this many tokens a second.
const _geminiTokensPerSecond = 25;

/// A voice model that a service runs.
class OnlineSpeechModel {
  const OnlineSpeechModel({
    required this.id,
    required this.name,
    required this.format,
    this.voices = const [],
    this.speeds,
    this.maxCharacters,
    this.dollarsPerHour,
  });

  /// What the service calls it.
  final String id;
  final String name;

  /// The audio format it is asked for: `wav`, `mp3` or `pcm`.
  final String format;

  /// The voices that read English. Not saved by [toJson].
  final List<SpeechVoice> voices;

  /// The slowest and fastest it reads, or null when it has one pace only.
  final ({double min, double max})? speeds;

  /// The longest text it takes, where the service says.
  final int? maxCharacters;

  /// About what an hour of listening costs, or null when the service's prices
  /// don't tell.
  final double? dollarsPerHour;

  /// What [OnlineSpeech] needs to know of it, for an app to save with the
  /// voice that was chosen.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'format': format,
    if (speeds case final speeds?) 'speeds': [speeds.min, speeds.max],
    'maxCharacters': ?maxCharacters,
    'dollarsPerHour': ?dollarsPerHour,
  };

  /// Reads [toJson]'s form, or gives null for anything else.
  static OnlineSpeechModel? fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'name': final String name,
      'format': final String format,
    } =>
      OnlineSpeechModel(
        id: id,
        name: name,
        format: format,
        speeds: switch (json['speeds']) {
          [final num min, final num max] => (
            min: min.toDouble(),
            max: max.toDouble(),
          ),
          _ => null,
        },
        maxCharacters: switch (json['maxCharacters']) {
          final int max => max,
          _ => null,
        },
        dollarsPerHour: switch (json['dollarsPerHour']) {
          final num dollars => dollars.toDouble(),
          _ => null,
        },
      ),
    _ => null,
  };

  /// The models [service] has for reading English aloud, the cheapest first.
  /// The lists are public: no key is sent.
  static Future<List<OnlineSpeechModel>> of(
    OnlineSpeechService service, {
    HttpClient Function()? httpClient,
    String? address,
  }) async {
    final base = Uri.parse(address ?? service.address);
    final client = (httpClient ?? HttpClient.new)()
      ..connectionTimeout = const Duration(seconds: 15);
    Future<List<Map<String, dynamic>>> list(String path) async {
      final request = await client.getUrl(base.resolve(path));
      final response = await request.close();
      final body = await utf8.decodeStream(response);
      if (response.statusCode != HttpStatus.ok) {
        throw OnlineSpeechError.of(service, response.statusCode, body);
      }
      final data = (jsonDecode(body) as Map<String, dynamic>)['data'] as List;
      return data.cast<Map<String, dynamic>>();
    }

    final List<OnlineSpeechModel> models;
    try {
      models = await (switch (service) {
        OnlineSpeechService.openRouter => () async {
          final (speech, prices) = await (
            list('audio/speech/models'),
            list('models?output_modalities=speech'),
          ).wait;
          final pricing = {
            for (final model in prices) model['id']: model['pricing'],
          };
          return [
            for (final model in speech)
              ?_openRouter(model, pricing[model['id']]),
          ];
        }(),
        OnlineSpeechService.venice => () async {
          return [
            for (final model in await list('models?type=tts')) ?_venice(model),
          ];
        }(),
      }).timeout(const Duration(seconds: 30));
    } on OnlineSpeechError {
      rethrow;
    } catch (error) {
      throw OnlineSpeechError(
        'The voices of ${service.label} could not be listed: '
        '${reasonOf(error)}',
      );
    } finally {
      client.close(force: true);
    }
    double price(OnlineSpeechModel m) => m.dollarsPerHour ?? double.infinity;
    return models..sort((a, b) {
      final byPrice = price(a).compareTo(price(b));
      return byPrice != 0 ? byPrice : a.name.compareTo(b.name);
    });
  }
}

OnlineSpeechModel? _openRouter(Map<String, dynamic> json, Object? pricing) {
  final speech = (json['output_modalities'] as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .where((output) => output['type'] == 'speech')
      .firstOrNull;
  final parameters = speech?['supported_parameters'];
  if (speech == null || parameters is! Map) return null;
  final languages = speech['languages'];
  if (languages is List && languages.isNotEmpty && !languages.contains('en')) {
    return null;
  }
  List<String> values(String parameter) => switch (parameters[parameter]) {
    {'values': final List<dynamic> values} => values.cast<String>(),
    _ => const [],
  };
  final voices = _english(values('voice'));
  final format = _formatOf(values('response_format'));
  // Without named voices it needs a recording to copy.
  if (voices.isEmpty || format == null) return null;
  final id = json['id'] as String;
  final text = (json['input_modalities'] as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .where((input) => input['type'] == 'text')
      .firstOrNull;
  double? dollars(String of) =>
      pricing is Map ? double.tryParse('${pricing[of]}') : null;
  final (perText, perAudio) = (dollars('prompt'), dollars('completion'));
  return OnlineSpeechModel(
    id: id,
    name: json['name'] as String? ?? id,
    format: format,
    voices: voices,
    speeds: switch (parameters['speed']) {
      {'min': final num min, 'max': final num max} => (
        min: min.toDouble(),
        max: max.toDouble(),
      ),
      _ => null,
    },
    maxCharacters: text?['max_characters'] as int?,
    dollarsPerHour: switch ((perText, perAudio)) {
      (final text?, 0) => text * _charactersPerHour,
      // The text's tokens are next to nothing beside the audio's.
      (_, final audio?) when id.startsWith('google/') =>
        audio * _geminiTokensPerSecond * Duration.secondsPerHour,
      _ => null,
    },
  );
}

OnlineSpeechModel? _venice(Map<String, dynamic> json) {
  final spec = json['model_spec'];
  if (spec is! Map || spec['offline'] == true) return null;
  final voices = _english((spec['voices'] as List? ?? const []).cast());
  final format = _formatOf(
    (spec['supported_formats'] as List? ?? const []).cast(),
  );
  if (voices.isEmpty || format == null) return null;
  final id = json['id'] as String;
  return OnlineSpeechModel(
    id: id,
    name: spec['name'] as String? ?? id,
    format: format,
    voices: voices,
    // What its speech address takes for every model.
    speeds: (min: 0.25, max: 4),
    maxCharacters: 4096,
    dollarsPerHour: switch (spec['pricing']) {
      {'input': {'usd': final num perMillion}} =>
        perMillion / 1e6 * _charactersPerHour,
      _ => null,
    },
  );
}

/// WAV and MP3 say how many samples a second they have. Bare samples don't,
/// so they are the last choice.
String? _formatOf(List<String> formats) =>
    const ['wav', 'mp3', 'pcm'].where(formats.contains).firstOrNull;

final _englishMark = RegExp(
  r'(^|[-_])(en|english)([-_:]|$)',
  caseSensitive: false,
);

/// The voices among [ids] that read English, as far as their names tell.
List<SpeechVoice> _english(List<String> ids) {
  final kokoro = {
    for (final voice in SpeechModel.kokoro.voices) voice.id: voice,
  };
  if (ids.any(kokoro.containsKey)) {
    return [
      for (final voice in kokoro.values)
        if (ids.contains(voice.id)) voice,
    ];
  }
  final marked = ids.where(_englishMark.hasMatch);
  return [
    for (final id in marked.isEmpty ? ids : marked) SpeechVoice(id, _named(id)),
  ];
}

String _named(String id) {
  final words = id.split(':').first.replaceAll(RegExp('[-_]+'), ' ').trim();
  return words.isEmpty ? id : words[0].toUpperCase() + words.substring(1);
}
