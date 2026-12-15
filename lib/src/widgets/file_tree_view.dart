import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../utils/file_icon_utils.dart';
import '../utils/file_tree_utils.dart';
import '../utils/snackbar_util.dart';

typedef FileTreeDisplayNameBuilder = String Function(String originalTitle);
typedef FileTreeItemTap = void Function(
  dynamic item,
  String displayTitle,
  String parentPath,
);
typedef FileTreeMetadataBuilder = Widget? Function(
  BuildContext context,
  FileTreeEntry entry,
);
typedef FileTreeTrailingBuilder = Widget? Function(
  BuildContext context,
  FileTreeEntry entry,
);
typedef FileTreeBadgesBuilder = Widget? Function(
  BuildContext context,
  FileTreeEntry entry,
);

class FileTreeEntry {
  const FileTreeEntry({
    required this.item,
    required this.parentPath,
    required this.itemPath,
    required this.originalTitle,
    required this.displayTitle,
    required this.isFolder,
    required this.children,
  });

  final dynamic item;
  final String parentPath;
  final String itemPath;
  final String originalTitle;
  final String displayTitle;
  final bool isFolder;
  final List<dynamic>? children;
}

/// Yazi-style single-folder browser: shows only the children of [currentPath]
/// and a clickable breadcrumb above the list.
class FileTreeView extends StatelessWidget {
  const FileTreeView({
    super.key,
    required this.items,
    required this.currentPath,
    required this.onOpenFolder,
    required this.onNavigatePath,
    required this.onNavigateUp,
    required this.onFileTap,
    this.rootLabel = '',
    this.displayNameFor,
    this.metadataBuilder,
    this.badgesBuilder,
    this.trailingBuilder,
    this.downloadedFiles = const {},
    this.audioWithLibrarySubtitles = const {},
    this.showDownloadedBadge = false,
    this.fadeDownloadedItems = false,
  });

  final List<dynamic> items;
  final String currentPath;
  final ValueChanged<String> onOpenFolder;
  final ValueChanged<String> onNavigatePath;
  final VoidCallback onNavigateUp;
  final FileTreeItemTap onFileTap;
  final String rootLabel;
  final FileTreeDisplayNameBuilder? displayNameFor;
  final FileTreeMetadataBuilder? metadataBuilder;
  final FileTreeBadgesBuilder? badgesBuilder;
  final FileTreeTrailingBuilder? trailingBuilder;
  final Map<String, bool> downloadedFiles;
  final Set<String> audioWithLibrarySubtitles;
  final bool showDownloadedBadge;
  final bool fadeDownloadedItems;

  @override
  Widget build(BuildContext context) {
    final currentItems = FileTreeUtils.folderPathExists(items, currentPath)
        ? FileTreeUtils.findFolderChildren(items, currentPath)
        : items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildBreadcrumb(context),
        if (currentItems.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                Localizations.localeOf(context).languageCode == 'zh'
                    ? '此文件夹为空'
                    : 'This folder is empty',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
          )
        else
          ..._buildEntries(context, currentItems, currentPath),
      ],
    );
  }

  Widget _buildBreadcrumb(BuildContext context) {
    final segments = currentPath.isEmpty ? const <String>[] : currentPath.split('/');
    final rootText = rootLabel.isNotEmpty
        ? rootLabel
        : S.of(context).resourceFiles;
    final crumbs = <Widget>[];
    crumbs.add(_crumb(context, rootText, '', isCurrent: segments.isEmpty));
    for (var i = 0; i < segments.length; i++) {
      final segment = segments[i];
      final path = segments.sublist(0, i + 1).join('/');
      crumbs.add(Icon(
        Icons.chevron_right,
        size: 16,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ));
      crumbs.add(_crumb(
        context,
        displayNameFor?.call(segment) ?? segment,
        path,
        isCurrent: i == segments.length - 1,
      ));
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          if (currentPath.isNotEmpty)
            IconButton(
              tooltip: Localizations.localeOf(context).languageCode == 'zh'
                  ? '返回上一级'
                  : 'Up one folder',
              icon: const Icon(Icons.arrow_back, size: 18),
              visualDensity: VisualDensity.compact,
              onPressed: onNavigateUp,
            ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: crumbs),
            ),
          ),
        ],
      ),
    );
  }

  Widget _crumb(
    BuildContext context,
    String label,
    String path, {
    required bool isCurrent,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => onNavigatePath(path),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
            color: isCurrent ? colorScheme.onSurface : colorScheme.primary,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildEntries(
    BuildContext context,
    List<dynamic> currentItems,
    String parentPath,
  ) {
    final widgets = <Widget>[];
    for (final item in currentItems) {
      final originalTitle = FileTreeUtils.titleOf(
        item,
        defaultValue: S.of(context).unknown,
      );
      final itemPath = FileTreeUtils.itemPath(parentPath, item);
      final entry = FileTreeEntry(
        item: item,
        parentPath: parentPath,
        itemPath: itemPath,
        originalTitle: originalTitle,
        displayTitle: displayNameFor?.call(originalTitle) ?? originalTitle,
        isFolder: FileTreeUtils.isFolder(item),
        children: FileTreeUtils.childrenOf(item),
      );

      widgets.add(_FileTreeRow(
        entry: entry,
        metadata: metadataBuilder?.call(context, entry),
        badges: badgesBuilder?.call(context, entry),
        trailing: trailingBuilder?.call(context, entry),
        downloaded: _isDownloaded(entry),
        showDownloadedBadge: showDownloadedBadge,
        fadeDownloadedItems: fadeDownloadedItems,
        hasLibrarySubtitle:
            audioWithLibrarySubtitles.contains(entry.originalTitle),
        onOpenFolder: onOpenFolder,
        onFileTap: onFileTap,
      ));
    }
    return widgets;
  }

  bool _isDownloaded(FileTreeEntry entry) {
    if (entry.isFolder) return false;

    final hash = FileTreeUtils.property(entry.item, 'hash')?.toString();
    return hash != null && (downloadedFiles[hash] ?? false);
  }
}

class _FileTreeRow extends StatelessWidget {
  const _FileTreeRow({
    required this.entry,
    required this.metadata,
    required this.badges,
    required this.trailing,
    required this.downloaded,
    required this.showDownloadedBadge,
    required this.fadeDownloadedItems,
    required this.hasLibrarySubtitle,
    required this.onOpenFolder,
    required this.onFileTap,
  });

  final FileTreeEntry entry;
  final Widget? metadata;
  final Widget? badges;
  final Widget? trailing;
  final bool downloaded;
  final bool showDownloadedBadge;
  final bool fadeDownloadedItems;
  final bool hasLibrarySubtitle;
  final ValueChanged<String> onOpenFolder;
  final FileTreeItemTap onFileTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        if (entry.isFolder) {
          onOpenFolder(entry.itemPath);
        } else {
          onFileTap(entry.item, entry.displayTitle, entry.parentPath);
        }
      },
      onLongPress: () {
        Clipboard.setData(ClipboardData(text: entry.displayTitle));
        SnackBarUtil.showSuccess(
          context,
          S.of(context).copiedName(entry.displayTitle),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: entry.isFolder
                  ? const Icon(Icons.keyboard_arrow_right, size: 20)
                  : const SizedBox.shrink(),
            ),
            const SizedBox(width: 8),
            _FileTreeIcon(
              entry: entry,
              downloaded: downloaded,
              showDownloadedBadge: showDownloadedBadge,
              hasLibrarySubtitle: hasLibrarySubtitle,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Opacity(
                opacity: fadeDownloadedItems && downloaded ? 0.5 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            entry.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                        if (!entry.isFolder && badges != null) ...[
                          const SizedBox(width: 6),
                          badges!,
                        ],
                      ],
                    ),
                    if (metadata != null) metadata!,
                  ],
                ),
              ),
            ),
            if (entry.isFolder) ...[
              _FolderCount(entry: entry),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ] else ...[
              const SizedBox(width: 8),
              trailing ?? const SizedBox.shrink(),
            ],
          ],
        ),
      ),
    );
  }
}

class _FileTreeIcon extends StatelessWidget {
  const _FileTreeIcon({
    required this.entry,
    required this.downloaded,
    required this.showDownloadedBadge,
    required this.hasLibrarySubtitle,
  });

  final FileTreeEntry entry;
  final bool downloaded;
  final bool showDownloadedBadge;
  final bool hasLibrarySubtitle;

  @override
  Widget build(BuildContext context) {
    final fileMap = _asFileMap(entry.item);

    return SizedBox(
      width: 24,
      height: 24,
      child: Stack(
        children: [
          Icon(
            FileIconUtils.getFileIconFromMap(fileMap),
            color: FileIconUtils.getFileIconColorFromMap(fileMap),
            size: 24,
          ),
          if (showDownloadedBadge && downloaded)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_circle,
                  color: Colors.green[600],
                  size: 13,
                ),
              ),
            ),
          if (FileIconUtils.isAudioFile(fileMap) && hasLibrarySubtitle)
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.subtitles,
                  color: Colors.blue[600],
                  size: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FolderCount extends StatelessWidget {
  const _FolderCount({required this.entry});

  final FileTreeEntry entry;

  @override
  Widget build(BuildContext context) {
    final children = entry.children;
    if (!entry.isFolder || children == null) {
      return const SizedBox.shrink();
    }

    return Text(
      S.of(context).nItems(children.length),
      style: TextStyle(
        fontSize: 12,
        color: Colors.grey[600],
      ),
    );
  }
}

Map<String, dynamic> _asFileMap(dynamic item) {
  if (item is Map<String, dynamic>) return item;
  if (item is Map) return item.cast<String, dynamic>();

  return {
    'type': FileTreeUtils.typeOf(item),
    'title': FileTreeUtils.titleOf(item),
    'hash': FileTreeUtils.property(item, 'hash'),
  };
}
