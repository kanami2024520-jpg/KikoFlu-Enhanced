import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/work.dart';
import '../services/kikoeru_api_service.dart' hide kikoeruApiServiceProvider;
import 'auth_provider.dart';
import 'settings_provider.dart';

class TasteProfileData {
  Set<String> likedTags = {};
  Set<String> dislikedTags = {};
  Map<String, int> tagClickCounts = {};
  Map<int, int> workNextClicks = {};
  Map<String, double> ratingTagScores = {};
  Map<String, double> ratingCircleScores = {};
  Map<String, double> ratingCvScores = {};
  Set<int> listenedWorkIds = {};

  TasteProfileData();

  factory TasteProfileData.fromJson(Map<String, dynamic> json) {
    final data = TasteProfileData();
    List<String> strings(Object? value) =>
        value is List ? value.map((e) => e.toString()).toList() : const [];
    Map<String, dynamic> map(Object? value) =>
        value is Map ? Map<String, dynamic>.from(value) : const {};
    data.likedTags = strings(json['likedTags']).toSet();
    data.dislikedTags = strings(json['dislikedTags']).toSet();
    map(json['tagClickCounts']).forEach((key, value) {
      if (value is num) data.tagClickCounts[key] = value.toInt();
    });
    map(json['workNextClicks']).forEach((key, value) {
      final id = int.tryParse(key);
      if (id != null && value is num) {
        data.workNextClicks[id] = value.toInt();
      }
    });
    map(json['ratingTagScores']).forEach((key, value) {
      if (value is num) data.ratingTagScores[key] = value.toDouble();
    });
    map(json['ratingCircleScores']).forEach((key, value) {
      if (value is num) data.ratingCircleScores[key] = value.toDouble();
    });
    map(json['ratingCvScores']).forEach((key, value) {
      if (value is num) data.ratingCvScores[key] = value.toDouble();
    });
    if (json['listenedWorkIds'] is List) {
      for (final id in json['listenedWorkIds'] as List) {
        if (id is num) data.listenedWorkIds.add(id.toInt());
      }
    }
    return data;
  }

  Map<String, dynamic> toJson() => {
        'likedTags': likedTags.toList(),
        'dislikedTags': dislikedTags.toList(),
        'tagClickCounts': tagClickCounts,
        'workNextClicks': workNextClicks.map((k, v) => MapEntry('$k', v)),
        'ratingTagScores': ratingTagScores,
        'ratingCircleScores': ratingCircleScores,
        'ratingCvScores': ratingCvScores,
        'listenedWorkIds': listenedWorkIds.toList(),
      };
}

class RandomListenState {
  final Work? current;
  final List<Work> trash;
  final Set<String> likedTags;
  final Set<String> dislikedTags;
  final bool isLoading;
  final bool initialized;
  final String? error;

  const RandomListenState({
    this.current,
    this.trash = const [],
    this.likedTags = const {},
    this.dislikedTags = const {},
    this.isLoading = false,
    this.initialized = false,
    this.error,
  });

  RandomListenState copyWith({
    Work? current,
    bool clearCurrent = false,
    List<Work>? trash,
    Set<String>? likedTags,
    Set<String>? dislikedTags,
    bool? isLoading,
    bool? initialized,
    String? error,
    bool clearError = false,
  }) {
    return RandomListenState(
      current: clearCurrent ? null : (current ?? this.current),
      trash: trash ?? this.trash,
      likedTags: likedTags ?? this.likedTags,
      dislikedTags: dislikedTags ?? this.dislikedTags,
      isLoading: isLoading ?? this.isLoading,
      initialized: initialized ?? this.initialized,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class RandomListenNotifier extends StateNotifier<RandomListenState> {
  RandomListenNotifier(this._api, this._ref) : super(const RandomListenState());

  static const int highFrequencyThreshold = 3;
  static const double defaultScore = 100;
  static const double scoreBucketWidth = 20;
  static const double maxCategoryScore = 100;

  final KikoeruApiService _api;
  final Ref _ref;
  final List<Work> _candidatePool = [];
  final Set<int> _poolIds = {};
  final math.Random _random = math.Random();
  TasteProfileData _profile = TasteProfileData();
  String? _scopeKey;
  Future<void>? _loadFuture;

  String _computeScope() {
    final auth = _ref.read(authProvider);
    final host = auth.host ?? '';
    final user = auth.currentUser?.name ?? '';
    return '$host|$user';
  }

  String _scopeSuffix(String scope) =>
      base64Url.encode(utf8.encode(scope));

  String _trashKey(String scope) =>
      'random_listen_trash_v1_${_scopeSuffix(scope)}';

  String _profileKey(String scope) =>
      'taste_profile_v1_${_scopeSuffix(scope)}';

  Future<void> ensureLoaded() {
    final scope = _computeScope();
    if (_scopeKey == scope && state.initialized) return Future.value();
    return _loadFuture ??= _load(scope).whenComplete(() => _loadFuture = null);
  }

  Future<void> _load(String scope) async {
    _scopeKey = scope;
    _candidatePool.clear();
    _poolIds.clear();
    final trash = <Work>[];
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_trashKey(scope)) ?? const [];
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
      final profileRaw = prefs.getString(_profileKey(scope));
      if (profileRaw != null && profileRaw.isNotEmpty) {
        final decoded = jsonDecode(profileRaw);
        if (decoded is Map) {
          _profile = TasteProfileData.fromJson(
            Map<String, dynamic>.from(decoded),
          );
        }
      }
    } catch (_) {
      // Start with an empty local profile when preferences are unavailable.
      _profile = TasteProfileData();
    }
    if (!mounted) return;
    state = state.copyWith(
      trash: trash,
      likedTags: Set.unmodifiable(_profile.likedTags),
      dislikedTags: Set.unmodifiable(_profile.dislikedTags),
      initialized: true,
      clearError: true,
    );
    await refreshTasteProfileFromServer();
    if (!mounted) return;
    if (state.current == null) {
      await next();
    }
  }

  Future<void> _saveTrash() async {
    final scope = _scopeKey ?? _computeScope();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _trashKey(scope),
        state.trash.map((work) => jsonEncode(work.toJson())).toList(),
      );
    } catch (_) {
      // Keep the in-memory trash list if persistence fails.
    }
  }

  Future<void> _saveProfile() async {
    final scope = _scopeKey ?? _computeScope();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_profileKey(scope), jsonEncode(_profile.toJson()));
    } catch (_) {
      // Keep the in-memory profile if persistence fails.
    }
  }

  /// Recomputes rating-based tag/circle/CV preferences and listened work IDs
  /// from the current account's reviewed works.
  Future<void> refreshTasteProfileFromServer() async {
    try {
      final works = await _api.getAllReviewedWorksForTaste();
      final listened = <int>{};
      final tagScores = <String, double>{};
      final circleScores = <String, double>{};
      final cvScores = <String, double>{};

      void addScore(Map<String, double> map, String key, double delta) {
        if (key.trim().isEmpty) return;
        map[key] = (map[key] ?? 0) + delta;
      }

      for (final work in works) {
        if (work.progress == 'listened') listened.add(work.id);
        final rating = work.userRating;
        if (rating == null) continue;
        final delta = (rating - 3) * 10.0;
        if (delta == 0) continue;
        for (final tag in work.tags ?? const []) {
          addScore(tagScores, tag.name, delta);
        }
        final circle = work.name?.trim() ?? '';
        if (circle.isNotEmpty) addScore(circleScores, circle, delta);
        for (final va in work.vas ?? const []) {
          addScore(cvScores, va.name, delta);
        }
      }

      double clampScore(double value) =>
          value.clamp(-maxCategoryScore, maxCategoryScore).toDouble();
      for (final map in [tagScores, circleScores, cvScores]) {
        map.updateAll((_, value) => clampScore(value));
      }

      _profile.listenedWorkIds = listened;
      _profile.ratingTagScores = tagScores;
      _profile.ratingCircleScores = circleScores;
      _profile.ratingCvScores = cvScores;
      await _saveProfile();
      if (mounted) {
        state = state.copyWith(
          likedTags: Set.unmodifiable(_profile.likedTags),
          dislikedTags: Set.unmodifiable(_profile.dislikedTags),
        );
      }
    } catch (_) {
      // Keep cached profile when review history cannot be fetched.
    }
  }

  bool _isBlocked(Work work) {
    final blocked = _ref.read(blockedItemsProvider);
    if (work.name != null && blocked.circles.contains(work.name)) return true;
    for (final tag in work.tags ?? const []) {
      if (blocked.tags.contains(tag.name)) return true;
    }
    for (final va in work.vas ?? const []) {
      if (blocked.cvs.contains(va.name)) return true;
    }
    return false;
  }

  bool _isEligible(Work work) {
    if (_isTrashed(work.id)) return false;
    if (_isBlocked(work)) return false;
    if (work.userRating != null) return false;
    if (_profile.listenedWorkIds.contains(work.id)) return false;
    if (state.current != null && state.current!.id == work.id) return false;
    return true;
  }

  bool _isTrashed(int workId) => state.trash.any((w) => w.id == workId);

  double scoreWork(Work work) {
    var score = defaultScore;
    for (final tag in work.tags ?? const []) {
      final clicks = _profile.tagClickCounts[tag.name] ?? 0;
      if (clicks >= highFrequencyThreshold) score += 5;
      if (_profile.likedTags.contains(tag.name)) score += 15;
      if (_profile.dislikedTags.contains(tag.name)) score -= 20;
      score += _profile.ratingTagScores[tag.name] ?? 0;
    }
    final circle = work.name?.trim() ?? '';
    if (circle.isNotEmpty) {
      score += _profile.ratingCircleScores[circle] ?? 0;
    }
    for (final va in work.vas ?? const []) {
      score += _profile.ratingCvScores[va.name] ?? 0;
    }
    score -= 5 * (_profile.workNextClicks[work.id] ?? 0);
    return score;
  }

  int _scoreBucket(double score) {
    // Bucket width 20, with <=100 bucket 4 (81-100) and >100 starting at
    // bucket 5 (101-120), so any >100 bucket outranks <=100 buckets.
    return ((score - 1) / scoreBucketWidth).floor();
  }

  Future<void> _fillCandidatePool() async {
    var fetchAttempts = 0;
    while (_candidatePool.length < 16 && fetchAttempts < 3) {
      fetchAttempts++;
      final fetched = await _api.fetchRandomWorksForListen(pageSize: 24);
      if (fetched.isEmpty) break;
      for (final work in fetched) {
        if (!_poolIds.add(work.id)) continue;
        if (_isEligible(work)) _candidatePool.add(work);
      }
    }
  }

  Future<void> next() async {
    if (state.isLoading && state.current != null) return;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      await _fillCandidatePool();
      if (!mounted) return;
      // Re-check eligibility against current profile/trash state.
      _candidatePool.removeWhere((w) => !_isEligible(w));
      if (_candidatePool.isEmpty) {
        state = state.copyWith(
          isLoading: false,
          error: '没有可抽取的作品',
        );
        return;
      }
      final scored = _candidatePool
          .map((work) => (work: work, score: scoreWork(work)))
          .toList();
      final maxBucket = scored
          .map((entry) => _scoreBucket(entry.score))
          .reduce(math.max);
      final bucketWorks = scored
          .where((entry) => _scoreBucket(entry.score) == maxBucket)
          .map((entry) => entry.work)
          .toList();
      final chosen = bucketWorks[_random.nextInt(bucketWorks.length)];
      _candidatePool.removeWhere((w) => w.id == chosen.id);
      _poolIds.remove(chosen.id);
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

  Future<void> skipCurrent() async {
    final work = state.current;
    if (work != null) {
      _profile.workNextClicks[work.id] =
          (_profile.workNextClicks[work.id] ?? 0) + 1;
      await _saveProfile();
    }
    await next();
  }

  Future<void> setTagPreference(String tagName, String? preference) async {
    _profile.tagClickCounts[tagName] =
        (_profile.tagClickCounts[tagName] ?? 0) + 1;
    if (preference == 'like') {
      _profile.likedTags.add(tagName);
      _profile.dislikedTags.remove(tagName);
    } else if (preference == 'dislike') {
      _profile.dislikedTags.add(tagName);
      _profile.likedTags.remove(tagName);
    } else {
      _profile.likedTags.remove(tagName);
      _profile.dislikedTags.remove(tagName);
    }
    state = state.copyWith(
      likedTags: Set.unmodifiable(_profile.likedTags),
      dislikedTags: Set.unmodifiable(_profile.dislikedTags),
    );
    await _saveProfile();
  }

  Future<void> recordAcceptedWork(Work work) async {
    for (final tag in work.tags ?? const []) {
      _profile.tagClickCounts[tag.name] =
          (_profile.tagClickCounts[tag.name] ?? 0) + 1;
    }
    await _saveProfile();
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
