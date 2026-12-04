import 'dart:async';
import '../../core/constants/api_config.dart';
import '../../core/utils/mismatch_filter.dart';
import '../datasources/flixbox_http_client.dart';
import '../models/catalog_item.dart';

class _CachedPlayback {
  final DateTime ts;
  final List<PlaybackCandidate> candidates;
  final bool fullResolved;
  const _CachedPlayback(this.ts, this.candidates, {this.fullResolved = false});
}

abstract interface class IPlaybackRepository {
  List<PlaybackCandidate>? peekCached(CatalogItem item, {int? season, int? episode});
  void prefetch(CatalogItem item, {int? season, int? episode});
  bool isFullyResolved(CatalogItem item, {int? season, int? episode});
  Future<List<PlaybackCandidate>> resolveFastFirst(
    CatalogItem item, {
    int? season,
    int? episode,
  });
  Future<List<PlaybackCandidate>> loadBackgroundSources(
    CatalogItem item, {
    int? season,
    int? episode,
  });
}

class PlaybackRepositoryImpl implements IPlaybackRepository {
  final FlixBoxHttpClient _http;
  final Map<String, _CachedPlayback> _cache = {};
  final Map<String, Future<List<PlaybackCandidate>>> _inflight = {};
  final Map<String, Future<List<PlaybackCandidate>>> _bgInflight = {};

  PlaybackRepositoryImpl(this._http);

  static final List<(String, RegExp)> _langPatterns = [
    ('Hindi', RegExp(r'\b(hindi|hin)\b', caseSensitive: false)),
    ('English', RegExp(r'\b(english|eng)\b', caseSensitive: false)),
    ('Tamil', RegExp(r'\b(tamil|tam)\b', caseSensitive: false)),
    ('Telugu', RegExp(r'\b(telugu|tel)\b', caseSensitive: false)),
    ('Malayalam', RegExp(r'\b(malayalam|mal)\b', caseSensitive: false)),
    ('Kannada', RegExp(r'\b(kannada|kan)\b', caseSensitive: false)),
    ('Bengali', RegExp(r'\b(bengali|bangla|ben)\b', caseSensitive: false)),
    ('Marathi', RegExp(r'\b(marathi|mar)\b', caseSensitive: false)),
    ('Punjabi', RegExp(r'\b(punjabi|pan)\b', caseSensitive: false)),
    ('Urdu', RegExp(r'\b(urdu|urd)\b', caseSensitive: false)),
    ('Spanish', RegExp(r'\b(spanish|espanol|spa)\b', caseSensitive: false)),
    ('French', RegExp(r'\b(french|francais|fre|fra)\b', caseSensitive: false)),
    ('Japanese', RegExp(r'\b(japanese|jpn)\b', caseSensitive: false)),
    ('Korean', RegExp(r'\b(korean|kor)\b', caseSensitive: false)),
  ];

  static String? normalizeLanguage(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'\.(srt|vtt|ass|ssa)$', caseSensitive: false), '')
        .trim();
    if (cleaned.isEmpty) return null;
    final code = cleaned.toLowerCase().split(RegExp(r'[-_\s]')).first;
    const iso = {
      'hi': 'Hindi', 'hin': 'Hindi',
      'en': 'English', 'eng': 'English',
      'ta': 'Tamil', 'tam': 'Tamil',
      'te': 'Telugu', 'tel': 'Telugu',
      'ml': 'Malayalam', 'mal': 'Malayalam',
      'kn': 'Kannada', 'kan': 'Kannada',
      'bn': 'Bengali', 'ben': 'Bengali',
      'mr': 'Marathi', 'mar': 'Marathi',
      'pa': 'Punjabi', 'pan': 'Punjabi',
      'ur': 'Urdu', 'urd': 'Urdu',
      'es': 'Spanish', 'spa': 'Spanish',
      'fr': 'French', 'fre': 'French', 'fra': 'French',
      'ja': 'Japanese', 'jpn': 'Japanese',
      'ko': 'Korean', 'kor': 'Korean',
    };
    if (iso.containsKey(code)) return iso[code];
    for (final (name, regex) in _langPatterns) {
      if (regex.hasMatch(cleaned)) return name;
    }
    return null;
  }

  String _cacheKey(CatalogItem item, bool isSeries, int? season, int? episode) {
    final id = item.effectiveImdbId.isNotEmpty
        ? item.effectiveImdbId
        : (item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.id);
    final slug = item.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return 'v2:$id:${isSeries ? 'tv' : 'movie'}:${season ?? ''}:${episode ?? ''}:$slug';
  }

  @override
  List<PlaybackCandidate>? peekCached(CatalogItem item, {int? season, int? episode}) {
    final isSeries = (season != null && episode != null) || item.isSeries;
    final key = _cacheKey(
      item,
      isSeries,
      isSeries ? (season ?? 1) : null,
      isSeries ? (episode ?? 1) : null,
    );
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.ts) <= ApiConfig.playbackCacheTtl) {
      return hit.candidates;
    }
    return null;
  }

  @override
  bool isFullyResolved(CatalogItem item, {int? season, int? episode}) {
    final isSeries = (season != null && episode != null) || item.isSeries;
    final key = _cacheKey(
      item,
      isSeries,
      isSeries ? (season ?? 1) : null,
      isSeries ? (episode ?? 1) : null,
    );
    final hit = _cache[key];
    return hit != null && hit.fullResolved && !_bgInflight.containsKey(key);
  }

  @override
  void prefetch(CatalogItem item, {int? season, int? episode}) {
    if (peekCached(item, season: season, episode: episode) != null) return;
    unawaited(resolveFastFirst(item, season: season, episode: episode).catchError((_) => <PlaybackCandidate>[]));
  }

  List<String> _extractLanguages(Map<String, dynamic> src) {
    final langs = <String>[];
    void add(String? l) {
      if (l != null && l.isNotEmpty && !langs.contains(l)) langs.add(l);
    }

    if (src['languages'] is List) {
      for (final e in src['languages'] as List) {
        add(normalizeLanguage(e.toString()) ?? e.toString().trim());
      }
    }
    if (src['language'] is String) add(normalizeLanguage(src['language'].toString()));
    if (src['audio'] is List) {
      for (final e in src['audio'] as List) {
        add(normalizeLanguage(e.toString()));
      }
    }

    final meta = '${src['description'] ?? ''} ${src['title'] ?? ''} ${src['url'] ?? ''}';
    for (final (name, rx) in _langPatterns) {
      if (rx.hasMatch(meta)) add(name);
    }
    if (RegExp(r'\bdual[\s._-]*audio\b', caseSensitive: false).hasMatch(meta)) {
      add('Hindi');
      add('English');
    }

    int rank(String l) {
      switch (l.toLowerCase()) {
        case 'hindi':
          return 0;
        case 'english':
          return 1;
        case 'tamil':
          return 2;
        case 'telugu':
          return 3;
        default:
          return 10;
      }
    }

    langs.sort((a, b) => rank(a).compareTo(rank(b)));
    return langs;
  }

  String _extractQuality(Map<String, dynamic> src) {
    final text = '${src['quality'] ?? ''} ${src['description'] ?? ''} ${src['title'] ?? ''} ${src['url'] ?? ''}';
    if (RegExp(r'\b(2160p?|4k|uhd)\b', caseSensitive: false).hasMatch(text)) return '2160p (4K)';
    if (RegExp(r'\b1440p?\b', caseSensitive: false).hasMatch(text)) return '1440p';
    if (RegExp(r'\b1080p?\b', caseSensitive: false).hasMatch(text)) return '1080p';
    if (RegExp(r'\b720p?\b', caseSensitive: false).hasMatch(text)) return '720p';
    if (RegExp(r'\b480p?\b', caseSensitive: false).hasMatch(text)) return '480p';
    if (RegExp(r'\b360p?\b', caseSensitive: false).hasMatch(text)) return '360p';
    return 'Auto HD';
  }

  int _scoreSource(Map<String, dynamic> src, List<String> langs, String quality) {
    final url = (src['url'] ?? '').toString().toLowerCase();
    final ct = (src['contentType'] ?? '').toString().toLowerCase();
    final meta = '${src['description'] ?? ''} ${src['title'] ?? ''} $url'.toLowerCase();

    var score = 0;
    final isHls = ct.contains('mpegurl') || ct.contains('m3u8') || url.contains('.m3u8');
    final isMp4 = ct.contains('video/mp4') || url.contains('.mp4');
    if (isHls) {
      score += 4000;
    } else if (isMp4) {
      score += 3500;
    } else {
      score += 3000; // media_kit/mpv decodes MKV + EAC3 + HEVC natively with hardware accel!
    }

    final lowerLangs = langs.map((l) => l.toLowerCase()).toList();
    if (lowerLangs.contains('hindi') && lowerLangs.contains('english')) {
      score += 3000;
    } else if (lowerLangs.contains('hindi')) {
      score += 2000;
    } else if (lowerLangs.contains('english')) {
      score += 1000;
    }

    if (quality.contains('1080')) score += 450;
    if (quality.contains('720')) score += 400;
    if (quality.contains('2160') || quality.contains('4K')) score += 300;

    // Prefer fast streams over massive 20GB+ remux files
    final sizeMatch = RegExp(r'(\d+(?:\.\d+)?)\s*(gb|mb)\b', caseSensitive: false).firstMatch(meta);
    if (sizeMatch != null) {
      final val = double.tryParse(sizeMatch.group(1) ?? '') ?? 0;
      final gb = sizeMatch.group(2)!.toLowerCase() == 'gb' ? val : val / 1024;
      if (gb > 12) score -= 1800;
      if (gb <= 3.0) score += 500;
    }

    return score;
  }

  List<PlaybackCandidate> _buildCandidates(
    List<Map<String, dynamic>> rawSources, {
    required CatalogItem item,
    required bool isSeries,
    int? season,
    int? episode,
    dynamic topLevelSubs,
  }) {
    final valid = rawSources.where((s) {
      final url = (s['url'] ?? '').toString().trim();
      if (!url.startsWith('http://') && !url.startsWith('https://')) return false;
      if (s['_alive'] == false || s['_mismatch'] == true) return false;
      if (MismatchFilter.isPlaceholderError(s)) return false;
      final titleStr = (s['title'] ?? '').toString();
      final descStr = (s['description'] ?? '').toString();
      if (MismatchFilter.isClearTextMismatch(
            candidateText: titleStr,
            requestedTitle: item.title,
            requestedYear: item.year,
            isSeries: isSeries,
            season: season,
            episode: episode,
          ) ||
          MismatchFilter.isClearTextMismatch(
            candidateText: descStr,
            requestedTitle: item.title,
            requestedYear: item.year,
            isSeries: isSeries,
            season: season,
            episode: episode,
          )) {
        return false;
      }
      return true;
    }).toList();

    final out = <PlaybackCandidate>[];
    final seenUrls = <String>{};

    for (final s in valid) {
      final url = s['url'].toString().trim();
      if (!seenUrls.add(url)) continue;
      final langs = _extractLanguages(s);
      final quality = _extractQuality(s);
      final label = langs.isNotEmpty ? '$quality (${langs.join(', ')})' : quality;
      final ct = (s['contentType'] ?? '').toString();
      final isHls = ct.toLowerCase().contains('mpegurl') ||
          ct.toLowerCase().contains('m3u8') ||
          url.toLowerCase().contains('.m3u8');

      final headers = <String, String>{};
      if (s['headers'] is Map) {
        (s['headers'] as Map).forEach((k, v) {
          final val = v?.toString().trim() ?? '';
          if (val.isNotEmpty) headers[k.toString()] = val;
        });
      }

      final subs = <SubtitleTrackOption>[];
      final rawSubs = s['subtitles'] ?? topLevelSubs;
      if (rawSubs is List) {
        for (final sub in rawSubs) {
          if (sub is Map) {
            final sUrl = (sub['url'] ?? sub['src'] ?? sub['file'] ?? '').toString().trim();
            if (sUrl.startsWith('http')) {
              final lang = normalizeLanguage((sub['lang'] ?? sub['language'] ?? sub['label'] ?? '').toString()) ?? 'Subtitles';
              subs.add(SubtitleTrackOption(url: sUrl, lang: lang));
            }
          }
        }
      }

      out.add(PlaybackCandidate(
        url: url,
        label: label,
        quality: quality,
        languages: langs,
        contentType: ct.isNotEmpty ? ct : null,
        headers: headers,
        isHls: isHls,
        score: _scoreSource(s, langs, quality),
        subtitles: subs,
      ));
    }

    out.sort((a, b) => b.score.compareTo(a.score));
    return out.take(10).toList();
  }

  @override
  Future<List<PlaybackCandidate>> resolveFastFirst(
    CatalogItem item, {
    int? season,
    int? episode,
  }) async {
    final isSeries = (season != null && episode != null) || item.isSeries;
    final resSeason = isSeries ? (season ?? 1) : null;
    final resEpisode = isSeries ? (episode ?? 1) : null;
    final key = _cacheKey(item, isSeries, resSeason, resEpisode);

    final cached = _cache[key];
    if (cached != null && DateTime.now().difference(cached.ts) <= ApiConfig.playbackCacheTtl) {
      return cached.candidates;
    }

    final existing = _inflight[key];
    if (existing != null) return existing;

    final future = () async {
      final imdbId = item.effectiveImdbId;
      final yearNum = int.tryParse(item.year);
      final body = <String, dynamic>{
        'type': isSeries ? 'tv' : 'movie',
        'title': item.title,
        if (yearNum != null && yearNum > 0) 'year': yearNum else if (item.year.isNotEmpty) 'year': item.year,
        if (isSeries) 'season': resSeason,
        if (isSeries) 'episode': resEpisode,
        if (imdbId.isNotEmpty) 'imdbId': imdbId,
      };

      bool matchesImdb(Map<String, dynamic> res) {
        if (res['_alive'] == false || res['_mismatch'] == true) return false;
        final retImdb = (res['imdbId'] ?? '').toString().trim();
        if (imdbId.isNotEmpty && retImdb.isNotEmpty && retImdb.toLowerCase() != imdbId.toLowerCase()) {
          return false;
        }
        return true;
      }

      Future<List<PlaybackCandidate>> trySingle() async {
        for (var attempt = 0; attempt < 4; attempt++) {
          final res = await _http.postJson('/playback/imdb', body);
          if (res['status'] == 'processing' && attempt < 3) {
            await Future<void>.delayed(const Duration(milliseconds: 650));
            continue;
          }
          if (!matchesImdb(res)) break;
          if (res['ok'] == true && res['url'] is String && (res['url'] as String).isNotEmpty) {
            final cands = _buildCandidates([res], item: item, isSeries: isSeries, season: resSeason, episode: resEpisode, topLevelSubs: res['subtitles']);
            if (cands.isNotEmpty) return cands;
          }
          break;
        }
        throw Exception('No direct stream');
      }

      Future<List<PlaybackCandidate>> trySources() async {
        for (var attempt = 0; attempt < 3; attempt++) {
          final res = await _http.postJson('/playback/imdb/sources', body);
          if (res['status'] == 'processing' && attempt < 2) {
            await Future<void>.delayed(const Duration(milliseconds: 650));
            continue;
          }
          if (!matchesImdb(res)) break;
          if (res['sources'] is List) {
            final list = (res['sources'] as List).whereType<Map<String, dynamic>>().toList();
            final cands = _buildCandidates(list, item: item, isSeries: isSeries, season: resSeason, episode: resEpisode, topLevelSubs: res['subtitles']);
            if (cands.isNotEmpty) return cands;
          }
          if (res['url'] is String && (res['url'] as String).isNotEmpty) {
            final cands = _buildCandidates([res], item: item, isSeries: isSeries, season: resSeason, episode: resEpisode, topLevelSubs: res['subtitles']);
            if (cands.isNotEmpty) return cands;
          }
          break;
        }
        throw Exception('No multi-quality streams');
      }

      Future<List<PlaybackCandidate>> tryAddon() async {
        final addonBody = {
          ...body,
          'itemId': item.id,
          'catalogId': (item.raw['catalog_id'] ?? item.raw['catalogId'] ?? '').toString(),
          'catalogType': (item.raw['catalog_type'] ?? (isSeries ? 'series' : 'movie')).toString(),
        };
        for (var attempt = 0; attempt < 3; attempt++) {
          final res = await _http.postJson('/playback/addon', addonBody);
          if (res['status'] == 'processing' && attempt < 2) {
            await Future<void>.delayed(const Duration(milliseconds: 650));
            continue;
          }
          if (!matchesImdb(res)) break;
          if (res['sources'] is List) {
            final list = (res['sources'] as List).whereType<Map<String, dynamic>>().toList();
            final cands = _buildCandidates(list, item: item, isSeries: isSeries, season: resSeason, episode: resEpisode, topLevelSubs: res['subtitles']);
            if (cands.isNotEmpty) return cands;
          }
          if (res['ok'] == true && res['url'] is String && (res['url'] as String).isNotEmpty) {
            final cands = _buildCandidates([res], item: item, isSeries: isSeries, season: resSeason, episode: resEpisode, topLevelSubs: res['subtitles']);
            if (cands.isNotEmpty) return cands;
          }
          break;
        }
        throw Exception('No catalog stream');
      }

      Future<List<PlaybackCandidate>> tryGateway() async {
        final movieId = item.effectiveTmdbId;
        if (movieId.isEmpty) throw Exception('No gateway ID');
        final gwBody = <String, dynamic>{
          'movieId': movieId,
          'title': item.title,
          'type': isSeries ? 'series' : 'movie',
          if (isSeries) 'season': resSeason,
          if (isSeries) 'episode': resEpisode,
        };
        final gwRes = await _http.postJson('/gateway/resolve', gwBody);
        List<PlaybackCandidate> extract(Map<String, dynamic> p) {
          if (p['source'] is Map<String, dynamic>) {
            return _buildCandidates([p['source'] as Map<String, dynamic>], item: item, isSeries: isSeries, season: resSeason, episode: resEpisode);
          }
          return const [];
        }

        if (gwRes['ok'] == true) {
          final imm = extract(gwRes);
          if (imm.isNotEmpty) return imm;
          if (gwRes['status'] == 'processing') {
            for (var i = 0; i < 15; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 1400));
              final st = await _http.getJson('/gateway/resolve/status', params: {
                'movieId': movieId,
                if (isSeries) 'type': 'series',
                if (isSeries) 'season': resSeason,
                if (isSeries) 'episode': resEpisode,
              }, forceRefresh: true);
              if (st is Map<String, dynamic> && st['ok'] == true && st['status'] == 'ready') {
                final ready = extract(st);
                if (ready.isNotEmpty) return ready;
              }
              if (st is Map && (st['status'] == 'error' || st['ok'] == false)) break;
            }
          }
        }
        throw Exception('Playback stream unavailable for this title.');
      }

      List<PlaybackCandidate> result = const [];
      var resolvedViaSingle = false;

      if (imdbId.isNotEmpty) {
        try {
          result = await trySingle();
          resolvedViaSingle = true;
        } catch (_) {
          try {
            result = await trySources();
          } catch (_) {
            try {
              result = await tryAddon();
            } catch (_) {
              result = await tryGateway();
            }
          }
        }
      } else {
        try {
          result = await tryAddon();
        } catch (_) {
          result = await tryGateway();
        }
      }

      if (result.isEmpty) {
        throw Exception('Playback stream unavailable for this title.');
      }
      _cache[key] = _CachedPlayback(
        DateTime.now(),
        result,
        fullResolved: !resolvedViaSingle,
      );
      return result;
    }()
        .whenComplete(() => _inflight.remove(key));

    _inflight[key] = future;
    return future;
  }

  @override
  Future<List<PlaybackCandidate>> loadBackgroundSources(
    CatalogItem item, {
    int? season,
    int? episode,
  }) async {
    final isSeries = (season != null && episode != null) || item.isSeries;
    final resSeason = isSeries ? (season ?? 1) : null;
    final resEpisode = isSeries ? (episode ?? 1) : null;
    final key = _cacheKey(item, isSeries, resSeason, resEpisode);

    final cached = _cache[key];
    if (cached != null && cached.fullResolved) return cached.candidates;

    final existing = _bgInflight[key];
    if (existing != null) return existing;

    final imdbId = item.effectiveImdbId;
    if (imdbId.isEmpty) return cached?.candidates ?? const [];

    final future = () async {
      final base = cached?.candidates ?? const <PlaybackCandidate>[];
      try {
        final yearNum = int.tryParse(item.year);
        final res = await _http.postJson('/playback/imdb/sources', {
          'type': isSeries ? 'tv' : 'movie',
          'title': item.title,
          'imdbId': imdbId,
          if (yearNum != null && yearNum > 0) 'year': yearNum,
          if (isSeries) 'season': resSeason,
          if (isSeries) 'episode': resEpisode,
        });
        var extra = <PlaybackCandidate>[];
        if (res['sources'] is List) {
          extra = _buildCandidates(
            (res['sources'] as List).whereType<Map<String, dynamic>>().toList(),
            item: item,
            isSeries: isSeries,
            season: resSeason,
            episode: resEpisode,
            topLevelSubs: res['subtitles'],
          );
        }
        final seen = <String>{};
        final merged = <PlaybackCandidate>[];
        for (final c in [...base, ...extra]) {
          if (seen.add(c.url)) merged.add(c);
        }
        merged.sort((a, b) => b.score.compareTo(a.score));
        _cache[key] = _CachedPlayback(DateTime.now(), merged, fullResolved: true);
        return merged;
      } catch (_) {
        _cache[key] = _CachedPlayback(DateTime.now(), base, fullResolved: true);
        return base;
      }
    }()
        .whenComplete(() => _bgInflight.remove(key));

    _bgInflight[key] = future;
    return future;
  }
}
