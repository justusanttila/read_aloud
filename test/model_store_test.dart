import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_speech/local_speech.dart';
import 'package:path/path.dart' as p;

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

/// The package's assets as they are in the repository.
class _OwnAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(
    await File(key.replaceFirst('packages/local_speech/', '')).readAsBytes(),
  );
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

  test('what comes with the package is unpacked, not downloaded', () async {
    const half = SpeechModel.kokoroHalf;
    final bundled = half.files.singleWhere((file) => file.asset != null);
    for (final file in half.files) {
      if (file == bundled) continue;
      final open = await (await File(
        p.join(root.path, half.directory, file.path),
      ).create(recursive: true)).open(mode: FileMode.write);
      await open.truncate(file.bytes);
      await open.close();
    }
    store = ModelStore(root, bundle: _OwnAssets());
    expect(await store.bytesMissing(half), bundled.bytes);
    await store.download(half).drain<void>();
    expect(await store.isDownloaded(half), isTrue);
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
}
