import 'dart:async';

import '../models/audio_track.dart';
import '../models/history_record.dart';
import '../models/work.dart';
import 'history_database.dart';
import 'kikoeru_api_service.dart';
import 'log_service.dart';

/// Bidirectional playback-history sync with the Kikoeru server.
///
/// The server keeps one row per `(user, work)` in `t_play_histroy` with a
/// `state` JSON blob shaped like the web player's queue:
///
/// ```json
/// {
///   "queue": [{"type":"audio","hash":"123/0","title":"...","workTitle":"...",
///              "mediaStreamUrl":"/api/media/stream/123/0",
///              "mediaDownloadUrl":"/api/media/download/123/0",
///              "duration":123.4,"tasks":[],"status":0}],
///   "index": 0,
///   "seconds": 12.5
/// }
/// ```
///
/// Pull merges remote rows into the local SQLite history (never overwriting a
/// dirty local record), push sends dirty local records back via
/// `PUT /api/histroy`.  Push is throttled during playback checkpoints and sent
/// immediately on pause/stop/seek/track change/background.
class HistorySyncService {
  HistorySyncService._();
  static final HistorySyncService instance = HistorySyncService._();

  static final _log = LogService.instance;

  static const Duration _pushMinInterval = Duration(seconds: 20);
  static const Duration _pullMinInterval = Duration(minutes: 2);
  static const int _maxPullPages = 200;

  KikoeruApiService? _api;

  String? _ownerKey;
  bool _enabled = false;

  DateTime? _lastPushAt;
  DateTime? _lastPullAt;
  DateTime? _lastPullAttemptAt;

  Timer? _pushTimer;
  final Set<int> _pendingPushWorkIds = {};
  final Set<int> _pushingWorkIds = {};
  bool _pushing = false;
  bool _pulling = false;
  final StreamController<void> _historyChangedController =
      StreamController<void>.broadcast();

  /// Fires after remote records were merged locally so the history list can
  /// reload.
  Stream<void> get historyChangedStream => _historyChangedController.stream;

  String? get ownerKey => _ownerKey;
  bool get enabled => _enabled;

  bool get isSyncing => _pushing || _pulling;

  /// Resets state when switching account / server.  Returns true when the
  /// active owner changed.
  void configure(KikoeruApiService? api, {required String? host, required String? username, required bool isGuest}) {
    final normalizedHost = (host ?? '').trim().replaceFirst(RegExp(r'/+$'), '');
    final user = (username ?? '').trim();
    final key = normalizedHost.isEmpty || user.isEmpty ? null : '$normalizedHost|$user';

    final changed = key != _ownerKey;
    _api = api;
    _ownerKey = key;
    _enabled = api != null && key != null && !isGuest && !api.isOfficialServer;

    if (changed) {
      _pendingPushWorkIds.clear();
      _pushingWorkIds.clear();
      _lastPushAt = null;
      _lastPullAt = null;
      _lastPullAttemptAt = null;
      _pushTimer?.cancel();
      _pushTimer = null;
    }

    _log.info(
      'HistorySync configure: enabled=$_enabled owner=${_ownerKey ?? '-'} changed=$changed',
      tag: 'HistorySync',
    );
  }

  /// Assign orphan rows (created before sync existed) to the current owner so
  /// history doesn't leak across accounts.
  Future<void> adoptLegacyRows() async {
    final key = _ownerKey;
    if (key == null) return;
    try {
      await HistoryDatabase.instance.assignLegacyOwner(key);
    } catch (e) {
      _log.warning('assignLegacyOwner failed: $e', tag: 'HistorySync');
    }
  }

  // ---------------------------------------------------------------------------
  // Pull
  // ---------------------------------------------------------------------------

  /// Pulls server history and merges it into the local database.
  /// [force] bypasses the throttle (e.g. when the user refreshes the history
  /// page).
  Future<void> pull({bool force = false, int? maxPages}) async {
    final api = _api;
    final key = _ownerKey;
    if (!_enabled || api == null || key == null || _pulling) return;

    final now = DateTime.now();
    if (!force) {
      if (_lastPullAt != null && now.difference(_lastPullAt!) < _pullMinInterval) {
        return;
      }
      if (_lastPullAttemptAt != null &&
          now.difference(_lastPullAttemptAt!) < const Duration(seconds: 15)) {
        return;
      }
    }
    _lastPullAttemptAt = now;
    _pulling = true;

    try {
      await adoptLegacyRows();

      var page = 1;
      final remoteIds = <int>{};
      var totalCount = 0;
      var merged = 0;
      final pageCap = maxPages ?? _maxPullPages;

      while (page <= pageCap) {
        final data = await api.getPlayHistory(page: page);
        final works = data['works'];
        if (works is! List || works.isEmpty) break;

        for (final item in works) {
          if (item is! Map) continue;
          final remote = _remoteToRecord(Map<String, dynamic>.from(item), key);
          if (remote == null) continue;
          remoteIds.add(remote.work.id);
          await HistoryDatabase.instance.mergeRemoteRecord(remote, key);
          merged++;
        }

        final pagination = data['pagination'];
        if (pagination is Map) {
          totalCount = (pagination['totalCount'] as num?)?.toInt() ?? totalCount;
        }
        if (totalCount > 0 && page * 12 >= totalCount) break;
        if (works.length < 12) break;
        page++;
      }

      if (remoteIds.isNotEmpty) {
        await HistoryDatabase.instance.pruneRemoteMissing(key, remoteIds);
      }

      _lastPullAt = DateTime.now();
      _log.info(
        'Pulled $merged records (${remoteIds.length} works, total=$totalCount)',
        tag: 'HistorySync',
      );
      _historyChangedController.add(null);

      // Anything local still dirty should be pushed after a pull.
      await pushNow();
    } catch (e) {
      _log.warning('Pull failed: $e', tag: 'HistorySync');
    } finally {
      _pulling = false;
    }
  }

  /// Converts a `/api/histroy` work (with `state` + `play_updated_at`) into a
  /// local [HistoryRecord].
  HistoryRecord? _remoteToRecord(Map<String, dynamic> json, String ownerKey) {
    try {
      final work = Work.fromJson(json);
      final state = json['state'];
      final playUpdatedAt = json['play_updated_at']?.toString();

      DateTime playedAt;
      if (playUpdatedAt != null && playUpdatedAt.isNotEmpty) {
        playedAt = DateTime.tryParse(playUpdatedAt) ?? DateTime.now();
      } else {
        playedAt = DateTime.now();
      }

      Map<String, dynamic>? stateMap;
      if (state is Map) {
        stateMap = Map<String, dynamic>.from(state);
      }

      AudioTrack? lastTrack;
      var positionMs = 0;
      var index = 0;
      var total = 0;

      if (stateMap != null) {
        final queue = stateMap['queue'];
        final rawIndex = (stateMap['index'] as num?)?.toInt() ?? 0;
        final seconds = (stateMap['seconds'] as num?)?.toDouble() ?? 0;
        positionMs = (seconds * 1000).round();
        if (queue is List && queue.isNotEmpty) {
          total = queue.length;
          index = rawIndex.clamp(0, queue.length - 1);
          final item = queue[index];
          if (item is Map) {
            lastTrack = _trackFromStateItem(Map<String, dynamic>.from(item), work);
          }
        }
      }

      return HistoryRecord(
        work: work,
        lastPlayedTime: playedAt,
        lastTrack: lastTrack,
        lastPositionMs: positionMs,
        playlistIndex: index,
        playlistTotal: total,
        ownerKey: ownerKey,
        syncDirty: false,
        serverState: stateMap,
      );
    } catch (e) {
      _log.warning('Failed to parse remote history record: $e', tag: 'HistorySync');
      return null;
    }
  }

  AudioTrack? _trackFromStateItem(Map<String, dynamic> item, Work work) {
    final hash = item['hash']?.toString();
    final title = item['title']?.toString() ?? work.title;
    final id = (hash != null && hash.isNotEmpty) ? hash : title;
    final durationSeconds = (item['duration'] as num?)?.toDouble();
    return AudioTrack(
      id: id,
      title: title,
      url: item['mediaStreamUrl']?.toString() ?? '',
      album: work.title,
      workId: work.id,
      hash: hash,
      duration: durationSeconds != null
          ? Duration(milliseconds: (durationSeconds * 1000).round())
          : null,
    );
  }

  // ---------------------------------------------------------------------------
  // Push
  // ---------------------------------------------------------------------------

  /// Marks [workId] as changed locally and schedules a push.  When [urgent]
  /// is true the push happens immediately (pause/stop/seek/track change/app
  /// background); otherwise it is throttled.
  void markDirty(int workId, {bool urgent = false}) {
    if (!_enabled) return;
    _pendingPushWorkIds.add(workId);

    if (urgent) {
      _pushTimer?.cancel();
      _pushTimer = null;
      unawaited(pushNow());
      return;
    }

    final now = DateTime.now();
    if (_lastPushAt != null && now.difference(_lastPushAt!) < _pushMinInterval) {
      _pushTimer?.cancel();
      final wait = _pushMinInterval - now.difference(_lastPushAt!);
      _pushTimer = Timer(wait, () => unawaited(pushNow()));
      return;
    }
    unawaited(pushNow());
  }

  /// Pushes all pending dirty records for the current owner.
  Future<void> pushNow() async {
    final api = _api;
    final key = _ownerKey;
    if (!_enabled || api == null || key == null || _pushing) return;

    if (_pendingPushWorkIds.isEmpty) {
      // Also collect any dirty rows left from a previous session.
      final dirty = await HistoryDatabase.instance.getDirtyHistory(key);
      for (final record in dirty) {
        _pendingPushWorkIds.add(record.work.id);
      }
      if (_pendingPushWorkIds.isEmpty) return;
    }

    _pushing = true;
    try {
      final ids = _pendingPushWorkIds.toList();
      for (final id in ids) {
        if (!_enabled || _ownerKey != key) break; // account switched mid-push
        if (_pushingWorkIds.contains(id)) continue;
        _pushingWorkIds.add(id);
        try {
          final record = await HistoryDatabase.instance.getHistoryByWorkId(id);
          if (record == null) {
            _pendingPushWorkIds.remove(id);
            continue;
          }
          if (!record.syncDirty && record.ownerKey == key) {
            _pendingPushWorkIds.remove(id);
            continue;
          }
          final state = _buildServerState(record);
          await api.updatePlayHistory(id, state);
          await HistoryDatabase.instance.markSynced(id, serverState: state);
          _pendingPushWorkIds.remove(id);
          _log.info('Pushed history for work $id', tag: 'HistorySync');
        } catch (e) {
          // Keep dirty and retry next time; don't spam logs every 20s.
          _log.warning('Push failed for work $id: $e', tag: 'HistorySync');
        } finally {
          _pushingWorkIds.remove(id);
        }
      }
      _lastPushAt = DateTime.now();
    } finally {
      _pushing = false;
    }
  }

  Map<String, dynamic> _buildServerState(HistoryRecord record) {
    final existing = record.serverState;
    if (existing != null) {
      final queue = existing['queue'];
      if (queue is List && queue.isNotEmpty) {
        // Keep the queue the server already knows, just update position/index.
        final updatedQueue = queue
            .map((item) => item is Map ? Map<String, dynamic>.from(item) : item)
            .toList();
        // If the local last track is part of the queue, keep the index that
        // matches it; otherwise update the item at the current playlist index.
        final index = record.playlistIndex.clamp(0, updatedQueue.length - 1);
        final item = updatedQueue[index];
        if (item is Map && record.lastTrack != null) {
          final t = record.lastTrack!;
          if (t.hash != null && t.hash!.isNotEmpty) item['hash'] = t.hash;
          item['title'] = t.title;
          if (t.duration != null) {
            item['duration'] = t.duration!.inMilliseconds / 1000.0;
          }
        }
        return {
          'queue': updatedQueue,
          'index': index,
          'seconds': record.lastPositionMs / 1000.0,
        };
      }
    }

    // No known server queue: build a one-item queue from the last track.
    final track = record.lastTrack;
    final work = record.work;
    final hash = track?.hash;
    final queue = <Map<String, dynamic>>[
      {
        'type': 'audio',
        if (hash != null) 'hash': hash,
        'title': track?.title ?? work.title,
        if (track?.subtitleWorkDirPath != null)
          'subtitle': track!.subtitleWorkDirPath,
        if (track?.duration != null)
          'duration': track!.duration!.inMilliseconds / 1000.0,
        'workTitle': work.title,
        'mediaStreamUrl': hash != null ? '/api/media/stream/$hash' : (track?.url ?? ''),
        'mediaDownloadUrl': hash != null ? '/api/media/download/$hash' : '',
        'tasks': const [],
        'status': 0,
      }
    ];
    return {
      'queue': queue,
      'index': 0,
      'seconds': record.lastPositionMs / 1000.0,
    };
  }

  // ---------------------------------------------------------------------------
  // Delete
  // ---------------------------------------------------------------------------

  /// Deletes the work's history on the server too (best effort).
  Future<void> deleteRemote(int workId) async {
    final api = _api;
    if (!_enabled || api == null) return;
    try {
      await api.deletePlayHistory(workId);
      _pendingPushWorkIds.remove(workId);
    } catch (e) {
      _log.warning('Delete history failed for work $workId: $e', tag: 'HistorySync');
    }
  }

  void clearThrottle() {
    _lastPushAt = null;
    _lastPullAt = null;
    _lastPullAttemptAt = null;
  }
}
