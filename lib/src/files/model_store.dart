import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show internal;
import 'package:path/path.dart' as p;

import '../phonon/phonon_voice.dart';
import 'speech_model.dart';

class DownloadProgress {
  const DownloadProgress(this.received, this.total);

  final int received;
  final int total;

  double get fraction => total == 0 ? 1 : received / total;
}

/// Thrown by a download that [ModelStore.cancel] stopped. What had arrived
/// is kept, and the next download goes on from there.
class DownloadCancelled implements Exception {
  @override
  String toString() => 'The download was cancelled.';
}

const _retries = [
  Duration(seconds: 2),
  Duration(seconds: 10),
  Duration(seconds: 30),
];

/// Keeps the models' files in [root]: downloads them once, checks them, and
/// deletes them when they are no longer wanted.
class ModelStore {
  ModelStore(this.root, {HttpClient Function()? httpClient})
    : _httpClient = httpClient ?? HttpClient.new;

  final Directory root;
  final HttpClient Function() _httpClient;
  final _running = <String, HttpClient>{};

  Directory directoryOf(SpeechModel model) =>
      Directory(p.join(root.path, model.directory));

  File _file(SpeechModel model, ModelFile file) =>
      File(p.join(root.path, model.directory, p.joinAll(file.path.split('/'))));

  /// Whether every file of [model] is there. A file only gets its name once
  /// it has been checked, so the size is enough to look at here.
  Future<bool> isDownloaded(SpeechModel model) async =>
      (await _missing(model, model.files)).isEmpty;

  /// How much of [model] is still to be downloaded: less than all of it when
  /// another model has brought some of its files, or a new version of the
  /// package added a few.
  Future<int> bytesMissing(SpeechModel model) async =>
      _bytes(await _missing(model, model.files));

  static int _bytes(List<ModelFile> files) =>
      files.fold(0, (sum, file) => sum + file.bytes);

  Future<List<ModelFile>> _missing(
    SpeechModel model,
    List<ModelFile> files,
  ) async => [
    for (final file in files)
      if (!await _isThere(model, file)) file,
  ];

  Future<bool> _isThere(SpeechModel model, ModelFile file) async {
    final stat = await _file(model, file).stat();
    return stat.type == FileSystemEntityType.file && stat.size == file.bytes;
  }

  /// Downloads what [model] still lacks and reports how much of that is done. A
  /// file that was cut short goes on from where it stopped.
  Stream<DownloadProgress> download(SpeechModel model) =>
      _download(model, model.files);

  /// Whether [downloadCopier] has been done for [model].
  Future<bool> hasCopier(SpeechModel model) async =>
      model.copier != null && await _isThere(model, model.copier!);

  /// Downloads what [model] needs to copy a voice (`copyVoice`), if it isn't
  /// there yet.
  Stream<DownloadProgress> downloadCopier(SpeechModel model) =>
      _download(model, [?model.copier]);

  Stream<DownloadProgress> _download(
    SpeechModel model,
    List<ModelFile> files,
  ) async* {
    if (_running.containsKey(model.directory)) {
      throw StateError('${model.name} is already being downloaded.');
    }
    final client = _running[model.directory] = _httpClient();
    try {
      final missing = await _missing(model, files);
      final total = _bytes(missing);
      var done = 0;
      yield DownloadProgress(done, total);
      for (final file in missing) {
        await for (final received in _downloadFile(client, model, file)) {
          yield DownloadProgress(done + received, total);
        }
        done += file.bytes;
      }
    } catch (_) {
      if (!identical(_running[model.directory], client)) {
        throw DownloadCancelled();
      }
      rethrow;
    } finally {
      if (identical(_running[model.directory], client)) {
        _running.remove(model.directory);
      }
      client.close(force: true);
    }
  }

  /// Stops the download of [model], if there is one.
  void cancel(SpeechModel model) =>
      _running.remove(model.directory)?.close(force: true);

  Stream<int> _downloadFile(
    HttpClient client,
    SpeechModel model,
    ModelFile file,
  ) async* {
    final target = _file(model, file);
    final part = File('${target.path}.part');
    await part.parent.create(recursive: true);
    var received = await part.exists() ? await part.length() : 0;
    if (received > file.bytes) {
      await part.delete();
      received = 0;
    }
    if (received < file.bytes) {
      final response = await _get(
        client,
        Uri.parse('${file.source ?? model.source}/${file.remotePath}'),
        from: received,
      );
      if (response.statusCode == HttpStatus.ok) received = 0;
      final sink = await part.open(
        mode: received == 0 ? FileMode.write : FileMode.append,
      );
      try {
        await for (final chunk in response) {
          await sink.writeFrom(chunk);
          received += chunk.length;
          yield received;
        }
      } finally {
        await sink.close();
      }
      // Cancelling can end the response like a finished one.
      if (!identical(_running[model.directory], client)) {
        throw DownloadCancelled();
      }
      if (received < file.bytes) {
        throw const HttpException('The connection was lost');
      }
    }
    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != file.sha256) {
      await part.delete();
      throw FileSystemException(
        'The download was damaged. Try again',
        part.path,
      );
    }
    await part.rename(target.path);
  }

  /// Asks for [uri] from byte [from] on. A server that is busy is asked again
  /// a few times: Hugging Face turns requests away when many come from the
  /// same network.
  Future<HttpClientResponse> _get(
    HttpClient client,
    Uri uri, {
    required int from,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final request = await client.getUrl(uri);
      if (from > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
      }
      final response = await request.close();
      final status = response.statusCode;
      if (status == HttpStatus.ok || status == HttpStatus.partialContent) {
        return response;
      }
      await response.drain<void>();
      final busy = status == HttpStatus.tooManyRequests || status >= 500;
      if (!busy || attempt == _retries.length) {
        throw HttpException('The server answered $status', uri: uri);
      }
      final asked = int.tryParse(
        response.headers.value(HttpHeaders.retryAfterHeader) ?? '',
      );
      await Future<void>.delayed(
        asked == null
            ? _retries[attempt]
            : Duration(seconds: asked.clamp(0, 60)),
      );
    }
  }

  /// Adds a voice of the user's own to [model], from the [file] that Phonon's
  /// makers give for one ("Download for Phonon" in their studio). It is then
  /// read with as the voice [id]. Deleting the model leaves it there.
  ///
  /// Throws a [FormatException] when the file isn't such a voice.
  Future<void> addVoice(SpeechModel model, String id, Uint8List file) async {
    if (model.kind != SpeechModelKind.phonon) {
      throw ArgumentError.value(model.id, 'model', 'takes no voices');
    }
    checkPhononVoice(file);
    await keepVoice(model, id, file);
  }

  /// Keeps the [file] of the voice [id], in the form that [model] reads.
  @internal
  Future<void> keepVoice(SpeechModel model, String id, Uint8List file) async {
    final target = _voice(model, id);
    await target.parent.create(recursive: true);
    // Whole or not at all, should the app end meanwhile.
    final part = File('${target.path}.part');
    await part.writeAsBytes(file, flush: true);
    await part.rename(target.path);
  }

  /// Deletes a voice that [addVoice] or `copyVoice` added.
  Future<void> removeVoice(SpeechModel model, String id) async {
    final file = _voice(model, id);
    if (await file.exists()) await file.delete();
  }

  /// Whether [addVoice] or `copyVoice` put the voice [id] on this device.
  Future<bool> hasVoice(SpeechModel model, String id) =>
      _voice(model, id).exists();

  File _voice(SpeechModel model, String id) =>
      File(p.join(root.path, model.directory, 'voices', '$id.safetensors'));

  /// Deletes the files of [model], except those another downloaded model
  /// shares.
  Future<void> delete(SpeechModel model) async {
    cancel(model);
    final kept = <String>{};
    for (final other in SpeechModel.all) {
      if (other.id == model.id || other.directory != model.directory) continue;
      if (await isDownloaded(other)) {
        kept.addAll(other.files.map((file) => file.path));
      }
    }
    for (final file in [...model.files, ?model.copier]) {
      if (kept.contains(file.path)) continue;
      for (final path in [
        _file(model, file),
        File('${_file(model, file).path}.part'),
      ]) {
        if (await path.exists()) await path.delete();
      }
    }
  }
}
