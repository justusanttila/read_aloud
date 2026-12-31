import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../speech_engine.dart';
import 'audio_bytes.dart';
import 'online_model.dart';

/// Why a service made no speech, in words for the user.
class OnlineSpeechError implements Exception {
  const OnlineSpeechError(this.message);

  /// Reads the answer of [service] with an error [status].
  factory OnlineSpeechError.of(
    OnlineSpeechService service,
    int status,
    String body,
  ) {
    final name = service.label;
    var reason = '';
    try {
      final error = (jsonDecode(body) as Map)['error'];
      reason = '${error is Map ? error['message'] : error ?? ''}'.trim();
    } catch (_) {
      // Not every error comes as JSON.
    }
    if (reason.length > 200) reason = '${reason.substring(0, 200)}…';
    final said = reason.isEmpty ? '' : ' It said: $reason';
    return OnlineSpeechError(switch (status) {
      401 => '$name did not accept the API key.$said',
      402 => 'There is not enough credit at $name.$said',
      429 => '$name is getting too many requests. Try again in a while.$said',
      _ => '$name could not make the speech (error $status).$said',
    });
  }

  final String message;

  @override
  String toString() => message;
}

/// What went wrong with a connection, without the class names.
String reasonOf(Object error) => switch (error) {
  TimeoutException() => 'it took too long to answer.',
  SocketException() ||
  HttpException() ||
  HandshakeException() => 'there is no connection to it.',
  _ => '$error',
};

/// A piece longer than this would be long in the making, however much the
/// model takes.
const _longestPiece = 1000;

/// Speech made by a service: each sentence is sent to it and comes back as
/// audio. It takes the place of a [SpeechEngine] in a [SpeechReader].
class OnlineSpeech implements SpeechMaker {
  OnlineSpeech(
    this.service,
    this.model, {
    required this.apiKey,
    HttpClient Function()? httpClient,
    String? address,
    this.retries = const [Duration(seconds: 1), Duration(seconds: 4)],
  }) : _address = Uri.parse(address ?? service.address),
       _client = (httpClient ?? HttpClient.new)()
         ..connectionTimeout = const Duration(seconds: 15);

  final OnlineSpeechService service;
  final OnlineSpeechModel model;
  final String apiKey;

  /// How long it waits before each new try when the connection or the service
  /// fails for a moment.
  final List<Duration> retries;
  final Uri _address;
  final HttpClient _client;

  @override
  bool get hasSpeed => model.speeds != null;

  @override
  bool get stopsAtEllipsis => true;

  @override
  bool fits(String text, {required String voice}) =>
      text.length <= min(model.maxCharacters ?? _longestPiece, _longestPiece);

  @override
  String soundOf(String text, {required String voice}) => text;

  /// Each reading would be paid for, and many services give the same again.
  /// Each part would be a request of its own.
  @override
  bool get readsApart => false;

  @override
  bool get readsPassages => false;

  @override
  bool get variesByTake => false;

  @override
  bool remembers(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) => false;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) async {
    if (!text.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) return null;
    final speeds = model.speeds;
    final pace = speeds == null ? 1.0 : speed.clamp(speeds.min, speeds.max);
    final body = utf8.encode(
      jsonEncode({
        'model': model.id,
        'input': text,
        'voice': voice,
        'response_format': model.format,
        if (pace != 1) 'speed': pace,
      }),
    );
    for (var attempt = 0; ; attempt++) {
      final last = attempt >= retries.length;
      try {
        final (status, type, bytes) = await _ask(
          body,
        ).timeout(const Duration(seconds: 60));
        if (status == HttpStatus.ok && type?.subType != 'json') {
          return await audioOf(
            bytes,
            contentType: type,
            // The one maker whose bare samples have another rate.
            bareRate: model.id.startsWith('heygen/') ? 44100 : 24000,
          );
        }
        final passes = status == 429 || status == 408 || status >= 500;
        if (last || !passes) {
          throw OnlineSpeechError.of(
            service,
            status,
            utf8.decode(bytes, allowMalformed: true),
          );
        }
      } on OnlineSpeechError {
        rethrow;
      } on FormatException {
        throw OnlineSpeechError(
          '${service.label} sent audio that could not be read. '
          'Try another model.',
        );
      } on Exception catch (error) {
        if (last) {
          throw OnlineSpeechError(
            '${service.label} could not be reached: ${reasonOf(error)}',
          );
        }
      }
      await Future<void>.delayed(retries[attempt]);
    }
  }

  Future<(int, ContentType?, Uint8List)> _ask(List<int> body) async {
    final request = await _client.postUrl(_address.resolve('audio/speech'));
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
    request
      ..contentLength = body.length
      ..add(body);
    final response = await request.close();
    final bytes = BytesBuilder(copy: false);
    await response.forEach(bytes.add);
    return (
      response.statusCode,
      response.headers.contentType,
      bytes.takeBytes(),
    );
  }

  /// Ends its connections. It can't be used afterwards.
  void close() => _client.close(force: true);
}
