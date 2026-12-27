import 'dart:math';
import 'dart:typed_data';

/// Picks the next sound from how likely the model finds each one, with the
/// settings its makers use. A little chance keeps the voice lively; always
/// taking the likeliest sounds flat.
class SoundPicker {
  SoundPicker(this._random);

  final Random _random;
  final _used = <int>{};

  static const _warmth = 0.8;
  static const _mostChoices = 1000;
  static const _likelihood = 0.95;

  /// Sounds already used are made less likely, so it doesn't get stuck.
  static const _repeated = 1.2;

  void use(int sound) => _used.add(sound);

  /// The next sound, given a score for each. The higher the likelier.
  int pick(Float32List scores) {
    final adjusted = Float64List.fromList(scores);
    for (final sound in _used) {
      final score = adjusted[sound];
      adjusted[sound] = score < 0 ? score * _repeated : score / _repeated;
    }
    var best = double.negativeInfinity;
    for (final score in adjusted) {
      best = max(best, score);
    }
    // Any less likely than this never makes it among the choices.
    final least = best - 20 * _warmth;
    final choices = [
      for (var i = 0; i < adjusted.length; i++)
        if (adjusted[i] >= least) i,
    ]..sort((a, b) => adjusted[b].compareTo(adjusted[a]));
    if (choices.length > _mostChoices) choices.length = _mostChoices;
    final weights = [
      for (final i in choices) exp((adjusted[i] - best) / _warmth),
    ];
    final total = weights.fold(0.0, (sum, weight) => sum + weight);
    var kept = 0.0;
    var count = 0;
    while (count < choices.length && kept < _likelihood * total) {
      kept += weights[count++];
    }
    var point = _random.nextDouble() * kept;
    for (var i = 0; i < count; i++) {
      point -= weights[i];
      if (point <= 0) {
        use(choices[i]);
        return choices[i];
      }
    }
    use(choices.first);
    return choices.first;
  }
}
