import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:read_aloud/read_aloud.dart';

/// Read once before the first measured sentence, so loading the model
/// doesn't count against its speed.
const _throwaway = 'The model is ready to read.';

/// One side of the comparison: what it reads with, and how fast that went.
class Side {
  Side(this.label, this.model)
    : voice = model.voices.first.id,
      steps = model.usualSteps;

  final String label;
  SpeechModel model;
  String voice;

  /// The [voice] with its name and what it sounds like.
  SpeechVoice get chosen =>
      model.voices.firstWhere((other) => other.id == voice);

  double speed = 1;

  /// How many times the sound is refined, for a model that does that.
  int? steps;

  /// What this side has read since play was last pressed.
  Duration spoken = Duration.zero;
  Duration madeIn = Duration.zero;
  Duration? firstSound;

  /// How long the voice stood still in the middle, waiting for more audio.
  Duration waited = Duration.zero;

  /// How much faster than playback the audio was made.
  double? get timesRealTime => madeIn == Duration.zero
      ? null
      : spoken.inMicroseconds / madeIn.inMicroseconds;

  void _forget() {
    spoken = madeIn = waited = Duration.zero;
    firstSound = null;
  }
}

/// What the window shows: two [sides] reading the same text.
class Comparison extends ChangeNotifier {
  Comparison(this.store, this.pronouncers, {SpeechPlayer? player})
    : _player = player ?? SpeechPlayer() {
    unawaited(_lookForModels());
  }

  final ModelStore store;
  final Map<EnglishAccent, EnglishPronouncer> pronouncers;

  /// The one whose guesses the window shows: that of the side that is
  /// reading, or else of the first side that needs one.
  EnglishPronouncer get pronouncer {
    final voices = [
      for (final side in [?reading, ...sides])
        if (side.model.needsPronouncer) side.chosen,
    ];
    return pronouncers[voices.firstOrNull?.accent ?? EnglishAccent.american]!;
  }

  final SpeechPlayer _player;

  final sides = [
    Side('A', SpeechModel.kokoro),
    Side('B', SpeechModel.supertonic3),
  ];

  final downloaded = <String>{};

  /// How many bytes each model still has to download.
  final missing = <String, int>{};
  final downloads = <String, DownloadProgress>{};

  /// What went wrong last, by model.
  final errors = <String, String>{};

  /// Processor threads for both sides; null lets the runtime choose.
  int? get threads => _threads;
  int? _threads;

  /// How long both sides rest at full stops and other marks; 1 is usual.
  double get pauses => _pauses;
  double _pauses = 1;

  void setPauses(double value) {
    _pauses = value;
    notifyListeners();
  }

  Side? loading;
  Side? reading;

  /// The sentence the voice is at.
  SpokenSentence? spoken;

  bool get busy => _run != null;
  Future<void>? _run;
  bool _stopping = false;
  final _engines = <String, SpeechEngine>{};

  Future<void> _lookForModels() async {
    for (final model in SpeechModel.all) {
      final bytes = missing[model.id] = await store.bytesMissing(model);
      if (bytes == 0) {
        downloaded.add(model.id);
      } else {
        downloaded.remove(model.id);
      }
    }
    notifyListeners();
  }

  void setThreads(int? value) {
    _threads = value;
    _forgetSpeeds();
  }

  void change(
    Side side, {
    SpeechModel? model,
    String? voice,
    double? speed,
    int? steps,
  }) {
    if (model != null && model.id != side.model.id) {
      if (!model.voices.any((voice) => voice.id == side.voice)) {
        side.voice = model.voices.first.id;
      }
      side
        ..model = model
        ..steps = model.usualSteps
        .._forget();
    }
    // Unlike the speed, the steps decide how long the audio takes to make.
    if (steps != null && steps != side.steps) {
      side
        ..steps = steps
        .._forget();
    }
    side
      ..voice = voice ?? side.voice
      ..speed = speed ?? side.speed;
    notifyListeners();
  }

  void _forgetSpeeds() {
    for (final side in sides) {
      side._forget();
    }
    notifyListeners();
  }

  Future<void> download(SpeechModel model) async {
    errors.remove(model.id);
    downloads[model.id] = DownloadProgress(0, missing[model.id] ?? model.bytes);
    notifyListeners();
    try {
      await for (final progress in store.download(model)) {
        downloads[model.id] = progress;
        notifyListeners();
      }
    } on DownloadCancelled {
      // Asked for.
    } catch (error) {
      errors[model.id] = 'The download failed: $error';
    }
    downloads.remove(model.id);
    await _lookForModels();
  }

  void cancelDownload(SpeechModel model) => store.cancel(model);

  Future<void> delete(SpeechModel model) async {
    final engines = _engines.keys
        .where((key) => key.startsWith('${model.id}/'))
        .toList();
    for (final key in engines) {
      await _engines.remove(key)?.close();
    }
    await store.delete(model);
    await _lookForModels();
  }

  bool canRead(Side side) =>
      downloaded.contains(side.model.id) &&
      !downloads.containsKey(side.model.id);

  /// Reads [text] with each of [order], one after the other.
  Future<void> play(String text, List<Side> order) async {
    if (busy) return;
    _stopping = false;
    final run = _run = _playAll(text, order);
    notifyListeners();
    await run;
    _run = null;
    notifyListeners();
  }

  Future<void> _playAll(String text, List<Side> order) async {
    for (final side in order) {
      if (_stopping) return;
      errors.remove(side.model.id);
      try {
        await _playSide(text, side);
      } catch (error) {
        errors[side.model.id] = '$error';
      } finally {
        loading = reading = spoken = null;
        notifyListeners();
      }
    }
  }

  Future<void> _playSide(String text, Side side) async {
    side._forget();
    loading = side;
    notifyListeners();
    final engine = await _engine(side.model, side.voice);
    if (_stopping) return;
    loading = null;
    reading = side;
    notifyListeners();
    final watch = Stopwatch()..start();
    await _player.play(
      SpeechReader(engine).read(
        text,
        voice: side.voice,
        speed: side.speed,
        steps: side.steps,
        pauses: pauses,
        crowd: crowdFor(side.model.voices, side.voice),
      ),
      onMade: (sentence) {
        side
          ..spoken += sentence.audio.duration
          ..madeIn += sentence.madeIn;
        notifyListeners();
      },
      onStart: (sentence) {
        side.firstSound ??= watch.elapsed;
        spoken = sentence;
        notifyListeners();
      },
      onWaited: (time) {
        side.waited += time;
        notifyListeners();
      },
    );
  }

  /// Opens the model, or takes it as it was left. Only the models the two
  /// sides use stay in memory.
  Future<SpeechEngine> _engine(SpeechModel model, String voice) async {
    String key(SpeechModel model) => '${model.id}/$threads';
    final wanted = {for (final side in sides) key(side.model)};
    for (final old in _engines.keys.toSet().difference(wanted)) {
      await _engines.remove(old)?.close();
    }
    final open = _engines[key(model)];
    if (open != null) return open;
    final engine = await SpeechEngine.open(
      model,
      store,
      pronouncers: pronouncers,
      threads: threads,
    );
    await engine.speak(_throwaway, voice: voice);
    return _engines[key(model)] = engine;
  }

  Future<void> stop() async {
    _stopping = true;
    await _player.stop();
  }
}

/// How many threads there are to choose from on this computer.
List<int> get threadChoices => [
  for (final count in [1, 2, 4, 8])
    if (count <= Platform.numberOfProcessors) count,
];
