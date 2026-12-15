import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

const List<String> _fallbackSystemFonts = [
  'Noto Sans CJK SC',
  'Noto Sans CJK TC',
  'Noto Sans CJK JP',
  'Source Han Sans SC',
  'Source Han Sans TC',
  'WenQuanYi Micro Hei',
  'Droid Sans Fallback',
  'Microsoft YaHei',
  'PingFang SC',
  'Hiragino Sans',
  'DejaVu Sans',
  'Liberation Sans',
];

Future<List<String>> loadSystemFontFamilies() async {
  if (Platform.isLinux || Platform.isMacOS) {
    try {
      final result = await Process.run(
        'fc-list',
        const [':', 'family'],
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
      );
      if (result.exitCode == 0) {
        final families = <String>{};
        for (final line in (result.stdout as String).split('\n')) {
          for (final part in line.split(',')) {
            final name = part.trim();
            if (name.isNotEmpty && !name.startsWith('.') && name.length <= 80) {
              families.add(name);
            }
          }
        }
        if (families.isNotEmpty) {
          final sorted = families.toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
          return sorted;
        }
      }
    } catch (_) {
      // Fall back to a small built-in list when fc-list is unavailable.
    }
  }
  return List.unmodifiable(_fallbackSystemFonts);
}

final systemFontFamiliesProvider = FutureProvider<List<String>>((ref) async {
  return loadSystemFontFamilies();
});
