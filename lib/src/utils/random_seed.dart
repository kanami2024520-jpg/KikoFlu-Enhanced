import 'dart:math';

/// Generates seeds for Kikoeru's `order=random` sorting.
///
/// The server implements random order as `ORDER BY id % seed`. Small seeds
/// put works into a few contiguous buckets, while seeds larger than the id
/// range barely wrap and end up almost sorted. A prime seed in a moderate
/// range scatters ids well and gives a different order on every refresh.
/// Using a CSPRNG avoids the short cycles of timestamp-based seeds.
class RandomSeed {
  RandomSeed._();

  static final Random _random = Random.secure();
  static int? _last;

  static const int _min = 1009;
  static const int _max = 99991;

  /// Returns a new prime seed, different from the previous one.
  static int next() {
    for (var attempt = 0; attempt < 64; attempt++) {
      final candidate = _randomPrime();
      if (candidate != _last) {
        _last = candidate;
        return candidate;
      }
    }
    return _max;
  }

  static int _randomPrime() {
    while (true) {
      final value = _min + _random.nextInt(_max - _min + 1);
      if (value.isOdd && _isPrime(value)) {
        return value;
      }
    }
  }

  static bool _isPrime(int n) {
    if (n < 2) return false;
    if (n == 2) return true;
    if (n.isEven) return false;
    for (var d = 3; d * d <= n; d += 2) {
      if (n % d == 0) return false;
    }
    return true;
  }
}
