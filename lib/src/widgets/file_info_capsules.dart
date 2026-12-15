import 'package:flutter/material.dart';

import '../services/file_size_resolver.dart';
import '../utils/string_utils.dart';

/// Compact pills shown on the right side of a file tree row.
class FileInfoCapsules extends StatelessWidget {
  const FileInfoCapsules({
    super.key,
    this.sizeBytes,
    this.duration,
    this.isMedia = false,
  });

  final int? sizeBytes;
  final dynamic duration;
  final bool isMedia;

  @override
  Widget build(BuildContext context) {
    final sizeText = FileSizeResolver.formatBytes(sizeBytes);
    final durationText =
        isMedia ? formatDurationSeconds(duration, padHours: false) : '';
    if (sizeText.isEmpty && durationText.isEmpty) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (sizeText.isNotEmpty)
          _Capsule(label: sizeText, colorScheme: colorScheme),
        if (sizeText.isNotEmpty && durationText.isNotEmpty)
          const SizedBox(width: 6),
        if (durationText.isNotEmpty)
          _Capsule(label: durationText, colorScheme: colorScheme),
      ],
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.label, required this.colorScheme});

  final String label;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: colorScheme.onSurfaceVariant,
          height: 1.1,
        ),
      ),
    );
  }
}
