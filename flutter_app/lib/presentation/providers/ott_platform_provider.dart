import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/constants/platforms.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';

class OttShelfSection {
  final String title;
  final String? eyebrow;
  final List<CatalogItem> items;
  final bool ranked;
  final String variant; // poster | tall | landscape | appleRanked
  final bool showBrandBadge;

  const OttShelfSection({
    required this.title,
    this.eyebrow,
    required this.items,
    this.ranked = false,
    this.variant = 'poster',
    this.showBrandBadge = true,
  });
}

/// Manages per-OTT platform catalog loading, tabs, ZEE5 universes/languages,
/// Apple TV+ genre pills, hero carousel, and platform-authentic deduplicated shelves.
class OttPlatformProvider extends ChangeNotifier {
  final ICatalogRepository _catalog;

  OttPlatformProvider(this._catalog);

  String _activePlatformId = '';
  bool _loadedWorldRegion = false;
  int _loadGeneration = 0;

  List<CatalogItem> _movies = const [];
  List<CatalogItem> _series = const [];
  List<CatalogItem> _zee5LangItems = const [];

  bool _loading = true;
  bool get loading => _loading;

  bool _loadingZee5Lang = false;
  bool get loadingZee5Lang => _loadingZee5Lang;

  String? _error;
  String? get error => _error;

  String _selectedTab = 'All';
  String get selectedTab => _selectedTab;

  String _appleGenre = 'All';
  String get appleGenre => _appleGenre;

  String _zee5Universe = 'Premium';
  String get zee5Universe => _zee5Universe;

  String _zee5Language = 'all';
  String get zee5Language => _zee5Language;

  int _heroIndex = 0;
  int get heroIndex => _heroIndex;

  Timer? _heroTimer;

  List<CatalogItem> get allCombined {
    if (_activePlatformId == 'zee5' &&
        _zee5Language != 'all' &&
        _zee5LangItems.isNotEmpty) {
      return _zee5LangItems;
    }
    final seen = <String>{};
    final out = <CatalogItem>[];
    for (final item in [..._movies, ..._series]) {
      final k = '${item.isSeries ? 's' : 'm'}:${item.effectiveTmdbId}';
      if (seen.add(k)) out.add(item);
    }
    return out;
  }

  void ensureLoaded(OttPlatform platform, {required bool worldRegion}) {
    if (_activePlatformId == platform.id &&
        _loadedWorldRegion == worldRegion &&
        (_movies.isNotEmpty || _series.isNotEmpty || _loading)) {
      return;
    }
    loadPlatform(platform, worldRegion: worldRegion);
  }

  Future<void> loadPlatform(
    OttPlatform platform, {
    required bool worldRegion,
    bool force = false,
  }) async {
    final gen = ++_loadGeneration;
    final switchingPlatform = _activePlatformId != platform.id;
    _activePlatformId = platform.id;
    _loadedWorldRegion = worldRegion;
    _error = null;
    _heroIndex = 0;

    if (switchingPlatform) {
      final tabs = OttPlatforms.browseTabs[platform.id] ?? const ['All'];
      _selectedTab = tabs.first;
      _appleGenre = 'All';
      _zee5Universe = 'Premium';
      _zee5Language = 'all';
      _zee5LangItems = const [];
    }

    final useIndiaMode = !worldRegion && platform.supportsWorldRegion;
    final cachedMovies = useIndiaMode
        ? _catalog.peekOttIndia('movie', platform.apiBrand)
        : _catalog.peekBrowse('movie', platform.apiBrand, worldRegion: worldRegion);
    final cachedSeries = useIndiaMode
        ? _catalog.peekOttIndia('series', platform.apiBrand)
        : _catalog.peekBrowse('series', platform.apiBrand, worldRegion: worldRegion);

    if (!force &&
        ((cachedMovies != null && cachedMovies.isNotEmpty) ||
            (cachedSeries != null && cachedSeries.isNotEmpty))) {
      _movies = cachedMovies ?? const [];
      _series = cachedSeries ?? const [];
      _loading = false;
      _configureHeroTimer(platform.id);
      notifyListeners();
    } else {
      _movies = const [];
      _series = const [];
      _loading = true;
      notifyListeners();
    }

    try {
      final results = await Future.wait([
        (useIndiaMode
                ? _catalog.loadOttIndiaCatalog('movie', platform.apiBrand)
                : _catalog.loadBrowseData(
                    'movie',
                    platform.apiBrand,
                    worldRegion: worldRegion,
                  ))
            .catchError((_) => <CatalogItem>[]),
        (useIndiaMode
                ? _catalog.loadOttIndiaCatalog('series', platform.apiBrand)
                : _catalog.loadBrowseData(
                    'series',
                    platform.apiBrand,
                    worldRegion: worldRegion,
                  ))
            .catchError((_) => <CatalogItem>[]),
      ]);

      if (gen != _loadGeneration) return;
      _movies = results[0];
      _series = results[1];
      _loading = false;
      if (_movies.isEmpty && _series.isEmpty) {
        _error = 'No titles found for ${platform.name} right now.';
      }
      _configureHeroTimer(platform.id);
      notifyListeners();
    } catch (_) {
      if (gen != _loadGeneration) return;
      _loading = false;
      _error = 'Could not load ${platform.name} catalog.';
      notifyListeners();
    }
  }

  void _configureHeroTimer(String platformId) {
    _heroTimer?.cancel();
    if (platformId == 'prime' || platformId == 'apple' || platformId == 'hotstar') {
      _heroTimer = Timer.periodic(const Duration(seconds: 7), (_) {
        nextHeroSlide();
      });
    }
  }

  void setSelectedTab(String tab) {
    if (_selectedTab == tab) return;
    _selectedTab = tab;
    _heroIndex = 0;
    notifyListeners();
  }

  void setAppleGenre(String genre) {
    if (_appleGenre == genre) return;
    _appleGenre = genre;
    _heroIndex = 0;
    notifyListeners();
  }

  void setZee5Universe(String universe) {
    if (_zee5Universe == universe) return;
    _zee5Universe = universe;
    _heroIndex = 0;
    notifyListeners();
  }

  Future<void> setZee5Language(String langCode) async {
    if (_zee5Language == langCode) return;
    _zee5Language = langCode;
    _heroIndex = 0;
    if (langCode == 'all') {
      _zee5LangItems = const [];
      _loadingZee5Lang = false;
      notifyListeners();
      return;
    }
    _loadingZee5Lang = true;
    notifyListeners();
    try {
      final items = await _catalog.loadBrandLanguageMerged('zee5', langCode);
      if (_zee5Language != langCode) return;
      _zee5LangItems = items;
    } catch (_) {
      _zee5LangItems = const [];
    } finally {
      _loadingZee5Lang = false;
      notifyListeners();
    }
  }

  void setHeroIndex(int idx) {
    _heroIndex = idx < 0 ? 0 : idx;
    notifyListeners();
  }

  void nextHeroSlide() {
    final maxSlides =
        OttPlatforms.tokensFor(OttPlatforms.byId(_activePlatformId)).heroSlidesCount;
    if (maxSlides <= 1) return;
    _heroIndex = (_heroIndex + 1) % maxSlides;
    notifyListeners();
  }

  List<CatalogItem> filteredFor(OttPlatform platform, Set<String> savedIds) {
    var base = allCombined;
    if (platform.id == 'zee5') {
      base = base
          .where((i) => CatalogHelpers.matchesZee5Universe(i, _zee5Universe))
          .toList();
    } else if (platform.id == 'apple') {
      if (_appleGenre != 'All') {
        final target = _appleGenre.toLowerCase();
        base = base
            .where((i) => i.genres.any((g) => g.toLowerCase().contains(target)))
            .toList();
      }
    } else {
      base = base
          .where((i) => CatalogHelpers.matchesProviderCategory(
                i,
                _selectedTab,
                platform.id,
                savedIds,
              ))
          .toList();
    }
    return base;
  }

  List<CatalogItem> heroSlidesFor(OttPlatform platform, Set<String> savedIds) {
    final tokens = OttPlatforms.tokensFor(platform);
    final source = filteredFor(platform, savedIds);
    final pool = source.isNotEmpty ? source : allCombined;
    final sorted = List<CatalogItem>.from(pool)
      ..sort((a, b) {
        final sa = (a.voteAverage ?? 0) * 10 + (a.backdropPath.isNotEmpty ? 6 : 0);
        final sb = (b.voteAverage ?? 0) * 10 + (b.backdropPath.isNotEmpty ? 6 : 0);
        return sb.compareTo(sa);
      });
    return sorted.take(tokens.heroSlidesCount).toList();
  }

  List<OttShelfSection> shelvesFor(OttPlatform platform, Set<String> savedIds) {
    final base = filteredFor(platform, savedIds);
    final used = <String>{};
    final shelves = <OttShelfSection>[];

    final byRating = List<CatalogItem>.from(base)
      ..sort((a, b) => (b.voteAverage ?? 0).compareTo(a.voteAverage ?? 0));
    final byDate = List<CatalogItem>.from(base)
      ..sort((a, b) => b.releaseDateMs.compareTo(a.releaseDateMs));
    final onlySeries = base.where((i) => i.isSeries).toList();
    final onlyMovies = base.where((i) => !i.isSeries).toList();

    void addShelf({
      required String title,
      String? eyebrow,
      required List<CatalogItem> source,
      int limit = 16,
      bool ranked = false,
      String variant = 'poster',
      bool showBrandBadge = true,
    }) {
      final taken = CatalogHelpers.takeUnique(source, used, limit: limit);
      if (taken.isNotEmpty) {
        shelves.add(OttShelfSection(
          title: title,
          eyebrow: eyebrow,
          items: taken,
          ranked: ranked,
          variant: variant,
          showBrandBadge: showBrandBadge,
        ));
      }
    }

    switch (platform.id) {
      case 'netflix':
        addShelf(
          title: 'Top 10 in India Today',
          eyebrow: 'NETFLIX RANKINGS',
          source: byRating,
          limit: 10,
          ranked: true,
          variant: 'tall',
        );
        addShelf(
          title: 'Trending Now',
          source: byDate,
          variant: 'poster',
        );
        addShelf(
          title: 'Binge-Worthy TV Shows',
          source: onlySeries,
          variant: 'poster',
        );
        addShelf(
          title: 'Critically Acclaimed Films',
          source: onlyMovies,
          variant: 'poster',
        );
        break;

      case 'prime':
        addShelf(
          title: 'Top 10 in India',
          eyebrow: 'INCLUDED WITH PRIME',
          source: byRating,
          limit: 10,
          ranked: true,
          variant: 'poster',
        );
        addShelf(
          title: 'Amazon Originals & Exclusives',
          source: byDate,
          variant: 'landscape',
        );
        addShelf(
          title: 'Popular Movies on Prime',
          source: onlyMovies,
          variant: 'poster',
        );
        addShelf(
          title: 'Popular TV Series',
          source: onlySeries,
          variant: 'poster',
        );
        break;

      case 'apple':
        addShelf(
          title: 'Top Chart · Apple TV+',
          eyebrow: 'APPLE ORIGINALS',
          source: byRating,
          limit: 10,
          ranked: true,
          variant: 'appleRanked',
        );
        addShelf(
          title: 'Newest Releases',
          source: byDate,
          variant: 'landscape',
        );
        addShelf(
          title: 'Critically Acclaimed Series',
          source: onlySeries,
          variant: 'poster',
        );
        addShelf(
          title: 'Apple Original Films',
          source: onlyMovies,
          variant: 'poster',
        );
        break;

      case 'hotstar':
        addShelf(
          title: 'Hotstar Specials',
          eyebrow: 'TRENDING IN INDIA',
          source: byRating,
          variant: 'poster',
        );
        addShelf(
          title: 'Latest Releases',
          source: byDate,
          variant: 'poster',
        );
        addShelf(
          title: 'Blockbuster Movies',
          source: onlyMovies,
          variant: 'poster',
        );
        addShelf(
          title: 'Must-Watch Shows',
          source: onlySeries,
          variant: 'poster',
        );
        break;

      case 'zee5':
        addShelf(
          title: 'ZEE5 Originals & Exclusives',
          eyebrow: _zee5Universe.toUpperCase(),
          source: byRating,
          variant: 'poster',
        );
        addShelf(
          title: 'Fresh Arrivals',
          source: byDate,
          variant: 'poster',
        );
        addShelf(
          title: 'Hit Movies',
          source: onlyMovies,
          variant: 'poster',
        );
        addShelf(
          title: 'Popular Web Series',
          source: onlySeries,
          variant: 'poster',
        );
        break;

      default:
        addShelf(
          title: 'Top Picks on ${platform.name}',
          eyebrow: OttPlatforms.tokensFor(platform).eyebrow,
          source: byRating,
          variant: 'poster',
        );
        addShelf(
          title: 'New & Trending',
          source: byDate,
          variant: 'poster',
        );
        addShelf(
          title: 'Popular Movies',
          source: onlyMovies,
          variant: 'poster',
        );
        addShelf(
          title: 'Popular Shows',
          source: onlySeries,
          variant: 'poster',
        );
        break;
    }

    // Dynamic genre shelves for depth
    final genreBuckets = <String, List<CatalogItem>>{};
    for (final item in base) {
      for (final g in item.genres) {
        genreBuckets.putIfAbsent(g, () => []).add(item);
      }
    }
    final topGenres = genreBuckets.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    for (final entry in topGenres.take(4)) {
      addShelf(
        title: '${entry.key} on ${platform.shortName}',
        source: entry.value,
        limit: 14,
      );
    }

    return shelves;
  }

  @override
  void dispose() {
    _heroTimer?.cancel();
    super.dispose();
  }
}
