import 'package:flutter/material.dart';

import 'file_explorer_header.dart';
import 'file_explorer_status_view.dart';
import 'file_tree_view.dart';

class FileExplorerTreePanel extends StatelessWidget {
  const FileExplorerTreePanel({
    super.key,
    required this.isLoading,
    required this.empty,
    required this.emptyMessage,
    required this.title,
    required this.items,
    required this.currentPath,
    required this.onOpenFolder,
    required this.onNavigatePath,
    required this.onNavigateUp,
    required this.onFileTap,
    this.errorMessage,
    this.onRetry,
    this.trailing,
    this.progressMessage,
    this.displayNameFor,
    this.metadataBuilder,
    this.badgesBuilder,
    this.trailingBuilder,
    this.downloadedFiles = const {},
    this.audioWithLibrarySubtitles = const {},
    this.showDownloadedBadge = false,
    this.fadeDownloadedItems = false,
    this.rootLabel = '',
  });

  final bool isLoading;
  final bool empty;
  final String emptyMessage;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final String title;
  final Widget? trailing;
  final String? progressMessage;
  final List<dynamic> items;
  final String currentPath;
  final ValueChanged<String> onOpenFolder;
  final ValueChanged<String> onNavigatePath;
  final VoidCallback onNavigateUp;
  final String rootLabel;
  final FileTreeItemTap onFileTap;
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
    return FileExplorerStatusView(
      isLoading: isLoading,
      errorMessage: errorMessage,
      empty: empty,
      emptyMessage: emptyMessage,
      onRetry: onRetry,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FileExplorerHeader(
              title: title,
              trailing: trailing,
            ),
            if (progressMessage != null && progressMessage!.isNotEmpty)
              FileExplorerProgressBanner(message: progressMessage!),
            FileTreeView(
              items: items,
              currentPath: currentPath,
              onOpenFolder: onOpenFolder,
              onNavigatePath: onNavigatePath,
              onNavigateUp: onNavigateUp,
              rootLabel: rootLabel,
              onFileTap: onFileTap,
              displayNameFor: displayNameFor,
              metadataBuilder: metadataBuilder,
              badgesBuilder: badgesBuilder,
              trailingBuilder: trailingBuilder,
              downloadedFiles: downloadedFiles,
              audioWithLibrarySubtitles: audioWithLibrarySubtitles,
              showDownloadedBadge: showDownloadedBadge,
              fadeDownloadedItems: fadeDownloadedItems,
            ),
          ],
        ),
      ),
    );
  }
}
