import 'package:flutter/material.dart';

import '../services/file_size_resolver.dart';
import '../utils/string_utils.dart';

/// Compact rounded-rectangle info capsules shown immediately after a file name.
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
          _Capsule(
            label: sizeText,
            backgroundColor: colorScheme.primaryContainer,
            foregroundColor: colorScheme.onPrimaryContainer,
          ),
        if (sizeText.isNotEmpty && durationText.isNotEmpty)
          const SizedBox(width: 5),
        if (durationText.isNotEmpty)
          _Capsule(
            label: durationText,
            backgroundColor: colorScheme.tertiaryContainer,
            foregroundColor: colorScheme.onTertiaryContainer,
          ),
      ],
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          color: foregroundColor,
          height: 1.15,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
