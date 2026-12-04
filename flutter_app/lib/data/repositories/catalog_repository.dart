import 'dart:async';
import '../../core/constants/api_config.dart';
import '../datasources/flixbox_http_client.dart';
import '../models/catalog_item.dart';

class SeriesDetailResult {
  final List<SeriesEpisode> episodes;
  final List<int> seasons;
  const SeriesDetailResult({required this.episodes, required this.seasons});
}

abstract interface class ICatalogRepository {
  void setWorldRegion(bool world);
  List<CatalogItem>? peekBrowse(
    String type,
    String apiBrand, {
    String tab = 'All',
    int limit = 0,
    bool? worldRegion,
  });
  List<CatalogItem>? peekOttIndia(String type, String apiBrand);
  List<List<CatalogItem>> peekUnifiedCaches(bool worldRegion);

  Future<List<String>> loadDashboardCategories(String apiBrand);
  Future<List<CatalogItem>> loadBrowseData(
    String type,
    String apiBrand, {
    String tab = 'All',
    int limit = 0,
    bool? worldRegion,
  });
  Future<List<CatalogItem>> loadLanguageData(
    String type,
    String brand,
    String language,
  );
  Future<List<CatalogItem>> loadBrandLanguageMerged(
    String apiBrand,
    String langCode,
  );
  Future<List<CatalogItem>> loadOttIndiaCatalog(String type, String apiBrand);
  Future<List<CatalogItem>> loadAllIndianLanguages(String apiBrand);
  Future<int> loadAllOttAndNonOttCatalogs(
    bool worldRegion,
    void Function(List<CatalogItem> batch) onBatch,
  );
  Future<List<CatalogItem>> searchMovies(String query, {int skip = 0, int limit = 24});
  Future<SeriesDetailResult> loadSeriesDetail(CatalogItem item);
  Future<List<LiveChannel>> loadLiveTvChannels();
}

class CatalogRepositoryImpl implements ICatalogRepository {
  final FlixBoxHttpClient _http;

  CatalogRepositoryImpl(this._http);

  @override
  void setWorldRegion(bool world) {
    _http.worldRegionMode = world;
  }

  List<CatalogItem> _extractItems(dynamic payload) {
    dynamic list;
    if (payload is List) {
      list = payload;
    } else if (payload is Map) {
      list = payload['data'] ?? payload['items'] ?? payload['results'] ?? const [];
    } else {
      list = const [];
    }
    if (list is! List) return const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(CatalogItem.fromJson)
        .toList();
  }

  @override
  List<CatalogItem>? peekBrowse(
    String type,
    String apiBrand, {
    String tab = 'All',
    int limit = 0,
    bool? worldRegion,
  }) {
    final params = <String, dynamic>{
      'type': type,
      'brand': apiBrand.isEmpty ? 'all' : apiBrand,
      'tab': tab.isEmpty ? 'All' : tab,
      if (limit > 0) 'limit': limit,
    };
    final uri = _http.buildUri(
      '/catalog/category',
      params: params,
      worldRegionOverride: worldRegion,
    );
    final raw = _http.peekCache(uri);
    if (raw == null) return null;
    final items = _extractItems(raw);
    return limit > 0 ? items.take(limit).toList() : items;
  }

  List<CatalogItem>? _peekLang(String type, String brand, String lang) {
    final uri = _http.buildUri(
      '/catalog/category',
      params: {
        'type': type,
        'brand': brand.isEmpty ? 'all' : brand,
        'tab': 'All',
        'language': lang,
      },
      worldRegionOverride: false,
    );
    final raw = _http.peekCache(uri);
    if (raw == null) return null;
    return _extractItems(raw);
  }

  @override
  List<CatalogItem>? peekOttIndia(String type, String apiBrand) {
    final brand = apiBrand.isEmpty ? 'all' : apiBrand;
    final combined = <CatalogItem>[
      ...(_peekLang(type, brand, 'hi') ?? const []),
      ...(_peekLang(type, brand, 'ta') ?? const []),
      ...(_peekLang(type, brand, 'te') ?? const []),
      ...(_peekLang(type, brand, 'ml') ?? const []),
    ];
    if (combined.isEmpty) return null;
    return _dedupeById(combined);
  }

  @override
  List<List<CatalogItem>> peekUnifiedCaches(bool worldRegion) {
    final lists = <List<CatalogItem>>[
      peekBrowse('movie', 'all', worldRegion: worldRegion) ?? const [],
      peekBrowse('series', 'all', worldRegion: worldRegion) ?? const [],
      peekBrowse('movie', 'none', worldRegion: worldRegion) ?? const [],
      peekBrowse('series', 'none', worldRegion: worldRegion) ?? const [],
      _peekLang('movie', 'none', 'hi') ?? const [],
      _peekLang('series', 'none', 'hi') ?? const [],
      _peekLang('movie', 'all', 'hi') ?? const [],
      _peekLang('series', 'all', 'hi') ?? const [],
    ];
    for (final brand in ApiConfig.allOttBrands) {
      lists.add(peekBrowse('movie', brand, worldRegion: worldRegion) ?? const []);
      lists.add(peekBrowse('series', brand, worldRegion: worldRegion) ?? const []);
    }
    return lists.where((l) => l.isNotEmpty).toList();
  }

  List<CatalogItem> _dedupeById(List<CatalogItem> input) {
    final seen = <String>{};
    final out = <CatalogItem>[];
    for (final item in input) {
      final k = '${item.type}:${item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.title.toLowerCase()}';
      if (seen.add(k)) out.add(item);
    }
    return out;
  }

  @override
  Future<List<String>> loadDashboardCategories(String apiBrand) async {
    try {
      final res = await _http.getJson(
        '/catalog/categories',
        params: {'brand': apiBrand.isEmpty ? 'none' : apiBrand},
      );
      final list = res is List
          ? res
          : (res is Map && res['data'] is List ? res['data'] as List : const []);
      final seen = <String>{};
      final names = <String>[];
      for (final entry in list) {
        final label = entry is String
            ? entry
            : entry is Map
                ? (entry['name'] ?? entry['label'] ?? '').toString()
                : '';
        if (label.isNotEmpty && seen.add(label.toLowerCase())) {
          names.add(label);
        }
      }
      return names.isNotEmpty ? names : const ['All'];
    } catch (_) {
      return const ['All'];
    }
  }

  @override
  Future<List<CatalogItem>> loadBrowseData(
    String type,
    String apiBrand, {
    String tab = 'All',
    int limit = 0,
    bool? worldRegion,
  }) async {
    final params = <String, dynamic>{
      'type': type,
      'brand': apiBrand.isEmpty ? 'all' : apiBrand,
      'tab': tab.isEmpty ? 'All' : tab,
      if (limit > 0) 'limit': limit,
    };
    final data = await _http.getJson(
      '/catalog/category',
      params: params,
      worldRegionOverride: worldRegion,
    );
    final items = _extractItems(data);
    return limit > 0 ? items.take(limit).toList() : items;
  }

  @override
  Future<List<CatalogItem>> loadLanguageData(
    String type,
    String brand,
    String language,
  ) async {
    final data = await _http.getJson(
      '/catalog/category',
      params: {
        'type': type,
        'brand': brand.isEmpty ? 'all' : brand,
        'tab': 'All',
        'language': language,
      },
      worldRegionOverride: false,
    );
    return _extractItems(data);
  }

  @override
  Future<List<CatalogItem>> loadBrandLanguageMerged(
    String apiBrand,
    String langCode,
  ) async {
    if (langCode == 'all') {
      final results = await Future.wait([
        loadBrowseData('movie', apiBrand).catchError((_) => <CatalogItem>[]),
        loadBrowseData('series', apiBrand).catchError((_) => <CatalogItem>[]),
      ]);
      return [...results[0], ...results[1]];
    }
    final results = await Future.wait([
      loadLanguageData('movie', apiBrand, langCode).catchError((_) => <CatalogItem>[]),
      loadLanguageData('series', apiBrand, langCode).catchError((_) => <CatalogItem>[]),
    ]);
    return [...results[0], ...results[1]];
  }

  @override
  Future<List<CatalogItem>> loadOttIndiaCatalog(
    String type,
    String apiBrand,
  ) async {
    final brand = apiBrand.isEmpty ? 'all' : apiBrand;
    const langs = ['hi', 'ta', 'te', 'ml'];
    final batches = await Future.wait(
      langs.map((l) => loadLanguageData(type, brand, l).catchError((_) => <CatalogItem>[])),
    );
    final deduped = _dedupeById(batches.expand((e) => e).toList());
    if (deduped.length >= 12) return deduped;

    final fallback = await loadBrowseData(type, brand, worldRegion: false)
        .catchError((_) => <CatalogItem>[]);
    return _dedupeById([...deduped, ...fallback]);
  }

  @override
  Future<List<CatalogItem>> loadAllIndianLanguages(String apiBrand) async {
    const langs = ['hi', 'te', 'ta', 'ml'];
    final brand = apiBrand.isEmpty ? 'none' : apiBrand;
    final jobs = langs.expand((l) => [
          loadLanguageData('movie', brand, l).catchError((_) => <CatalogItem>[]),
          loadLanguageData('series', brand, l).catchError((_) => <CatalogItem>[]),
        ]);
    final res = await Future.wait(jobs);
    return _dedupeById(res.expand((e) => e).toList());
  }

  @override
  Future<int> loadAllOttAndNonOttCatalogs(
    bool worldRegion,
    void Function(List<CatalogItem> batch) onBatch,
  ) async {
    var found = 0;
    void emit(List<CatalogItem> batch) {
      if (batch.isNotEmpty) {
        found += batch.length;
        onBatch(batch);
      }
    }

    final primaryJobs = [
      loadBrowseData('movie', 'all', worldRegion: worldRegion)
          .then(emit)
          .catchError((_) {}),
      loadBrowseData('series', 'all', worldRegion: worldRegion)
          .then(emit)
          .catchError((_) {}),
      loadBrowseData('movie', 'none', worldRegion: worldRegion)
          .then(emit)
          .catchError((_) {}),
      loadBrowseData('series', 'none', worldRegion: worldRegion)
          .then(emit)
          .catchError((_) {}),
    ];

    final lazyTasks = <Future<void> Function()>[
      for (final brand in ApiConfig.allOttBrands) ...[
        () => loadBrowseData('movie', brand, worldRegion: worldRegion)
            .then(emit)
            .catchError((_) {}),
        () => loadBrowseData('series', brand, worldRegion: worldRegion)
            .then(emit)
            .catchError((_) {}),
      ],
      for (final lang in const ['hi', 'te', 'ta', 'ml']) ...[
        () => loadLanguageData('movie', 'none', lang).then(emit).catchError((_) {}),
        () => loadLanguageData('series', 'none', lang).then(emit).catchError((_) {}),
        () => loadLanguageData('movie', 'all', lang).then(emit).catchError((_) {}),
        () => loadLanguageData('series', 'all', lang).then(emit).catchError((_) {}),
      ],
    ];

    Future<void> runBatched() async {
      const batchSize = 3;
      for (var i = 0; i < lazyTasks.length; i += batchSize) {
        final end = (i + batchSize < lazyTasks.length) ? i + batchSize : lazyTasks.length;
        await Future.wait(lazyTasks.sublist(i, end).map((fn) => fn()));
        if (end < lazyTasks.length) {
          await Future<void>.delayed(const Duration(milliseconds: 180));
        }
      }
    }

    await Future.wait(primaryJobs);
    if (found == 0) {
      await runBatched();
    } else {
      unawaited(runBatched());
    }
    return found;
  }

  @override
  Future<List<CatalogItem>> searchMovies(
    String query, {
    int skip = 0,
    int limit = 24,
  }) async {
    final data = await _http.getJson(
      '/catalog/search',
      params: {'query': query, 'skip': skip, 'limit': limit},
    );
    return _extractItems(data).take(limit).toList();
  }

  @override
  Future<SeriesDetailResult> loadSeriesDetail(CatalogItem item) async {
    final episodes = <SeriesEpisode>[];
    final seasonsSet = <int>{};

    void parseSeasonList(dynamic list, int fallbackSeason) {
      if (list is! List) return;
      var idx = 1;
      for (final raw in list) {
        if (raw is! Map) continue;
        final season =
            int.tryParse((raw['season'] ?? raw['season_number'] ?? fallbackSeason).toString()) ??
                fallbackSeason;
        final epNum =
            int.tryParse((raw['episode'] ?? raw['episode_number'] ?? idx).toString()) ?? idx;
        final rawTitle = (raw['title'] ?? raw['name'] ?? '').toString().trim();
        final title = rawTitle.isNotEmpty && !rawTitle.contains('\${')
            ? rawTitle
            : 'Episode $epNum';
        seasonsSet.add(season);
        episodes.add(SeriesEpisode(
          season: season,
          episode: epNum,
          title: title,
          overview: (raw['overview'] ?? raw['description'] ?? '').toString(),
          thumbnail: (raw['still_path'] ?? raw['thumbnail'] ?? raw['image'] ?? '').toString(),
          url: (raw['url'] ?? raw['link'])?.toString(),
          durationMin: int.tryParse((raw['runtime'] ?? '').toString()),
        ));
        idx++;
      }
    }

    final imdb = item.effectiveImdbId;
    final tmdb = item.effectiveTmdbId;
    final paths = <String>[
      if (imdb.isNotEmpty) '/catalog/meta/series/$imdb',
      if (tmdb.isNotEmpty) '/catalog/series/$tmdb',
      if (item.id.isNotEmpty) '/catalog/detail/${item.id}',
    ];

    for (final p in paths) {
      try {
        final res = await _http.getJson(p);
        if (res is Map) {
          final meta = res['meta'] is Map ? res['meta'] as Map : res;
          if (meta['videos'] is List) {
            parseSeasonList(meta['videos'], 1);
          }
          if (meta['episodes'] is List) {
            parseSeasonList(meta['episodes'], 1);
          }
          if (meta['seasons'] is List) {
            for (final s in meta['seasons'] as List) {
              if (s is Map) {
                final sNum =
                    int.tryParse((s['season_number'] ?? s['season'] ?? 1).toString()) ?? 1;
                if (sNum > 0) seasonsSet.add(sNum);
                if (s['episodes'] is List) parseSeasonList(s['episodes'], sNum);
              }
            }
          }
          if (episodes.isNotEmpty) break;
        }
      } catch (_) {}
    }

    final sortedSeasons = seasonsSet.where((s) => s > 0).toList()..sort();
    episodes.sort((a, b) =>
        a.season != b.season ? a.season.compareTo(b.season) : a.episode.compareTo(b.episode));
    return SeriesDetailResult(
      episodes: episodes,
      seasons: sortedSeasons.isNotEmpty ? sortedSeasons : const [1],
    );
  }

  @override
  Future<List<LiveChannel>> loadLiveTvChannels() async {
    final data = await _http.getJson('/live-tv/channels');
    final list = data is List
        ? data
        : (data is Map
            ? (data['channels'] ?? data['data'] ?? data['items'] ?? const [])
            : const []);
    if (list is! List) return const [];
    final out = <LiveChannel>[];
    var idx = 0;
    for (final entry in list) {
      if (entry is! Map) continue;
      final url = (entry['url'] ?? entry['streamUrl'] ?? entry['stream_url'] ?? '')
          .toString()
          .trim();
      if (url.isEmpty) continue;
      out.add(LiveChannel(
        id: (entry['id'] ?? 'ch_$idx').toString(),
        name: (entry['name'] ?? entry['title'] ?? 'Channel ${idx + 1}').toString(),
        category: (entry['category'] ?? entry['group'] ?? 'General').toString(),
        logo: (entry['logo'] ?? entry['image'] ?? entry['tvg_logo'] ?? '').toString(),
        url: url,
      ));
      idx++;
    }
    return out;
  }
}
