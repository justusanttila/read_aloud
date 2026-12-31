import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:read_aloud/read_aloud.dart';

/// Sends every request to [server], whatever its address.
class _Redirecting implements HttpClient {
  _Redirecting(this.server);

  final HttpServer server;
  final _client = HttpClient();

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _client.getUrl(
    Uri.parse('http://${server.address.host}:${server.port}${url.path}'),
  );

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory root;
  late HttpServer server;
  late ModelStore store;
  const model = SpeechModel.supertonic3;
  final licence = model.files.first;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('model_store');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    store = ModelStore(root, httpClient: () => _Redirecting(server));
  });
  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  File file(String path) => File(p.join(root.path, model.directory, path));

  test('what copies a voice is downloaded and deleted by itself', () async {
    const pocket = SpeechModel.pocket;
    final asked = <String>[];
    server.listen((request) async {
      asked.add(request.uri.pathSegments.last);
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });
    await expectLater(
      store.downloadCopier(pocket),
      emitsThrough(emitsError(isA<HttpException>())),
    );
    expect(asked, ['mimi_encoder.onnx']);
    expect(await store.hasCopier(pocket), isFalse);
    final copier = File(
      p.join(store.directoryOf(pocket).path, pocket.copier!.path),
    );
    await copier.create(recursive: true);
    await (await copier.open(
      mode: FileMode.write,
    )).truncate(pocket.copier!.bytes).then((file) => file.close());
    expect(await store.hasCopier(pocket), isTrue);
    expect(await store.hasCopier(model), isFalse);
    await store.delete(pocket);
    expect(await copier.exists(), isFalse);
  });

  test('a damaged file is not kept', () async {
    server.listen((request) async {
      request.response.add(List.filled(licence.bytes, 65));
      await request.response.close();
    });
    await expectLater(
      store.download(model),
      emitsThrough(emitsError(isA<FileSystemException>())),
    );
    expect(await file('LICENSE').exists(), isFalse);
    expect(await file('LICENSE.part').exists(), isFalse);
    expect(await store.isDownloaded(model), isFalse);
  });

  test('a download cut short goes on from where it stopped', () async {
    await file('LICENSE.part').create(recursive: true);
    await file('LICENSE.part').writeAsBytes(List.filled(1000, 65));
    final ranges = <String?>[];
    server.listen((request) async {
      ranges.add(request.headers.value(HttpHeaders.rangeHeader));
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });
    await expectLater(
      store.download(model),
      emitsThrough(emitsError(isA<HttpException>())),
    );
    expect(ranges, ['bytes=1000-']);
    expect(await file('LICENSE.part').length(), 1000);
  });

  test('a busy server is asked again', () async {
    var asked = 0;
    server.listen((request) async {
      asked++;
      request.response.statusCode = asked == 1
          ? HttpStatus.tooManyRequests
          : HttpStatus.notFound;
      request.response.headers.set(HttpHeaders.retryAfterHeader, '0');
      await request.response.close();
    });
    await expectLater(
      store.download(model),
      emitsThrough(emitsError(isA<HttpException>())),
    );
    expect(asked, 2);
  });

  test('cancelling ends the download and keeps what arrived', () async {
    server.listen((request) async {
      request.response
        ..bufferOutput = false
        ..add(List.filled(100, 65));
      await request.response.flush();
    });
    final download = store.download(model).listen((progress) {
      if (progress.received > 0) store.cancel(model);
    }, cancelOnError: true);
    await expectLater(
      download.asFuture<void>(),
      throwsA(isA<DownloadCancelled>()),
    );
    expect(await file('LICENSE.part').length(), 100);
  });

  test('deleting one Kokoro keeps the voices the other still uses', () async {
    for (final model in [SpeechModel.kokoro, SpeechModel.kokoroCompressed]) {
      for (final file in model.files) {
        final path = File(p.join(root.path, model.directory, file.path));
        await path.create(recursive: true);
        final open = await path.open(mode: FileMode.write);
        await open.truncate(file.bytes);
        await open.close();
      }
    }
    await store.delete(SpeechModel.kokoro);
    expect(await store.isDownloaded(SpeechModel.kokoro), isFalse);
    expect(await store.isDownloaded(SpeechModel.kokoroCompressed), isTrue);
    await store.delete(SpeechModel.kokoroCompressed);
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('a voice of the user’s own stays when the model is deleted', () async {
    const phonon = SpeechModel.phononCompressed;
    Uint8List voice(String shape, int numbers) {
      final header = utf8.encode(
        '{"speaker_wavs":{"dtype":"F32","shape":$shape,'
        '"data_offsets":[0,${numbers * 4}]}}',
      );
      return (BytesBuilder()
            ..add(Uint8List(8)..[0] = header.length)
            ..add(header)
            ..add(Uint8List(numbers * 4)))
          .toBytes();
    }

    await store.addVoice(phonon, 'own-1', voice('[1,512,2]', 1024));
    final added = File(
      p.join(root.path, 'phonon', 'voices', 'own-1.safetensors'),
    );
    await store.delete(phonon);
    expect(await added.exists(), isTrue);
    expect(await store.hasVoice(phonon, 'own-1'), isTrue);

    for (final wrong in [
      voice('[1,512,3]', 1024),
      voice('[1,80,2]', 160),
      utf8.encode('a picture, perhaps'),
      Uint8List(0),
    ]) {
      await expectLater(
        store.addVoice(phonon, 'own-1', wrong),
        throwsFormatException,
      );
    }
    expect(await added.length(), greaterThan(4096), reason: 'the first stays');

    await store.removeVoice(phonon, 'own-1');
    expect(await added.exists(), isFalse);
  });
}
