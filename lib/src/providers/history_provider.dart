import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/work.dart';
import '../models/history_record.dart';
import '../models/audio_track.dart';
import '../services/history_database.dart';
import '../services/audio_player_service.dart' as import_service;
import '../services/log_service.dart';
import '../services/playback_history_service.dart';
import '../services/history_sync_service.dart';
import 'auth_provider.dart';
import '../utils/paged_collection.dart';

class HistoryState {
  final List<HistoryRecord> records;
  final bool isLoading;
  final int currentPage;
  final int totalCount;
  final int pageSize;
  final bool hasMore;
  final bool isRefreshing;
  final bool isLoadingMore;
  final String? error;
  final String? loadMoreError;

  const HistoryState({
    this.records = const [],
    this.isLoading = false,
    this.currentPage = 1,
    this.totalCount = 0,
    this.pageSize = 20,
    this.hasMore = true,
    this.isRefreshing = false,
    this.isLoadingMore = false,
    this.error,
    this.loadMoreError,
  });

  HistoryState copyWith({
    List<HistoryRecord>? records,
    bool? isLoading,
    int? currentPage,
    int? totalCount,
    int? pageSize,
    bool? hasMore,
    bool? isRefreshing,
    bool? isLoadingMore,
    String? error,
    String? loadMoreError,
  }) {
    return HistoryState(
      records: records ?? this.records,
      isLoading: isLoading ?? this.isLoading,
      currentPage: currentPage ?? this.currentPage,
      totalCount: totalCount ?? this.totalCount,
      pageSize: pageSize ?? this.pageSize,
      hasMore: hasMore ?? this.hasMore,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: error,
      loadMoreError: loadMoreError,
    );
  }
}

final historyProvider =
    StateNotifierProvider<HistoryNotifier, HistoryState>((ref) {
  final notifier = HistoryNotifier(ref);
  ref.listen<AuthState>(authProvider, (previous, next) {
    if (previous?.host != next.host ||
        previous?.currentUser?.name != next.currentUser?.name) {
      unawaited(notifier.onSyncTargetChanged());
    }
  });
  return notifier;
});

class HistoryNotifier extends StateNotifier<HistoryState> {
  // ignore: unused_field - kept for potential future use with Ref
  final Ref _ref;

  HistoryNotifier(this._ref) : super(const HistoryState()) {
    _ensureSyncConfigured();
    _lastSyncOwner = HistorySyncService.instance.ownerKey;
    load(refresh: true);
    _initHistoryUpdateListener();
    _initSyncListener();
    unawaited(_syncFromServer(force: false));
  }

  /// authProvider may not have been listened to yet if this provider is first
  /// read on the history screen, so configure the sync target from the current
  /// auth state if needed.
  void _ensureSyncConfigured() {
    if (HistorySyncService.instance.ownerKey != null) return;
    final auth = _ref.read(authProvider);
    final name = auth.currentUser?.name ?? '';
    final api = _ref.read(kikoeruApiServiceProvider);
    HistorySyncService.instance.configure(
      api,
      host: auth.host,
      username: name,
      isGuest: name == 'guest' || auth.currentUser?.group == 'guest',
    );
  }

  StreamSubscription? _historyUpdateSubscription;
  StreamSubscription? _syncSubscription;
  String? _lastSyncOwner;

  void _initSyncListener() {
    _syncSubscription =
        HistorySyncService.instance.historyChangedStream.listen((_) {
      load(force: true);
    });
  }

  /// Runs a server pull (throttled unless [force]) and reloads the list.
  Future<void> _syncFromServer({required bool force}) async {
    final sync = HistorySyncService.instance;
    if (!sync.enabled) return;
    await sync.pull(force: force);
    if (!mounted) return;
    await load(refresh: true, force: true);
  }

  /// Called by the auth listener when account/server changes.
  Future<void> onSyncTargetChanged() async {
    final sync = HistorySyncService.instance;
    final owner = sync.ownerKey;
    if (owner == _lastSyncOwner) return;
    _lastSyncOwner = owner;
    if (sync.enabled) {
      await _syncFromServer(force: true);
    } else {
      await load(refresh: true, force: true);
    }
  }
  DateTime _lastRefreshTime = DateTime.now();
  final PagedRequestGate _requestGate = PagedRequestGate();

  Future<void> load({
    bool refresh = false,
    bool force = false,
    int? targetPage,
  }) async {
    final token = _requestGate.begin(supersede: force || refresh);
    if (token == null) return;

    final page = refresh ? 1 : (targetPage ?? state.currentPage);
    final offset = (page - 1) * state.pageSize;

    state = state.copyWith(
      isLoading: true,
      isRefreshing: false,
      isLoadingMore: false,
      error: null,
      loadMoreError: null,
      currentPage: page,
    );

    try {
      final owner = HistorySyncService.instance.ownerKey;
      final records = owner != null
          ? await HistoryDatabase.instance.getHistoryForOwner(
              owner,
              limit: state.pageSize,
              offset: offset,
            )
          : await HistoryDatabase.instance.getAllHistory(
              limit: state.pageSize,
              offset: offset,
            );
      final totalCount = owner != null
          ? await HistoryDatabase.instance.getHistoryCountForOwner(owner)
          : await HistoryDatabase.instance.getHistoryCount();
      if (!_requestGate.isCurrent(token)) return;

      state = state.copyWith(
        records: records,
        currentPage: page,
        totalCount: totalCount,
        hasMore: offset + records.length < totalCount,
        isLoading: false,
        isRefreshing: false,
        isLoadingMore: false,
        error: null,
        loadMoreError: null,
      );
    } catch (e) {
      if (!_requestGate.isCurrent(token)) return;
      final message = e.toString();
      state = state.copyWith(
        isLoading: false,
        isRefreshing: false,
        isLoadingMore: false,
        error: message,
        loadMoreError: null,
      );
      logOutput('Failed to load history: $e');
    } finally {
      _requestGate.complete(token);
    }
  }

  Future<void> refresh() async {
    if (HistorySyncService.instance.enabled) {
      await _syncFromServer(force: true);
    }
    await load(refresh: true, force: true);
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.isRefreshing) return;
    await load(targetPage: state.currentPage + 1);
  }

  Future<void> nextPage() => loadMore();

  Future<void> previousPage() async {
    if (state.currentPage <= 1 || state.isLoading) return;
    await load(targetPage: state.currentPage - 1);
  }

  Future<void> goToPage(int page) async {
    if (page < 1 || page == state.currentPage || state.isLoading) return;
    await load(targetPage: page);
  }

  /// 外部直接写入历史（例如 history_work_card 恢复播放时）
  Future<void> addOrUpdate(Work work,
      {AudioTrack? track, int? positionMs}) async {
    final now = DateTime.now();
    final audioService = PlaybackHistoryService.instance;
    final sync = HistorySyncService.instance;

    int playlistIndex = 0;
    int playlistTotal = 0;

    // 尝试从播放历史服务获取播放列表信息
    if (audioService.currentWorkId == work.id) {
      playlistIndex = audioService.currentTrack != null
          ? AudioPlayerServiceHelper.currentIndex
          : 0;
      playlistTotal = AudioPlayerServiceHelper.queueLength;
    }

    final existingIndex = state.records.indexWhere((r) => r.work.id == work.id);
    HistoryRecord record;

    if (existingIndex >= 0) {
      final existing = state.records[existingIndex];
      record = existing.copyWith(
        work: work,
        lastPlayedTime: now,
        lastTrack: track ?? existing.lastTrack,
        lastPositionMs: positionMs ?? existing.lastPositionMs,
        playlistIndex:
            playlistIndex > 0 ? playlistIndex : existing.playlistIndex,
        playlistTotal:
            playlistTotal > 0 ? playlistTotal : existing.playlistTotal,
        ownerKey: sync.ownerKey ?? existing.ownerKey,
        syncDirty: sync.enabled,
      );
    } else {
      record = HistoryRecord(
        work: work,
        lastPlayedTime: now,
        lastTrack: track,
        lastPositionMs: positionMs ?? 0,
        playlistIndex: playlistIndex,
        playlistTotal: playlistTotal,
        ownerKey: sync.ownerKey,
        syncDirty: sync.enabled,
      );
    }

    await HistoryDatabase.instance.addOrUpdate(record);
    if (sync.enabled) {
      sync.markDirty(work.id, urgent: true);
    }
    await load(force: true);
  }

  Future<void> remove(int workId) async {
    await HistoryDatabase.instance.delete(workId);
    await HistorySyncService.instance.deleteRemote(workId);
    await load(force: true);
  }

  Future<void> clear() async {
    await HistoryDatabase.instance.clear();
    _requestGate.invalidate();
    state = state.copyWith(
      records: [],
      totalCount: 0,
      currentPage: 1,
      hasMore: false,
      isLoading: false,
      isRefreshing: false,
      isLoadingMore: false,
      error: null,
      loadMoreError: null,
    );
  }

  /// 监听 PlaybackHistoryService 的写入通知，节流刷新列表
  void _initHistoryUpdateListener() {
    _historyUpdateSubscription =
        PlaybackHistoryService.instance.historyUpdatedStream.listen((_) {
      final now = DateTime.now();
      // 节流：10 秒内最多刷新一次列表
      if (now.difference(_lastRefreshTime).inSeconds >= 10) {
        _lastRefreshTime = now;
        refresh();
      }
    });
  }

  @override
  void dispose() {
    _historyUpdateSubscription?.cancel();
    _syncSubscription?.cancel();
    super.dispose();
  }
}

/// 帮助类，用于从 AudioPlayerService 获取播放列表信息
/// 避免直接在 provider 层级依赖 AudioPlayerService 的内部状态
class AudioPlayerServiceHelper {
  static int get currentIndex {
    try {
      return _audioPlayerService.currentIndex;
    } catch (_) {
      return 0;
    }
  }

  static int get queueLength {
    try {
      return _audioPlayerService.queue.length;
    } catch (_) {
      return 0;
    }
  }

  static import_service.AudioPlayerService get _audioPlayerService =>
      import_service.AudioPlayerService.instance;
}
