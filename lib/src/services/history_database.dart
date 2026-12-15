import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import '../models/history_record.dart';
import 'log_service.dart';

class HistoryDatabase {
  static final HistoryDatabase instance = HistoryDatabase._init();
  static Database? _database;

  HistoryDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('history.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final String dbPath;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final appDocDir = await getApplicationDocumentsDirectory();
      dbPath = join(appDocDir.path, 'KikoFlu');
      await Directory(dbPath).create(recursive: true);
    } else {
      dbPath = await getDatabasesPath();
    }
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 3,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE history (
        work_id INTEGER PRIMARY KEY,
        work_json TEXT NOT NULL,
        last_played_time INTEGER NOT NULL,
        last_track_json TEXT,
        last_position_ms INTEGER DEFAULT 0,
        playlist_index INTEGER DEFAULT 0,
        playlist_total INTEGER DEFAULT 0,
        owner_key TEXT,
        sync_dirty INTEGER DEFAULT 0,
        server_state_json TEXT
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Version 2: Add playlist_index and playlist_total
      // Since we are in dev, we can just drop and recreate or alter table
      // But to be safe and simple for now, let's try adding columns if they don't exist
      // Or just drop table if it's easier for dev environment
      // Given the previous code dropped table for version < 2, let's stick with that pattern for now
      // or implement proper migration.

      // Let's try to add columns instead of dropping to preserve history if possible
      try {
        await db.execute(
            'ALTER TABLE history ADD COLUMN playlist_index INTEGER DEFAULT 0');
        await db.execute(
            'ALTER TABLE history ADD COLUMN playlist_total INTEGER DEFAULT 0');
      } catch (e) {
        // If columns already exist or error, ignore (or handle appropriately)
        logOutput('Migration error (ignored): $e');
      }
    }
    if (oldVersion < 3) {
      // Version 3: sync bookkeeping for server history sync
      for (final column in const [
        'owner_key TEXT',
        'sync_dirty INTEGER DEFAULT 0',
        'server_state_json TEXT',
      ]) {
        try {
          await db.execute('ALTER TABLE history ADD COLUMN $column');
        } catch (e) {
          logOutput('Migration error (ignored): $e');
        }
      }
    }
  }

  Future<void> addOrUpdate(HistoryRecord record) async {
    final db = await instance.database;
    await db.insert(
      'history',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<HistoryRecord>> getAllHistory({
    int? limit,
    int? offset,
  }) async {
    final db = await instance.database;
    final result = await db.query(
      'history',
      orderBy: 'last_played_time DESC',
      limit: limit,
      offset: offset,
    );
    return result.map((json) => HistoryRecord.fromMap(json)).toList();
  }

  Future<HistoryRecord?> getHistoryByWorkId(int workId) async {
    final db = await instance.database;
    final result = await db.query(
      'history',
      where: 'work_id = ?',
      whereArgs: [workId],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return HistoryRecord.fromMap(result.first);
  }

  Future<int> getHistoryCount() async {
    final db = await instance.database;
    final result = await db.rawQuery('SELECT COUNT(*) as count FROM history');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<void> delete(int workId) async {
    final db = await instance.database;
    await db.delete(
      'history',
      where: 'work_id = ?',
      whereArgs: [workId],
    );
  }

  Future<void> clear() async {
    final db = await instance.database;
    await db.delete('history');
  }

  // ---------------------------------------------------------------------------
  // Server sync helpers
  // ---------------------------------------------------------------------------

  /// Records that were changed locally and still need to be pushed to the
  /// server for [ownerKey].
  Future<List<HistoryRecord>> getDirtyHistory(String ownerKey) async {
    final db = await instance.database;
    final result = await db.query(
      'history',
      where: 'sync_dirty = 1 AND owner_key = ?',
      whereArgs: [ownerKey],
      orderBy: 'last_played_time DESC',
    );
    return result.map((json) => HistoryRecord.fromMap(json)).toList();
  }

  /// Stores a record pulled from the server when the local row is absent or
  /// not dirty (so a newer local playback is never overwritten by a pull).
  Future<void> mergeRemoteRecord(HistoryRecord remote, String ownerKey) async {
    final db = await instance.database;
    final existingRows = await db.query(
      'history',
      where: 'work_id = ?',
      whereArgs: [remote.work.id],
      limit: 1,
    );
    if (existingRows.isNotEmpty) {
      final existing = HistoryRecord.fromMap(existingRows.first);
      if (existing.syncDirty && existing.ownerKey == ownerKey) {
        return;
      }
      // The server only gives a date (no time), so compare by date.
      final localDate = DateTime(
        existing.lastPlayedTime.year,
        existing.lastPlayedTime.month,
        existing.lastPlayedTime.day,
      );
      final remoteDate = DateTime(
        remote.lastPlayedTime.year,
        remote.lastPlayedTime.month,
        remote.lastPlayedTime.day,
      );
      if (localDate.isAfter(remoteDate)) {
        return;
      }
    }
    await db.insert(
      'history',
      remote.copyWith(ownerKey: ownerKey, syncDirty: false).toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Marks a record as synced after a successful push.
  Future<void> markSynced(int workId, {Map<String, dynamic>? serverState}) async {
    final db = await instance.database;
    final rows = await db.query(
      'history',
      where: 'work_id = ?',
      whereArgs: [workId],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final record = HistoryRecord.fromMap(rows.first);
    await db.insert(
      'history',
      record
          .copyWith(
            syncDirty: false,
            serverState: serverState ?? record.serverState,
          )
          .toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Removes remote records for [ownerKey] that no longer exist on the server.
  Future<void> pruneRemoteMissing(
    String ownerKey,
    Set<int> remoteWorkIds,
  ) async {
    final db = await instance.database;
    final rows = await db.query(
      'history',
      columns: ['work_id'],
      where: 'owner_key = ? AND sync_dirty = 0',
      whereArgs: [ownerKey],
    );
    for (final row in rows) {
      final id = row['work_id'] as int;
      if (!remoteWorkIds.contains(id)) {
        await db.delete(
          'history',
          where: 'work_id = ? AND sync_dirty = 0',
          whereArgs: [id],
        );
      }
    }
  }

  /// Assigns an owner to legacy rows (created before sync existed) so they
  /// don't show up for every account.
  Future<void> assignLegacyOwner(String ownerKey) async {
    final db = await instance.database;
    await db.update(
      'history',
      {'owner_key': ownerKey},
      where: 'owner_key IS NULL',
    );
  }

  /// Returns history rows visible to [ownerKey] (including legacy rows).
  Future<List<HistoryRecord>> getHistoryForOwner(
    String ownerKey, {
    int? limit,
    int? offset,
  }) async {
    final db = await instance.database;
    final result = await db.query(
      'history',
      where: 'owner_key = ? OR owner_key IS NULL',
      whereArgs: [ownerKey],
      orderBy: 'last_played_time DESC',
      limit: limit,
      offset: offset,
    );
    return result.map((json) => HistoryRecord.fromMap(json)).toList();
  }

  Future<int> getHistoryCountForOwner(String ownerKey) async {
    final db = await instance.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM history WHERE owner_key = ? OR owner_key IS NULL',
      [ownerKey],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }
}
