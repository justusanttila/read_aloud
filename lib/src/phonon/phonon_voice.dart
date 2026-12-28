import 'dart:convert';
import 'dart:typed_data';

/// How many numbers Phonon knows each moment of a voice by.
const phononWidth = 512;

/// Throws a [FormatException] unless [file] is a voice as Phonon's makers give
/// it, for one that comes from the user.
void checkPhononVoice(Uint8List file) => _placeIn(file);

/// Where the numbers of the voice start in a safetensors [file], and how many
/// moments there are, a few hundred at most.
({int start, int frames}) _placeIn(Uint8List file) {
  try {
    final header = ByteData.sublistView(file).getUint64(0, Endian.little);
    final tensors =
        jsonDecode(utf8.decode(Uint8List.sublistView(file, 8, 8 + header)))
            as Map<String, dynamic>;
    final voice = tensors['speaker_wavs'] as Map<String, dynamic>;
    final shape = (voice['shape'] as List).cast<int>();
    final [from, to] = (voice['data_offsets'] as List).cast<int>();
    final frames = shape.last;
    final start = 8 + header + from;
    if (voice['dtype'] == 'F32' &&
        shape.length >= 2 &&
        shape[shape.length - 2] == phononWidth &&
        frames > 0 &&
        frames <= 1000 &&
        to - from == frames * phononWidth * 4 &&
        from >= 0 &&
        8 + header + to <= file.length) {
      return (start: start, frames: frames);
    }
  } catch (_) {
    // Some other file.
  }
  throw const FormatException('This file is not a Phonon voice.');
}

/// A voice as its makers publish it, in a safetensors [file], turned into what
/// the model takes in. Most voices are downloaded with this done.
///
/// [weights] is the model's own table for it, 512 by 512 numbers of which only
/// the upper two bytes are kept, as in the original model.
Float32List phononVoice(Uint8List file, Uint8List weights) {
  final (:start, :frames) = _placeIn(file);
  final values = ByteData.sublistView(file, start);
  final upper = ByteData.sublistView(weights);
  final table = Float32List(phononWidth * phononWidth);
  final bits = table.buffer.asUint32List();
  for (var i = 0; i < bits.length; i++) {
    bits[i] = upper.getUint16(i * 2, Endian.little) << 16;
  }
  // The file has all frames of the first number, then of the second.
  final result = Float32List(frames * phononWidth);
  final frame = Float32List(phononWidth);
  for (var at = 0; at < frames; at++) {
    for (var i = 0; i < phononWidth; i++) {
      frame[i] = values.getFloat32((i * frames + at) * 4, Endian.little);
    }
    for (var row = 0; row < phononWidth; row++) {
      var sum = 0.0;
      for (var i = 0; i < phononWidth; i++) {
        sum += table[row * phononWidth + i] * frame[i];
      }
      result[at * phononWidth + row] = sum;
    }
  }
  return result;
}
