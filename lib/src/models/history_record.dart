import 'dart:convert';
import 'package:equatable/equatable.dart';
import 'work.dart';
import 'audio_track.dart';

class HistoryRecord extends Equatable {
  final Work work;
  final DateTime lastPlayedTime;
  final AudioTrack? lastTrack;
  final int lastPositionMs;
  final int playlistIndex;
  final int playlistTotal;

  /// Owner key (`host|username`) this record belongs to. Empty for legacy rows.
  final String? ownerKey;

  /// True when the record was changed locally and has not been pushed to the
  /// server yet.
  final bool syncDirty;

  /// The full server-side `state` object (queue/index/seconds) when the
  /// record came from, or was pushed to, the server. Used to push the exact
  /// queue shape the web player expects.
  final Map<String, dynamic>? serverState;

  const HistoryRecord({
    required this.work,
    required this.lastPlayedTime,
    this.lastTrack,
    this.lastPositionMs = 0,
    this.playlistIndex = 0,
    this.playlistTotal = 0,
    this.ownerKey,
    this.syncDirty = false,
    this.serverState,
  });

  HistoryRecord copyWith({
    Work? work,
    DateTime? lastPlayedTime,
    AudioTrack? lastTrack,
    int? lastPositionMs,
    int? playlistIndex,
    int? playlistTotal,
    String? ownerKey,
    bool? syncDirty,
    Map<String, dynamic>? serverState,
  }) {
    return HistoryRecord(
      work: work ?? this.work,
      lastPlayedTime: lastPlayedTime ?? this.lastPlayedTime,
      lastTrack: lastTrack ?? this.lastTrack,
      lastPositionMs: lastPositionMs ?? this.lastPositionMs,
      playlistIndex: playlistIndex ?? this.playlistIndex,
      playlistTotal: playlistTotal ?? this.playlistTotal,
      ownerKey: ownerKey ?? this.ownerKey,
      syncDirty: syncDirty ?? this.syncDirty,
      serverState: serverState ?? this.serverState,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'work_id': work.id,
      'work_json': jsonEncode(work.toJson()),
      'last_played_time': lastPlayedTime.millisecondsSinceEpoch,
      'last_track_json':
          lastTrack != null ? jsonEncode(lastTrack!.toJson()) : null,
      'last_position_ms': lastPositionMs,
      'playlist_index': playlistIndex,
      'playlist_total': playlistTotal,
      'owner_key': ownerKey,
      'sync_dirty': syncDirty ? 1 : 0,
      'server_state_json': serverState != null ? jsonEncode(serverState) : null,
    };
  }

  factory HistoryRecord.fromMap(Map<String, dynamic> map) {
    Map<String, dynamic>? serverState;
    final rawState = map['server_state_json'];
    if (rawState is String && rawState.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawState);
        if (decoded is Map) {
          serverState = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        serverState = null;
      }
    }
    return HistoryRecord(
      work: Work.fromJson(jsonDecode(map['work_json'])),
      lastPlayedTime:
          DateTime.fromMillisecondsSinceEpoch(map['last_played_time']),
      lastTrack: map['last_track_json'] != null
          ? AudioTrack.fromJson(jsonDecode(map['last_track_json']))
          : null,
      lastPositionMs: map['last_position_ms'] ?? 0,
      playlistIndex: map['playlist_index'] ?? 0,
      playlistTotal: map['playlist_total'] ?? 0,
      ownerKey: map['owner_key'] as String?,
      syncDirty: (map['sync_dirty'] ?? 0) != 0,
      serverState: serverState,
    );
  }

  @override
  List<Object?> get props => [
        work,
        lastPlayedTime,
        lastTrack,
        lastPositionMs,
        playlistIndex,
        playlistTotal,
        ownerKey,
        syncDirty,
      ];
}
