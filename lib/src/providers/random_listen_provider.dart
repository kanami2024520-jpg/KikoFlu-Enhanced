import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/work.dart';
import '../services/kikoeru_api_service.dart' hide kikoeruApiServiceProvider;
import 'auth_provider.dart';
import 'settings_provider.dart';

class RandomListenState {
  final Work? current;
  final List<Work> trash;
  final bool isLoading;
  final bool initialized;
  final String? error;

  const RandomListenState({
    this.current,
    this.trash = const [],
    this.isLoading = false,
    this.initialized = false,
    this.error,
  });

  RandomListenState copyWith({
    Work? current,
    bool clearCurrent = false,
    List<Work>? trash,
    bool? isLoading,
    bool? initialized,
    String? error,
    bool clearError = false,
  }) {
    return RandomListenState(
      current: clearCurrent ? null : (current ?? this.current),
      trash: trash ?? this.trash,
      isLoading: isLoading ?? this.isLoading,
      initialized: initialized ?? this.initialized,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class RandomListenNotifier extends StateNotifier<RandomListenState> {
  RandomListenNotifier(this._api, this._ref) : super(const RandomListenState());

  final KikoeruApiService _api;
  final Ref _ref;
  final List<Work> _buffer = [];
  String? _scopeKey;
  Future<void>? _loadFuture;

  String _computeScope() {
    final auth = _ref.read(authProvider);
    final host = auth.host ?? '';
    final user = auth.currentUser?.name ?? '';
    return '$host|$user';
  }

  String _prefsKey(String scope) =>
      'random_listen_trash_v1_${base64Url.encode(utf8.encode(scope))}';

  Future<void> ensureLoaded() {
    final scope = _computeScope();
    if (_scopeKey == scope && state.initialized) return Future.value();
    return _loadFuture ??= _load(scope).whenComplete(() => _loadFuture = null);
  }

  Future<void> _load(String scope) async {
    _scopeKey = scope;
    _buffer.clear();
    final trash = <Work>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_prefsKey(scope)) ?? const [];
      for (final item in raw) {
        try {
          final json = jsonDecode(item);
          if (json is Map) {
            trash.add(Work.fromJson(Map<String, dynamic>.from(json)));
          }
        } catch (_) {
          // Ignore malformed trash entries.
        }
      }
    } catch (_) {
      // Start with an empty trash list when preferences are unavailable.
    }
    if (!mounted) return;
    state = state.copyWith(
      trash: trash,
      initialized: true,
      clearError: true,
    );
    if (state.current == null) {
      await next();
    }
  }

  Future<void> _saveTrash() async {
    final scope = _scopeKey ?? _computeScope();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _prefsKey(scope),
        state.trash.map((work) => jsonEncode(work.toJson())).toList(),
      );
    } catch (_) {
      // Keep the in-memory trash list if persistence fails.
    }
  }

  bool _isBlocked(Work work) {
    final blocked = _ref.read(blockedItemsProvider);
    if (work.name != null && blocked.circles.contains(work.name)) return true;
    final tags = work.tags ?? const [];
    for (final tag in tags) {
      if (blocked.tags.contains(tag.name)) return true;
    }
    final vas = work.vas ?? const [];
    for (final va in vas) {
      if (blocked.cvs.contains(va.name)) return true;
    }
    return false;
  }

  bool _isTrashed(int workId) => state.trash.any((w) => w.id == workId);

  Future<void> next() async {
    if (state.isLoading && state.current != null) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      Work? chosen;
      // Try buffered candidates first, then fetch fresh random batches.
      for (var fetchAttempt = 0;
          fetchAttempt < 6 && chosen == null && mounted;
          fetchAttempt++) {
        while (_buffer.isNotEmpty) {
          final candidate = _buffer.removeAt(0);
          if (_isTrashed(candidate.id) || _isBlocked(candidate)) continue;
          if (state.current != null && candidate.id == state.current!.id) {
            continue;
          }
          chosen = candidate;
          break;
        }
        if (chosen != null) break;
        final fetched = await _api.fetchRandomWorksForListen(pageSize: 12);
        if (fetched.isEmpty) break;
        _buffer.addAll(fetched);
      }
      if (!mounted) return;
      if (chosen == null) {
        state = state.copyWith(
          isLoading: false,
          error: '没有可抽取的作品',
        );
        return;
      }
      state = state.copyWith(
        current: chosen,
        isLoading: false,
        initialized: true,
        clearError: true,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  Future<Work?> moveCurrentToTrash() async {
    final work = state.current;
    if (work == null) return null;
    final updated = [work, ...state.trash.where((w) => w.id != work.id)];
    state = state.copyWith(trash: updated, clearCurrent: true);
    await _saveTrash();
    unawaited(next());
    return work;
  }

  Future<void> restoreWork(Work work) async {
    final updated = state.trash.where((w) => w.id != work.id).toList();
    state = state.copyWith(trash: updated);
    await _saveTrash();
  }

  Future<void> clearTrash() async {
    state = state.copyWith(trash: const []);
    await _saveTrash();
  }
}

final randomListenProvider =
    StateNotifierProvider<RandomListenNotifier, RandomListenState>((ref) {
  final api = ref.watch(kikoeruApiServiceProvider);
  return RandomListenNotifier(api, ref);
});
