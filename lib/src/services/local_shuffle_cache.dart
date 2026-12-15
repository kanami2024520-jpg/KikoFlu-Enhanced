import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Disk cache for the full work list used by the LAN local-shuffle path.
///
/// Learning the list costs one paginated pass over `/api/works` (a few
/// hundred requests for a large library). Keeping the summaries on disk means
/// page flips and refreshes after that need no network at all.
class LocalShuffleCache {
  LocalShuffleCache._();

  static const Duration maxAge = Duration(days: 7);

  static Future<File> _fileFor(String scopeKey) async {
    final appCacheDir = await getApplicationCacheDirectory();
    final dir = Directory(p.join(appCacheDir.path, 'local_shuffle'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final hash = scopeKey.hashCode.toRadixString(16);
    return File(p.join(dir.path, 'works_$hash.json'));
  }

  /// Returns the cached works list, or null if missing/corrupt/expired.
  static Future<List<Map<String, dynamic>>?> load(String scopeKey) async {
    try {
      final file = await _fileFor(scopeKey);
      if (!await file.exists()) return null;
      final stat = await file.stat();
      if (DateTime.now().difference(stat.modified) > maxAge) {
        return null;
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      if (decoded['key'] != scopeKey) return null;
      final works = decoded['works'];
      if (works is! List) return null;
      return works
          .whereType<Map>()
          .map((w) => Map<String, dynamic>.from(w))
          .toList();
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(
    String scopeKey,
    List<Map<String, dynamic>> works,
  ) async {
    try {
      final file = await _fileFor(scopeKey);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode({
        'key': scopeKey,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'works': works,
      }));
      await tmp.rename(file.path);
    } catch (_) {
      // Best effort: the next refresh will simply re-learn the list.
    }
  }

  static Future<void> clear(String scopeKey) async {
    try {
      final file = await _fileFor(scopeKey);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}
