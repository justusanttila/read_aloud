import 'dart:typed_data';

import 'speech_engine.dart';

/// [audio] as a 16-bit WAV file, which any player takes. [pauseAfter] adds
/// that much silence to the end.
Uint8List wavBytes(SpeechAudio audio, {Duration pauseAfter = Duration.zero}) {
  final rate = audio.sampleRate;
  final silent =
      pauseAfter.inMicroseconds * rate ~/ Duration.microsecondsPerSecond;
  final dataBytes = (audio.samples.length + silent) * 2;
  final bytes = ByteData(44 + dataBytes);
  void tag(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      bytes.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  bytes.setUint32(4, 36 + dataBytes, Endian.little);
  tag(8, 'WAVEfmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, rate, Endian.little);
  bytes.setUint32(28, rate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  bytes.setUint32(40, dataBytes, Endian.little);
  var offset = 44;
  for (final sample in audio.samples) {
    bytes.setInt16(
      offset,
      (sample.clamp(-1.0, 1.0) * 32767).round(),
      Endian.little,
    );
    offset += 2;
  }
  return bytes.buffer.asUint8List();
}
