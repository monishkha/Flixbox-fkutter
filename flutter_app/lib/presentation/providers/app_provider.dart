import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/constants/platforms.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/storage_repository.dart';

/// Global application shell state (active OTT platform, region, saved watchlist,
/// continue watching history, and splash intro orchestration).
class AppProvider extends ChangeNotifier {
  final IStorageRepository _storage;
  final ICatalogRepository _catalog;

  AppProvider(this._storage, this._catalog) {
    _hydrate();
  }

  OttPlatform _activePlatform = OttPlatforms.all.first;
  OttPlatform get activePlatform => _activePlatform;

  bool _worldRegion = false;
  bool get worldRegion => _worldRegion;

  Set<String> _savedIds = {};
  Set<String> get savedIds => Set.unmodifiable(_savedIds);

  List<ContinueWatchingEntry> _continueWatching = const [];
  List<ContinueWatchingEntry> get continueWatching =>
      List.unmodifiable(_continueWatching);

  OttPlatform? _splashPlatform = OttPlatforms.all.first;
  OttPlatform? get splashPlatform => _splashPlatform;

  bool _isAppLaunchSplash = true;
  bool get isAppLaunchSplash => _isAppLaunchSplash;

  bool _hydrated = false;
  bool get hydrated => _hydrated;

  Future<void> _hydrate() async {
    try {
      final results = await Future.wait([
        _storage.loadSavedIds(),
        _storage.loadContinueWatching(),
        _storage.loadWorldRegion(),
      ]);
      _savedIds = results[0] as Set<String>;
      _continueWatching = results[1] as List<ContinueWatchingEntry>;
      _worldRegion = results[2] as bool;
      _catalog.setWorldRegion(_worldRegion);
    } catch (_) {
      // Keep defaults on storage read error.
    } finally {
      _hydrated = true;
      notifyListeners();
    }
  }

  void dismissSplash() {
    if (_splashPlatform == null) return;
    _splashPlatform = null;
    _isAppLaunchSplash = false;
    notifyListeners();
  }

  void selectPlatform(OttPlatform platform, {bool showSplash = true}) {
    if (platform.id == _activePlatform.id) return;
    _activePlatform = platform;
    if (showSplash && platform.id != 'desiflix' && platform.id != 'live_tv') {
      _isAppLaunchSplash = false;
      _splashPlatform = platform;
    } else {
      _splashPlatform = null;
    }
    notifyListeners();
  }

  Future<void> toggleWorldRegion() async {
    _worldRegion = !_worldRegion;
    _catalog.setWorldRegion(_worldRegion);
    notifyListeners();
    unawaited(_storage.saveWorldRegion(_worldRegion));
  }

  bool isSaved(CatalogItem item) {
    final key = item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.id;
    return _savedIds.contains(key) || _savedIds.contains(item.id);
  }

  Future<void> toggleSaved(CatalogItem item) async {
    final key = item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.id;
    if (key.isEmpty) return;
    final next = Set<String>.from(_savedIds);
    if (next.contains(key) || next.contains(item.id)) {
      next.remove(key);
      next.remove(item.id);
    } else {
      next.add(key);
    }
    _savedIds = next;
    notifyListeners();
    unawaited(_storage.saveSavedIds(_savedIds));
  }

  ContinueWatchingEntry? findResumeEntry(CatalogItem item) {
    final id = item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.id;
    for (final entry in _continueWatching) {
      if (entry.id == id || entry.item.id == item.id) {
        return entry;
      }
    }
    return null;
  }

  List<ContinueWatchingEntry> continueWatchingForPlatform(String platformId) {
    if (platformId == 'desiflix') return _continueWatching;
    final matching = _continueWatching
        .where((e) => e.platformId == platformId || e.platformId == 'desiflix')
        .toList();
    return matching;
  }

  Future<void> saveProgress({
    required CatalogItem item,
    required String platformId,
    required int positionMs,
    required int durationMs,
    int? season,
    int? episode,
  }) async {
    if (item.type == 'live' || durationMs <= 0 || positionMs < 3000) return;
    final id = item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.id;
    if (id.isEmpty) return;

    final ratio = positionMs / durationMs;
    final next = _continueWatching.where((e) => e.id != id).toList();
    if (ratio < 0.94) {
      next.insert(
        0,
        ContinueWatchingEntry(
          id: id,
          platformId: platformId,
          positionMs: positionMs,
          durationMs: durationMs,
          season: season,
          episode: episode,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
          item: item,
        ),
      );
    }
    _continueWatching = next.take(20).toList();
    notifyListeners();
    unawaited(_storage.saveContinueWatching(_continueWatching));
  }

  Future<void> removeContinueWatching(String id) async {
    _continueWatching = _continueWatching.where((e) => e.id != id).toList();
    notifyListeners();
    unawaited(_storage.saveContinueWatching(_continueWatching));
  }
}
