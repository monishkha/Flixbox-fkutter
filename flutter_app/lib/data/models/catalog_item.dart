import 'dart:convert';
import '../../core/constants/api_config.dart';

class CastMember {
  final String name;
  final String? character;
  final String? profilePath;

  const CastMember({required this.name, this.character, this.profilePath});

  factory CastMember.fromMap(Map<String, dynamic> map) => CastMember(
        name: (map['name'] ?? '').toString(),
        character: map['character']?.toString(),
        profilePath: map['profile_path']?.toString(),
      );
}

class SeriesEpisode {
  final int season;
  final int episode;
  final String title;
  final String overview;
  final String thumbnail;
  final String? url;
  final int? durationMin;

  const SeriesEpisode({
    required this.season,
    required this.episode,
    required this.title,
    required this.overview,
    required this.thumbnail,
    this.url,
    this.durationMin,
  });
}

class LiveChannel {
  final String id;
  final String name;
  final String category;
  final String logo;
  final String url;

  const LiveChannel({
    required this.id,
    required this.name,
    required this.category,
    required this.logo,
    required this.url,
  });

  CatalogItem toCatalogItem() => CatalogItem(
        id: 'live-$id',
        tmdbId: id,
        type: 'live',
        title: name,
        overview: category,
        year: '',
        voteAverage: null,
        posterPath: logo,
        backdropPath: logo,
        genres: [category],
        platforms: const ['live_tv'],
        originalLanguage: '',
        raw: {'stream_url': url, 'is_live': true},
      );
}

class SubtitleTrackOption {
  final String url;
  final String lang;
  const SubtitleTrackOption({required this.url, required this.lang});
}

class PlaybackCandidate {
  final String url;
  final String label;
  final String quality;
  final List<String> languages;
  final String? contentType;
  final Map<String, String> headers;
  final bool isHls;
  final int score;
  final List<SubtitleTrackOption> subtitles;

  const PlaybackCandidate({
    required this.url,
    required this.label,
    required this.quality,
    required this.languages,
    this.contentType,
    this.headers = const {},
    this.isHls = false,
    this.score = 0,
    this.subtitles = const [],
  });
}

class ContinueWatchingEntry {
  final String id;
  final String platformId;
  final int positionMs;
  final int durationMs;
  final int? season;
  final int? episode;
  final int updatedAt;
  final CatalogItem item;

  const ContinueWatchingEntry({
    required this.id,
    required this.platformId,
    required this.positionMs,
    required this.durationMs,
    this.season,
    this.episode,
    required this.updatedAt,
    required this.item,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'platformId': platformId,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'season': season,
        'episode': episode,
        'updatedAt': updatedAt,
        'item': item.raw.isNotEmpty ? item.raw : item.toRawMap(),
      };

  factory ContinueWatchingEntry.fromJson(Map<String, dynamic> j) {
    final rawItem = j['item'];
    final parsed = rawItem is Map<String, dynamic>
        ? CatalogItem.fromJson(rawItem)
        : rawItem is String
            ? CatalogItem.fromJsonString(rawItem)
            : CatalogItem.empty();
    return ContinueWatchingEntry(
      id: (j['id'] ?? '').toString(),
      platformId: (j['platformId'] ?? 'desiflix').toString(),
      positionMs: (j['positionMs'] as num?)?.toInt() ?? 0,
      durationMs: (j['durationMs'] as num?)?.toInt() ?? 0,
      season: (j['season'] as num?)?.toInt(),
      episode: (j['episode'] as num?)?.toInt(),
      updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
      item: parsed,
    );
  }
}

class CatalogItem {
  final String id;
  final String tmdbId;
  final String imdbId;
  final String type;
  final String title;
  final String overview;
  final String year;
  final double? voteAverage;
  final String posterPath;
  final String backdropPath;
  final List<String> genres;
  final List<String> platforms;
  final String originalLanguage;
  final int? runtimeMinutes;
  final Map<String, dynamic> raw;

  const CatalogItem({
    required this.id,
    required this.tmdbId,
    this.imdbId = '',
    required this.type,
    required this.title,
    required this.overview,
    required this.year,
    required this.voteAverage,
    required this.posterPath,
    required this.backdropPath,
    required this.genres,
    required this.platforms,
    required this.originalLanguage,
    this.runtimeMinutes,
    this.raw = const {},
  });

  factory CatalogItem.empty() => const CatalogItem(
        id: '',
        tmdbId: '',
        type: 'movie',
        title: 'Untitled',
        overview: '',
        year: '',
        voteAverage: null,
        posterPath: '',
        backdropPath: '',
        genres: [],
        platforms: [],
        originalLanguage: '',
      );

  factory CatalogItem.fromJsonString(String rawStr) {
    try {
      final decoded = jsonDecode(rawStr);
      if (decoded is Map<String, dynamic>) return CatalogItem.fromJson(decoded);
    } catch (_) {}
    return CatalogItem.empty();
  }

  factory CatalogItem.fromJson(Map<String, dynamic> j) {
    final id = (j['id'] ??
            j['imdb_id'] ??
            j['imdbId'] ??
            j['tmdb_id'] ??
            j['moviedb_id'] ??
            '')
        .toString();
    final tmdbId = (j['moviedb_id'] ?? j['tmdb_id'] ?? id).toString();
    final imdbId = (j['imdb_id'] ?? j['imdbId'] ?? '').toString();
    final title = (j['title'] ?? j['name'] ?? 'Untitled').toString();
    final overview = (j['overview'] ?? j['description'] ?? '').toString();
    final posterPath =
        (j['poster_path'] ?? j['poster'] ?? j['image'] ?? '').toString();
    final backdropPath = (j['backdrop_path'] ?? j['backdrop'] ?? '').toString();
    final rawType = (j['type'] ?? j['media_type'] ?? 'movie').toString().toLowerCase();
    final firstAir = (j['first_air_date'] ?? '').toString().trim();
    final type = (rawType == 'tv' || rawType == 'series' || firstAir.isNotEmpty)
        ? 'series'
        : 'movie';
    final yearRaw =
        (j['release_date'] ?? j['first_air_date'] ?? j['releaseInfo'] ?? j['year'] ?? '')
            .toString();
    final year = yearRaw.contains('-') ? yearRaw.split('-').first : yearRaw;
    final voteRaw = double.tryParse((j['vote_average'] ?? j['rating'] ?? '').toString());
    final voteAvg = (voteRaw != null && voteRaw > 0) ? voteRaw : null;
    final runtime = int.tryParse((j['runtime'] ?? '').toString());

    return CatalogItem(
      id: id,
      tmdbId: tmdbId,
      imdbId: imdbId,
      type: type,
      title: title,
      overview: overview,
      year: year,
      voteAverage: voteAvg,
      posterPath: posterPath,
      backdropPath: backdropPath,
      genres: CatalogHelpers.extractGenres(j),
      platforms: const [],
      originalLanguage: (j['original_language'] ?? j['originalLanguage'] ?? '').toString(),
      runtimeMinutes: runtime,
      raw: j,
    );
  }

  Map<String, dynamic> toRawMap() => {
        'id': id,
        'tmdb_id': tmdbId,
        'imdb_id': imdbId,
        'type': type,
        'title': title,
        'overview': overview,
        'year': year,
        'vote_average': voteAverage,
        'poster_path': posterPath,
        'backdrop_path': backdropPath,
        'genres': genres,
        'original_language': originalLanguage,
        'runtime': runtimeMinutes,
      };

  bool get isSeries {
    final t = type.toLowerCase();
    final ct = (raw['catalog_type'] ?? '').toString().toLowerCase();
    final air = (raw['first_air_date'] ?? '').toString().trim();
    return t == 'series' || t == 'tv' || ct == 'series' || air.isNotEmpty;
  }

  String get effectiveTmdbId =>
      (raw['moviedb_id'] ?? raw['tmdb_id'] ?? tmdbId).toString().isNotEmpty
          ? (raw['moviedb_id'] ?? raw['tmdb_id'] ?? tmdbId).toString()
          : id;

  String get effectiveImdbId {
    final cands = [
      imdbId,
      raw['imdb_id']?.toString(),
      raw['imdbId']?.toString(),
      id.startsWith('tt') ? id : null,
    ];
    for (final c in cands) {
      final v = (c ?? '').trim();
      if (RegExp(r'^tt\d{5,12}$').hasMatch(v)) return v;
    }
    return '';
  }

  int get releaseDateMs {
    final rawDate = (raw['release_date'] ??
            raw['first_air_date'] ??
            (year.isNotEmpty ? '$year-06-15' : ''))
        .toString();
    return DateTime.tryParse(rawDate)?.millisecondsSinceEpoch ?? 0;
  }

  bool get isIndianTitle {
    final lang = (raw['original_language'] ?? originalLanguage).toString().toLowerCase();
    final countries =
        '${raw['original_country'] ?? ''}${raw['origin_country'] ?? ''}'.toUpperCase();
    return const {'hi', 'te', 'ta', 'ml', 'kn', 'mr', 'bn', 'pa'}.contains(lang) ||
        countries.contains('IN');
  }

  List<CastMember> get cast {
    final direct = raw['cast'];
    if (direct is List) {
      return direct
          .whereType<Map<String, dynamic>>()
          .map(CastMember.fromMap)
          .toList();
    }
    final credits = raw['credits'];
    if (credits is Map<String, dynamic> && credits['cast'] is List) {
      return (credits['cast'] as List)
          .whereType<Map<String, dynamic>>()
          .map(CastMember.fromMap)
          .toList();
    }
    return const [];
  }

  List<String> get directors {
    final direct = raw['directors'];
    if (direct is List) {
      return direct
          .map((d) => d is Map ? (d['name'] ?? '').toString() : d.toString())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    final credits = raw['credits'];
    if (credits is Map<String, dynamic> && credits['crew'] is List) {
      return (credits['crew'] as List)
          .whereType<Map<String, dynamic>>()
          .where((c) => (c['job'] ?? '').toString().toLowerCase() == 'director')
          .map((c) => (c['name'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return const [];
  }
}

class CatalogHelpers {
  CatalogHelpers._();

  static const Map<int, String> tmdbGenreMap = {
    28: 'Action',
    12: 'Adventure',
    16: 'Animation',
    35: 'Comedy',
    80: 'Crime',
    99: 'Documentary',
    18: 'Drama',
    10751: 'Family',
    14: 'Fantasy',
    36: 'History',
    27: 'Horror',
    10402: 'Music',
    9648: 'Mystery',
    10749: 'Romance',
    878: 'Sci-Fi',
    10770: 'TV Movie',
    53: 'Thriller',
    10752: 'War',
    37: 'Western',
    10759: 'Action & Adventure',
    10762: 'Kids',
    10763: 'News',
    10764: 'Reality',
    10765: 'Sci-Fi & Fantasy',
    10766: 'Soap',
    10767: 'Talk',
    10768: 'War & Politics',
  };

  static String imageUrl(String? path, {int width = 500}) {
    final clean = (path ?? '').trim();
    if (clean.isEmpty) return '';
    if (clean.startsWith('http://') || clean.startsWith('https://')) return clean;
    if (clean.startsWith('/')) return '${ApiConfig.tmdbImageBase}/w$width$clean';
    return '${ApiConfig.tmdbImageBase}/w$width/$clean';
  }

  static List<String> extractGenres(Map<String, dynamic> raw) {
    final out = <String>{};
    final rawGenres = raw['genres'];
    if (rawGenres is List) {
      for (final entry in rawGenres) {
        if (entry is String && entry.trim().isNotEmpty) {
          final numId = int.tryParse(entry.trim());
          out.add(numId != null && tmdbGenreMap.containsKey(numId)
              ? tmdbGenreMap[numId]!
              : entry.trim());
        } else if (entry is Map) {
          final idNum = int.tryParse((entry['id'] ?? entry['name'] ?? '').toString());
          final label = (entry['name'] ?? entry['label'] ?? '').toString().trim();
          if (idNum != null && tmdbGenreMap.containsKey(idNum)) {
            out.add(tmdbGenreMap[idNum]!);
          } else if (label.isNotEmpty && !RegExp(r'^\d+$').hasMatch(label)) {
            out.add(label);
          }
        }
      }
    }
    final rawIds = raw['genre_ids'];
    if (rawIds is List) {
      for (final id in rawIds) {
        final mapped = tmdbGenreMap[int.tryParse(id.toString())];
        if (mapped != null) out.add(mapped);
      }
    }
    return out.toList();
  }

  static List<String> canonicalKeys(CatalogItem item) {
    final kind = item.isSeries ? 'series' : 'movie';
    final keys = <String>[];
    final tmdb = item.effectiveTmdbId.trim();
    final imdb = item.effectiveImdbId.trim().toLowerCase();
    final rawId = item.id.trim();
    final normTitle = item.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u0900-\u097f]+'), ' ')
        .trim();

    if (tmdb.isNotEmpty) keys.add('$kind:tmdb:$tmdb');
    if (imdb.isNotEmpty) keys.add('$kind:imdb:$imdb');
    if (rawId.isNotEmpty) keys.add('$kind:id:$rawId');
    if (normTitle.isNotEmpty && normTitle != 'untitled') {
      keys.add('$kind:title:$normTitle:${item.year}');
    }
    return keys;
  }

  static List<CatalogItem> takeUnique(
    List<CatalogItem> source,
    Set<String> usedKeys, {
    int? limit,
  }) {
    final result = <CatalogItem>[];
    for (final item in source) {
      final keys = canonicalKeys(item);
      if (keys.isNotEmpty && keys.any(usedKeys.contains)) continue;
      usedKeys.addAll(keys);
      result.add(item);
      if (limit != null && result.length >= limit) break;
    }
    return result;
  }

  static bool matchesZee5Universe(CatalogItem item, String universe) {
    if (universe == 'Premium') return true;
    if (universe == 'Free 5') {
      final pop = double.tryParse((item.raw['popularity'] ?? 0).toString()) ?? 0;
      return item.isIndianTitle || pop < 200;
    }
    if (universe == 'KidZ') {
      final gs = item.genres.map((g) => g.toLowerCase()).toList();
      return gs.contains('animation') || gs.contains('family') || gs.contains('kids');
    }
    if (universe == 'TV') return item.isSeries;
    if (universe == 'Sports') {
      final gs = item.genres.map((g) => g.toLowerCase()).toList();
      return gs.contains('sports') || gs.contains('action');
    }
    return true;
  }

  static bool matchesProviderCategory(
    CatalogItem item,
    String category,
    String platformId,
    Set<String> savedIds,
  ) {
    final cat = category.toLowerCase();
    if (cat == 'all' || cat == 'home' || cat == 'for you') return true;
    if (cat == 'my list') {
      return savedIds.contains(item.effectiveTmdbId) || savedIds.contains(item.id);
    }
    if (cat == 'movies') return !item.isSeries;
    if (cat == 'tv series' || cat == 'tv shows' || cat == 'series') return item.isSeries;
    if (cat == 'new & popular') {
      final cutoff = DateTime.now()
          .subtract(const Duration(days: 540))
          .millisecondsSinceEpoch;
      return item.releaseDateMs >= cutoff || (item.voteAverage ?? 0) >= 7.5;
    }
    final gs = item.genres.map((g) => g.toLowerCase()).toList();
    if (cat == 'kids') {
      return gs.any((g) => g == 'animation' || g == 'family' || g == 'kids');
    }
    if (cat == 'disney') {
      return gs.any((g) =>
          g == 'animation' || g == 'family' || g == 'adventure' || g == 'fantasy');
    }
    if (cat == 'sports') {
      return gs.any((g) => g.contains('sport') || g.contains('documentary'));
    }
    if (cat == 'sparks') {
      return gs.any((g) => g == 'comedy' || g == 'romance' || g == 'drama');
    }
    if (cat == 'originals' || cat == 'telugu originals') return true;
    if (cat == 'tamil') {
      return (item.raw['original_language'] ?? item.originalLanguage)
              .toString()
              .toLowerCase() ==
          'ta';
    }
    return gs.any((g) => g.contains(cat));
  }
}
