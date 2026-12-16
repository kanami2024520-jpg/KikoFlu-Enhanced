import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/work.dart';
import '../providers/auth_provider.dart';
import '../providers/random_listen_provider.dart';
import '../services/storage_service.dart';
import 'work_detail_screen.dart';
import '../widgets/image_gallery_screen.dart';

String _t(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

class RandomListenScreen extends ConsumerStatefulWidget {
  const RandomListenScreen({super.key});

  @override
  ConsumerState<RandomListenScreen> createState() => _RandomListenScreenState();
}

class _RandomListenScreenState extends ConsumerState<RandomListenScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(randomListenProvider.notifier).ensureLoaded();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(randomListenProvider);
    final auth = ref.watch(authProvider.select(
      (value) => (host: value.host ?? '', token: value.token ?? ''),
    ));
    final work = state.current;

    return Scaffold(
      appBar: AppBar(
        title: Text(_t(context, '随心听', 'Random pick')),
        actions: [
          IconButton(
            tooltip: _t(context, '垃圾桶', 'Trash'),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const RandomListenTrashScreen()),
              );
            },
            icon: Badge(
              isLabelVisible: state.trash.isNotEmpty,
              label: Text('${state.trash.length}'),
              child: const Icon(Icons.delete_outline),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableWidth = math.max(0.0, constraints.maxWidth - 40);
            final panelWidth = availableWidth.clamp(240.0, 560.0).toDouble();
            final availableHeight = math.max(0.0, constraints.maxHeight - 40);
            final coverSize = math
                .min(panelWidth * 0.72, availableHeight * 0.55)
                .clamp(200.0, 420.0)
                .toDouble();
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: panelWidth),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: _buildBody(
                    context,
                    state,
                    work,
                    auth.host,
                    auth.token,
                    coverSize,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _chooseTagPreference(BuildContext context, String tagName) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) {
        final state = ref.read(randomListenProvider);
        final liked = state.likedTags.contains(tagName);
        final disliked = state.dislikedTags.contains(tagName);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _t(sheetContext, '标签：$tagName', 'Tag: $tagName'),
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              ListTile(
                leading: Icon(
                  liked ? Icons.check_circle : Icons.thumb_up,
                  color: Colors.red,
                ),
                title: Text(_t(sheetContext, '喜欢（红色）', 'Like (red)')),
                onTap: () => Navigator.pop(sheetContext, 'like'),
              ),
              ListTile(
                leading: Icon(
                  disliked ? Icons.check_circle : Icons.thumb_down,
                  color: Colors.green,
                ),
                title: Text(_t(sheetContext, '不喜欢（绿色）', 'Dislike (green)')),
                onTap: () => Navigator.pop(sheetContext, 'dislike'),
              ),
              if (liked || disliked)
                ListTile(
                  leading: const Icon(Icons.clear),
                  title: Text(_t(sheetContext, '取消标记', 'Clear')),
                  onTap: () => Navigator.pop(sheetContext, 'clear'),
                ),
            ],
          ),
        );
      },
    );
    if (choice == null) return;
    await ref
        .read(randomListenProvider.notifier)
        .setTagPreference(tagName, choice == 'clear' ? null : choice);
  }

  Widget _buildBody(
    BuildContext context,
    RandomListenState state,
    Work? work,
    String host,
    String token,
    double coverSize,
  ) {
    if (work == null) {
      if (state.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 56,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              state.error ?? _t(context, '暂时没有可抽取的作品', 'No works to pick'),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => ref.read(randomListenProvider.notifier).next(),
              icon: const Icon(Icons.refresh),
              label: Text(_t(context, '重试', 'Retry')),
            ),
          ],
        ),
      );
    }

    final theme = Theme.of(context);
    final tags = work.tags ?? const [];
    final vas = work.vas ?? const [];
    final coverUrl = work.getCoverImageUrl(host, token: token);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.isLoading) const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 6),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: GestureDetector(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ImageGalleryScreen(
                        images: [
                          {'url': coverUrl, 'title': work.title, 'hash': ''},
                        ],
                        workId: work.id,
                      ),
                    ),
                  );
                },
                child: CachedNetworkImage(
                imageUrl: coverUrl,
                httpHeaders: StorageService.serverCookieHeaders,
                width: coverSize,
                height: coverSize,
                fit: BoxFit.cover,
                placeholder: (_, __) => Container(
                  width: coverSize,
                  height: coverSize,
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: const Center(child: CircularProgressIndicator()),
                ),
                errorWidget: (_, __, ___) => Container(
                  width: coverSize,
                  height: coverSize,
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.music_note, size: 64),
                ),
              ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    work.displayId,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    work.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if ((work.name ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      work.name!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (vas.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: vas
                          .map((va) => Chip(
                                avatar: Icon(
                                  Icons.mic,
                                  size: 15,
                                  color: theme.colorScheme.secondary,
                                ),
                                label: Text(
                                  'CV · ${va.name}',
                                  style: TextStyle(
                                    color: theme.colorScheme.secondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                backgroundColor: theme
                                    .colorScheme.secondaryContainer
                                    .withValues(alpha: 0.55),
                                side: BorderSide(
                                  color: theme.colorScheme.secondary
                                      .withValues(alpha: 0.45),
                                ),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ))
                          .toList(),
                    ),
                  ],
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: tags.map((tag) {
                        final liked = state.likedTags.contains(tag.name);
                        final disliked = state.dislikedTags.contains(tag.name);
                        final color = liked
                            ? Colors.red
                            : disliked
                                ? Colors.green
                                : null;
                        return ActionChip(
                          label: Text(
                            tag.name,
                            style: color == null
                                ? null
                                : TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w600,
                                  ),
                          ),
                          avatar: color == null
                              ? null
                              : Icon(
                                  liked
                                      ? Icons.thumb_up
                                      : Icons.thumb_down,
                                  size: 16,
                                  color: color,
                                ),
                          backgroundColor: color?.withValues(alpha: 0.12),
                          side: BorderSide(
                            color: color ?? theme.colorScheme.outlineVariant,
                          ),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onPressed: () => _chooseTagPreference(context, tag.name),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      if (work.rateAverage != null)
                        Text(
                          '★ ${work.rateAverage!.toStringAsFixed(2)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (work.release != null)
                        Text(work.release!, style: theme.textTheme.bodySmall),
                      if (work.dlCount != null)
                        Text(
                          _t(context, '销量 ${work.dlCount}', 'Sales ${work.dlCount}'),
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: state.isLoading
                      ? null
                      : () => ref
                          .read(randomListenProvider.notifier)
                          .skipCurrent(),
                  icon: const Icon(Icons.refresh),
                  label: Text(_t(context, '下一个', 'Next')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    final notifier = ref.read(randomListenProvider.notifier);
                    await notifier.recordAcceptedWork(work);
                    if (!context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WorkDetailScreen(work: work),
                      ),
                    );
                    await notifier.refreshTasteProfileFromServer();
                  },
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(_t(context, '就它了', 'Pick')),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  onPressed: () async {
                    final trashed = await ref
                        .read(randomListenProvider.notifier)
                        .moveCurrentToTrash();
                    if (trashed == null || !mounted) return;
                    final messenger = ScaffoldMessenger.of(context);
                    messenger.hideCurrentSnackBar();
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(_t(context, '已丢进随心听垃圾桶', 'Moved to trash')),
                        action: SnackBarAction(
                          label: _t(context, '撤销', 'Undo'),
                          onPressed: () => ref
                              .read(randomListenProvider.notifier)
                              .restoreWork(trashed),
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: Text(_t(context, '垃圾桶', 'Trash')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RandomListenTrashScreen extends ConsumerStatefulWidget {
  const RandomListenTrashScreen({super.key});

  @override
  ConsumerState<RandomListenTrashScreen> createState() =>
      _RandomListenTrashScreenState();
}

class _RandomListenTrashScreenState
    extends ConsumerState<RandomListenTrashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(randomListenProvider.notifier).ensureLoaded();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(randomListenProvider);
    final auth = ref.watch(authProvider.select(
      (value) => (host: value.host ?? '', token: value.token ?? ''),
    ));
    final trash = state.trash;
    return Scaffold(
      appBar: AppBar(
        title: Text(_t(context, '随心听垃圾桶', 'Random pick trash')),
        actions: [
          if (trash.isNotEmpty)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: Text(_t(context, '清空垃圾桶？', 'Empty trash?')),
                    content: Text(_t(context, '清空后这些作品不会恢复。', 'These works cannot be restored afterwards.')),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: Text(_t(context, '取消', 'Cancel')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: Text(_t(context, '清空', 'Empty')),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref.read(randomListenProvider.notifier).clearTrash();
                }
              },
              child: Text(_t(context, '清空', 'Empty')),
            ),
        ],
      ),
      body: trash.isEmpty
          ? Center(child: Text(_t(context, '垃圾桶是空的', 'Trash is empty')))
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: trash.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final work = trash[index];
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: CachedNetworkImage(
                        imageUrl:
                            work.getCoverImageUrl(auth.host, token: auth.token),
                        httpHeaders: StorageService.serverCookieHeaders,
                        width: 96,
                        height: 96,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          width: 96,
                          height: 96,
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                          child: const Icon(Icons.music_note, size: 40),
                        ),
                      ),
                    ),
                    title: Text(
                      work.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(work.displayId),
                    trailing: IconButton(
                      tooltip: _t(context, '恢复', 'Restore'),
                      icon: const Icon(Icons.restore),
                      onPressed: () => ref
                          .read(randomListenProvider.notifier)
                          .restoreWork(work),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
