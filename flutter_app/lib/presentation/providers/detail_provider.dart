import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/playback_repository.dart';

enum DetailTab { episodes, related, details }

/// Manages Movie/Series detail view: seasons, episodes, related titles, like state,
/// and instant background playback prefetching so pressing Play starts immediately.
class DetailProvider extends ChangeNotifier {
  final ICatalogRepository _catalog;
  final IPlaybackRepository _playback;
  final CatalogItem item;
  final List<CatalogItem> catalogPool;

  DetailProvider({
    required ICatalogRepository catalog,
    required IPlaybackRepository playback,
    required this.item,
    required this.catalogPool,
    int? initialSeason,
  })  : _catalog = catalog,
        _playback = playback,
        _selectedSeason = initialSeason ?? 1,
        _selectedTab = item.isSeries ? DetailTab.episodes : DetailTab.related {
    _init();
  }

  List<SeriesEpisode> _episodes = const [];
  List<SeriesEpisode> get episodes => _episodes;

  List<int> _seasons = const [1];
  List<int> get seasons => _seasons;

  int _selectedSeason;
  int get selectedSeason => _selectedSeason;

  DetailTab _selectedTab;
  DetailTab get selectedTab => _selectedTab;

  bool _loadingEpisodes = false;
  bool get loadingEpisodes => _loadingEpisodes;

  bool _liked = false;
  bool get liked => _liked;

  List<CatalogItem> _relatedItems = const [];
  List<CatalogItem> get relatedItems => _relatedItems;

  List<SeriesEpisode> get seasonEpisodes {
    final list = _episodes.where((e) => e.season == _selectedSeason).toList();
    if (list.isNotEmpty) return list;
    return _episodes;
  }

  void _init() {
    _computeRelated();
    // Kick off fast-first prefetch right away while user reads synopsis!
    if (item.isSeries) {
      _playback.prefetch(item, season: _selectedSeason, episode: 1);
      unawaited(_loadEpisodes());
    } else {
      _playback.prefetch(item);
    }
  }

  void _computeRelated() {
    final targetGenres = item.genres.map((g) => g.toLowerCase()).toSet();
    final scored = <(CatalogItem, int)>[];
    for (final cand in catalogPool) {
      if (cand.effectiveTmdbId == item.effectiveTmdbId && cand.isSeries == item.isSeries) {
        continue;
      }
      var score = 0;
      if (cand.isSeries == item.isSeries) score += 2;
      for (final g in cand.genres) {
        if (targetGenres.contains(g.toLowerCase())) score += 3;
      }
      if (score > 0 || scored.length < 18) {
        scored.add((cand, score));
      }
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    _relatedItems = scored.map((e) => e.$1).take(12).toList();
  }

  Future<void> _loadEpisodes() async {
    _loadingEpisodes = true;
    notifyListeners();
    try {
      final result = await _catalog.loadSeriesDetail(item);
      _episodes = result.episodes;
      _seasons = result.seasons.isNotEmpty ? result.seasons : const [1];
      if (!_seasons.contains(_selectedSeason)) {
        _selectedSeason = _seasons.first;
      }
    } catch (_) {
      _episodes = const [];
      _seasons = const [1];
    } finally {
      _loadingEpisodes = false;
      notifyListeners();
    }
  }

  void setSeason(int season) {
    if (_selectedSeason == season) return;
    _selectedSeason = season;
    _playback.prefetch(item, season: season, episode: 1);
    notifyListeners();
  }

  void setTab(DetailTab tab) {
    if (_selectedTab == tab) return;
    _selectedTab = tab;
    notifyListeners();
  }

  void toggleLiked() {
    _liked = !_liked;
    notifyListeners();
  }

  void prefetchEpisode(int season, int episode) {
    _playback.prefetch(item, season: season, episode: episode);
  }
}
