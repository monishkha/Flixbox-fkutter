import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';

enum HomeTopTab { newReleases, bollywood, hollywood, tvShows }

enum HomeIndustry { all, hollywood, bollywood, tollywood }

enum HomeTypeFilter { all, movie, series }

/// Manages FlixBox unified home catalog, filters, deduplicated shelves, and hero auto-slider.
class HomeProvider extends ChangeNotifier {
  final ICatalogRepository _catalog;

  HomeProvider(this._catalog);

  final Map<String, CatalogItem> _poolMap = {};
  List<CatalogItem> _pool = const [];
  List<CatalogItem> get allItems => _pool;

  bool _loading = true;
  bool get loading => _loading;

  String? _error;
  String? get error => _error;

  HomeTopTab _topTab = HomeTopTab.newReleases;
  HomeTopTab get topTab => _topTab;

  HomeIndustry _industry = HomeIndustry.all;
  HomeIndustry get industry => _industry;

  HomeTypeFilter _typeFilter = HomeTypeFilter.all;
  HomeTypeFilter get typeFilter => _typeFilter;

  String _genreFilter = 'All';
  String get genreFilter => _genreFilter;

  int _heroIndex = 0;
  int get heroIndex => _heroIndex;

  bool _loadedRegion = false;
  bool _hasLoadedOnce = false;
  int _loadGeneration = 0;
  Timer? _heroTimer;

  static const List<String> genres = [
    'All',
    'Action',
    'Thriller',
    'Drama',
    'Comedy',
    'Sci-Fi',
    'Crime',
    'Horror',
    'Romance',
    'Animation',
    'Family',
  ];

  void ensureLoaded(bool worldRegion) {
    if (_hasLoadedOnce && _loadedRegion == worldRegion && _pool.isNotEmpty) {
      return;
    }
    loadCatalog(worldRegion: worldRegion);
  }

  Future<void> loadCatalog({required bool worldRegion, bool force = false}) async {
    final gen = ++_loadGeneration;
    _loadedRegion = worldRegion;
    _hasLoadedOnce = true;
    _error = null;

    if (force) {
      _poolMap.clear();
      _pool = const [];
    }

    // Immediate warm paint from cached catalogs
    final cachedLists = _catalog.peekUnifiedCaches(worldRegion);
    if (cachedLists.isNotEmpty) {
      for (final batch in cachedLists) {
        _mergeBatch(batch);
      }
      _loading = false;
      _startHeroTimer();
      notifyListeners();
    } else {
      _loading = _pool.isEmpty;
      notifyListeners();
    }

    try {
      await _catalog.loadAllOttAndNonOttCatalogs(worldRegion, (batch) {
        if (gen != _loadGeneration) return;
        final added = _mergeBatch(batch);
        if (added > 0 || _loading) {
          _loading = false;
          _startHeroTimer();
          notifyListeners();
        }
      });
      if (gen != _loadGeneration) return;
      _loading = false;
      if (_pool.isEmpty) {
        _error = 'Unable to load FlixBox catalog right now.';
      }
      notifyListeners();
    } catch (_) {
      if (gen != _loadGeneration) return;
      _loading = false;
      if (_pool.isEmpty) {
        _error = 'Unable to load FlixBox catalog right now.';
      }
      notifyListeners();
    }
  }

  int _mergeBatch(List<CatalogItem> batch) {
    var added = 0;
    for (final item in batch) {
      final key =
          '${item.isSeries ? 's' : 'm'}:${item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.id}';
      if (key.endsWith(':')) continue;
      final existing = _poolMap[key];
      if (existing == null) {
        _poolMap[key] = item;
        added++;
      } else if (existing.backdropPath.isEmpty && item.backdropPath.isNotEmpty) {
        _poolMap[key] = item;
        added++;
      }
    }
    if (added > 0) {
      _pool = _poolMap.values.toList();
    }
    return added;
  }

  void setTopTab(HomeTopTab tab) {
    if (_topTab == tab) return;
    _topTab = tab;
    switch (tab) {
      case HomeTopTab.newReleases:
        _industry = HomeIndustry.all;
        _typeFilter = HomeTypeFilter.all;
        break;
      case HomeTopTab.bollywood:
        _industry = HomeIndustry.bollywood;
        _typeFilter = HomeTypeFilter.all;
        break;
      case HomeTopTab.hollywood:
        _industry = HomeIndustry.hollywood;
        _typeFilter = HomeTypeFilter.all;
        break;
      case HomeTopTab.tvShows:
        _industry = HomeIndustry.all;
        _typeFilter = HomeTypeFilter.series;
        break;
    }
    _heroIndex = 0;
    notifyListeners();
  }

  void setIndustry(HomeIndustry ind) {
    if (_industry == ind) return;
    _industry = ind;
    _heroIndex = 0;
    notifyListeners();
  }

  void setTypeFilter(HomeTypeFilter filter) {
    if (_typeFilter == filter) return;
    _typeFilter = filter;
    _heroIndex = 0;
    notifyListeners();
  }

  void setGenreFilter(String genre) {
    if (_genreFilter == genre) return;
    _genreFilter = genre;
    _heroIndex = 0;
    notifyListeners();
  }

  void resetFilters() {
    _topTab = HomeTopTab.newReleases;
    _industry = HomeIndustry.all;
    _typeFilter = HomeTypeFilter.all;
    _genreFilter = 'All';
    _heroIndex = 0;
    notifyListeners();
  }

  void setHeroIndex(int idx) {
    final slides = heroSlides;
    if (slides.isEmpty) return;
    _heroIndex = idx % slides.length;
    notifyListeners();
  }

  void nextHeroSlide() {
    final slides = heroSlides;
    if (slides.length <= 1) return;
    _heroIndex = (_heroIndex + 1) % slides.length;
    notifyListeners();
  }

  void _startHeroTimer() {
    _heroTimer ??= Timer.periodic(const Duration(seconds: 7), (_) {
      nextHeroSlide();
    });
  }

  bool _matchesIndustry(CatalogItem item, HomeIndustry ind) {
    final lang = (item.raw['original_language'] ?? item.originalLanguage)
        .toString()
        .toLowerCase();
    switch (ind) {
      case HomeIndustry.all:
        return true;
      case HomeIndustry.hollywood:
        return lang == 'en' || (!item.isIndianTitle && lang.isEmpty);
      case HomeIndustry.bollywood:
        return lang == 'hi';
      case HomeIndustry.tollywood:
        return const {'te', 'ta', 'ml', 'kn'}.contains(lang);
    }
  }

  List<CatalogItem> get filteredItems {
    return _pool.where((item) {
      if (!_matchesIndustry(item, _industry)) return false;
      if (_typeFilter == HomeTypeFilter.movie && item.isSeries) return false;
      if (_typeFilter == HomeTypeFilter.series && !item.isSeries) return false;
      if (_genreFilter != 'All') {
        final target = _genreFilter.toLowerCase();
        final matches = item.genres.any((g) => g.toLowerCase().contains(target));
        if (!matches) return false;
      }
      return true;
    }).toList();
  }

  List<CatalogItem> get heroSlides {
    final source = filteredItems.isNotEmpty ? filteredItems : _pool;
    final withBackdrop = source
        .where((i) => i.backdropPath.isNotEmpty || i.posterPath.isNotEmpty)
        .toList();
    withBackdrop.sort((a, b) {
      final scoreA = (a.voteAverage ?? 0) * 10 + (a.backdropPath.isNotEmpty ? 5 : 0);
      final scoreB = (b.voteAverage ?? 0) * 10 + (b.backdropPath.isNotEmpty ? 5 : 0);
      return scoreB.compareTo(scoreA);
    });
    return withBackdrop.take(8).toList();
  }

  HomeShelves get shelves {
    final base = filteredItems;
    final used = <String>{};

    final byDate = List<CatalogItem>.from(base)
      ..sort((a, b) => b.releaseDateMs.compareTo(a.releaseDateMs));
    final byRating = List<CatalogItem>.from(base)
      ..sort((a, b) => (b.voteAverage ?? 0).compareTo(a.voteAverage ?? 0));

    final newReleases = CatalogHelpers.takeUnique(byDate, used, limit: 18);
    final trending = CatalogHelpers.takeUnique(byRating, used, limit: 18);
    final movies = CatalogHelpers.takeUnique(
      base.where((i) => !i.isSeries).toList(),
      used,
      limit: 18,
    );
    final series = CatalogHelpers.takeUnique(
      base.where((i) => i.isSeries).toList(),
      used,
      limit: 18,
    );
    final indianPicks = CatalogHelpers.takeUnique(
      base.where((i) => i.isIndianTitle).toList(),
      used,
      limit: 18,
    );
    final recentlyAdded = CatalogHelpers.takeUnique(base, used, limit: 18);

    return HomeShelves(
      newReleases: newReleases,
      trending: trending,
      movies: movies,
      series: series,
      indianPicks: indianPicks,
      recentlyAdded: recentlyAdded,
    );
  }

  @override
  void dispose() {
    _heroTimer?.cancel();
    super.dispose();
  }
}

class HomeShelves {
  final List<CatalogItem> newReleases;
  final List<CatalogItem> trending;
  final List<CatalogItem> movies;
  final List<CatalogItem> series;
  final List<CatalogItem> indianPicks;
  final List<CatalogItem> recentlyAdded;

  const HomeShelves({
    required this.newReleases,
    required this.trending,
    required this.movies,
    required this.series,
    required this.indianPicks,
    required this.recentlyAdded,
  });
}
