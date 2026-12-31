import 'dart:async';
import 'dart:typed_data';

import 'speech_engine.dart';

/// Keeps the audio made last, so that going back, repeating a sentence or
/// skipping to one that was already made needs no waiting, and a service
/// isn't paid for it twice.
class SpeechMemory {
  SpeechMemory({this.maxBytes = 30000000});

  /// How much audio is kept: about ten minutes at the usual 24,000 samples a
  /// second.
  final int maxBytes;

  /// The one used last is at the end.
  final _kept = <Object, _Kept>{};
  int _bytes = 0;

  /// [maker], with its audio kept under [name]: the model's id, or anything
  /// else that tells its voices from those of another.
  ///
  /// With [oneAtATime] it is never asked for a second sentence before the
  /// first is done, which a model on the device needs. When a third is asked
  /// for, the one still waiting fails: whoever wanted it has moved on.
  SpeechMaker over(
    SpeechMaker maker, {
    required String name,
    bool oneAtATime = false,
  }) => _Remembering(this, maker, name, oneAtATime ? _OneAtATime() : null);

  /// Returns when nothing is being made any more.
  Future<void> settle() async {
    while (true) {
      final making = [
        for (final kept in _kept.values)
          if (kept.bytes == null) kept.audio,
      ];
      if (making.isEmpty) return;
      for (final audio in making) {
        try {
          await audio;
        } catch (_) {
          // Told to whoever asked for it.
        }
      }
    }
  }

  void clear() {
    _kept.clear();
    _bytes = 0;
  }

  Future<SpeechAudio?> _get(
    Object key,
    Future<SpeechAudio?> Function() make,
  ) async {
    final before = _kept.remove(key);
    if (before != null) {
      _kept[key] = before;
      return (await before.audio)?.unpacked;
    }
    final kept = _kept[key] = _Kept(
      make().then((audio) => audio == null ? null : _Packed(audio)),
    );
    try {
      final audio = await kept.audio;
      kept.bytes = audio?.samples.lengthInBytes ?? 0;
      if (identical(_kept[key], kept)) {
        _bytes += kept.bytes!;
        _trim();
      }
      return audio?.unpacked;
    } catch (_) {
      if (identical(_kept[key], kept)) _kept.remove(key);
      rethrow;
    }
  }

  void _trim() {
    for (final key in _kept.keys.toList()) {
      if (_bytes <= maxBytes) return;
      final bytes = _kept[key]!.bytes;
      if (bytes == null) continue;
      _kept.remove(key);
      _bytes -= bytes;
    }
  }
}

class _Kept {
  _Kept(this.audio);

  final Future<_Packed?> audio;

  /// Null while it is being made.
  int? bytes;
}

/// Audio in half the space, as fine as what is played.
class _Packed {
  _Packed(SpeechAudio audio)
    : samples = Int16List(audio.samples.length),
      sampleRate = audio.sampleRate {
    for (var i = 0; i < samples.length; i++) {
      samples[i] = (audio.samples[i].clamp(-1.0, 1.0) * 32767).round();
    }
  }

  final Int16List samples;
  final int sampleRate;

  SpeechAudio get unpacked {
    final loose = Float32List(samples.length);
    for (var i = 0; i < loose.length; i++) {
      loose[i] = samples[i] / 32767;
    }
    return SpeechAudio(loose, sampleRate);
  }
}

class _Remembering implements SpeechMaker {
  _Remembering(this._memory, this._maker, this._name, this._line);

  final SpeechMemory _memory;
  final SpeechMaker _maker;
  final String _name;
  final _OneAtATime? _line;

  @override
  bool get hasSpeed => _maker.hasSpeed;

  @override
  bool get stopsAtEllipsis => _maker.stopsAtEllipsis;

  @override
  bool get readsApart => _maker.readsApart;

  @override
  bool get readsPassages => _maker.readsPassages;

  @override
  bool get variesByTake => _maker.variesByTake;

  @override
  bool fits(String text, {required String voice}) =>
      _maker.fits(text, voice: voice);

  @override
  String soundOf(String text, {required String voice}) =>
      _maker.soundOf(text, voice: voice);

  @override
  bool remembers(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
  }) =>
      _memory
          ._kept[(
            _name,
            voice,
            hasSpeed ? speed : 1,
            steps,
            0,
            soundOf(text, voice: voice),
          )]
          ?.bytes !=
      null;

  @override
  Future<SpeechAudio?> speak(
    String text, {
    required String voice,
    double speed = 1,
    int? steps,
    int take = 0,
  }) {
    Future<SpeechAudio?> make() => _maker.speak(
      text,
      voice: voice,
      speed: speed,
      steps: steps,
      take: take,
    );
    final sound = soundOf(text, voice: voice);
    return _memory._get(
      (_name, voice, hasSpeed ? speed : 1, steps, take, sound),
      () {
        final line = _line;
        return line == null ? make() : line.run(make);
      },
    );
  }
}

class _OneAtATime {
  bool _busy = false;
  Completer<void>? _waiting;

  Future<T> run<T>(Future<T> Function() make) async {
    if (_busy) {
      _waiting?.completeError(StateError('Another sentence was asked for.'));
      await (_waiting = Completer<void>()).future;
    }
    _busy = true;
    try {
      return await make();
    } finally {
      final next = _waiting;
      _waiting = null;
      // It takes over at once, so nobody comes between.
      if (next == null) {
        _busy = false;
      } else {
        next.complete();
      }
    }
  }
}
