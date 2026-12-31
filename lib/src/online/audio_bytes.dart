import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

import '../speech_engine.dart' show SpeechAudio;

/// The audio in a service's answer: a WAV or MP3 file, or bare 16-bit
/// samples, [bareRate] a second unless the answer says so itself. Throws a
/// [FormatException] when it is none of them.
Future<SpeechAudio> audioOf(
  Uint8List bytes, {
  ContentType? contentType,
  int bareRate = 24000,
}) async {
  bool starts(String mark, [int at = 0]) =>
      bytes.length >= at + mark.length &&
      String.fromCharCodes(bytes, at, at + mark.length) == mark;
  if (starts('RIFF') && starts('WAVE', 8)) return _wav(bytes);
  final type = contentType?.mimeType ?? '';
  if (starts('ID3') || type == 'audio/mpeg' || type == 'audio/mp3') {
    return _mp3(bytes);
  }
  if (bytes.length < 2 || type.startsWith('text/')) {
    throw const FormatException('No audio');
  }
  final parameters = contentType?.parameters ?? const {};
  final rate = int.tryParse(
    parameters['rate'] ?? parameters['sample_rate'] ?? '',
  );
  return _samples(
    ByteData.sublistView(bytes),
    rate ?? bareRate,
    channels: int.tryParse(parameters['channels'] ?? '') ?? 1,
  );
}

/// The sound in a WAV or MP3 [file] of the user's. Throws a [FormatException]
/// when it is neither.
Future<SpeechAudio> readRecording(Uint8List file) {
  bool starts(List<int> mark) =>
      file.length > mark.length &&
      [
        for (var i = 0; i < mark.length; i++) i,
      ].every((i) => file[i] == mark[i]);
  // Without a title an MP3 file starts with its first frame.
  final isMp3 =
      starts('ID3'.codeUnits) ||
      (starts([0xFF]) && file.length > 2 && file[1] & 0xE6 == 0xE2);
  if (!isMp3 && !starts('RIFF'.codeUnits)) {
    throw const FormatException('Not a WAV or MP3 file');
  }
  return audioOf(
    file,
    contentType: isMp3 ? ContentType('audio', 'mpeg') : ContentType.text,
  );
}

SpeechAudio _wav(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int? rate;
  var (kind, channels, bits) = (1, 1, 16);
  var at = 12;
  while (at + 8 <= bytes.length) {
    final name = String.fromCharCodes(bytes, at, at + 4);
    final start = at + 8;
    // A file that was sent while it was made doesn't know its own length.
    final length = data
        .getUint32(at + 4, Endian.little)
        .clamp(0, bytes.length - start);
    if (name == 'fmt ' && length >= 16) {
      kind = data.getUint16(start, Endian.little);
      channels = data.getUint16(start + 2, Endian.little);
      rate = data.getUint32(start + 4, Endian.little);
      bits = data.getUint16(start + 14, Endian.little);
      // The longer header names the kind further on.
      if (kind == 0xFFFE && length >= 26) {
        kind = data.getUint16(start + 24, Endian.little);
      }
    } else if (name == 'data') {
      if (rate == null || rate == 0 || channels == 0) break;
      return _samples(
        ByteData.sublistView(data, start, start + length),
        rate,
        channels: channels,
        float: kind == 3,
        bits: bits,
      );
    }
    at = start + length + (length.isOdd ? 1 : 0);
  }
  throw const FormatException('A WAV file without samples');
}

/// The first channel of [data].
SpeechAudio _samples(
  ByteData data,
  int rate, {
  int channels = 1,
  bool float = false,
  int bits = 16,
}) {
  final double Function(int at) read = switch ((float, bits)) {
    (false, 16) => (at) => data.getInt16(at, Endian.little) / 32768,
    (false, 24) =>
      (at) =>
          (data.getInt8(at + 2) * 65536 + data.getUint16(at, Endian.little)) /
          8388608,
    (false, 32) => (at) => data.getInt32(at, Endian.little) / 2147483648,
    (true, 32) => (at) => data.getFloat32(at, Endian.little),
    _ => throw const FormatException('An unknown kind of samples'),
  };
  final step = bits ~/ 8 * channels;
  final samples = Float32List(data.lengthInBytes ~/ step);
  for (var i = 0; i < samples.length; i++) {
    samples[i] = read(i * step);
  }
  return SpeechAudio(samples, rate);
}

Future<SpeechAudio> _mp3(Uint8List bytes) async {
  final (:rate, :samples) = mp3Length(bytes);
  if (samples == 0) throw const FormatException('An MP3 file without sound');
  try {
    // Asked for as many as there are, it gives every sample.
    return SpeechAudio(
      await SoLoud.instance.readSamplesFromMem(bytes, samples),
      rate,
    );
  } on SoLoudException catch (error) {
    throw FormatException('$error');
  }
}

const _rates = [44100, 48000, 32000];
const _bitrates = [
  // MPEG 1
  [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
  // MPEG 2 and 2.5
  [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
];

/// How many samples a channel of an MP3 file has, counted from its frames,
/// and how many there are in a second.
({int rate, int samples}) mp3Length(Uint8List bytes) {
  var at = 0;
  if (bytes.length > 10 && String.fromCharCodes(bytes, 0, 3) == 'ID3') {
    // Its length has seven bits to the byte.
    at =
        10 +
        (bytes[6] << 21 | bytes[7] << 14 | bytes[8] << 7 | bytes[9]) +
        (bytes[5] & 0x10 != 0 ? 10 : 0);
  }
  var (rate, samples) = (0, 0);
  while (at + 4 <= bytes.length) {
    final (b1, b2) = (bytes[at + 1], bytes[at + 2]);
    final version = b1 >> 3 & 3; // 3 is MPEG 1, 2 MPEG 2, 0 MPEG 2.5
    final (bitrate, frequency) = (b2 >> 4, b2 >> 2 & 3);
    final isFrame =
        bytes[at] == 0xFF &&
        b1 & 0xE0 == 0xE0 &&
        version != 1 &&
        b1 >> 1 & 3 == 1 && // Layer III
        bitrate != 0 &&
        bitrate != 15 &&
        frequency != 3;
    if (!isFrame) {
      at++;
      continue;
    }
    final first = version == 3;
    final frameRate = _rates[frequency] >> (first ? 0 : (version == 2 ? 1 : 2));
    if (rate == 0) rate = frameRate;
    samples += first ? 1152 : 576;
    at +=
        (first ? 144 : 72) *
            _bitrates[first ? 0 : 1][bitrate] *
            1000 ~/
            frameRate +
        (b2 >> 1 & 1);
  }
  return (rate: rate, samples: samples);
}
