import 'dart:math';

/// Local Fisher-Yates shuffle for Kikoeru servers on the LAN.
///
/// The server's own random order is `ORDER BY id % seed`, which is neither
/// uniform nor independent between refreshes. For local servers we learn the
/// full works list once (cached on disk), then shuffle it locally with a
/// CSPRNG so every refresh is a fresh, complete permutation and page flips
/// slice that permutation without any extra network traffic.
class LocalShuffle {
  LocalShuffle._();

  static final Random _random = Random.secure();

  /// Returns a shuffled copy of [ids] (works are unique by id in Kikoeru).
  static List<int> shuffled(List<int> ids) {
    final result = List<int>.of(ids);
    for (var i = result.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = result[i];
      result[i] = result[j];
      result[j] = tmp;
    }
    return result;
  }

  /// Slices page [page] (1-based) of [pageSize] items out of [order].
  static List<int> pageSlice(
    List<int> order, {
    required int page,
    required int pageSize,
  }) {
    final start = (page - 1) * pageSize;
    if (start >= order.length) return const [];
    final end = (start + pageSize).clamp(0, order.length);
    return order.sublist(start, end);
  }
}
