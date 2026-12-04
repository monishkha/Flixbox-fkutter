class MismatchFilter {
  MismatchFilter._();

  static const Set<String> _stopWords = {
    'the', 'a', 'an', 'of', 'in', 'on', 'at', 'to', 'for', 'and', 'or',
    'is', 'it', 'by', 'with', 'from', 'part', 'vol', 'volume',
  };

  static const Set<String> _sequelMarkers = {
    '2', '3', '4', '5', '6', 'ii', 'iii', 'iv', 'v',
    'revenge', 'returns', 'resurrection', 'movers', 'tales', 'spinoff',
  };

  static const Set<String> _genericLabelWords = {
    'hindi', 'english', 'tamil', 'telugu', 'malayalam', 'kannada', 'bengali',
    'marathi', 'punjabi', 'urdu', 'spanish', 'french', 'korean', 'japanese',
    'dual', 'multi', 'audio', 'dubbed', 'dub', 'sub', 'esub', 'esubs', 'msubs',
    'original', 'server', 'stream', 'source', 'mirror', 'fast', 'vip', 'hd',
    'fhd', 'uhd', 'sd', '4k', 'auto', 'play', 'link', 'direct', 'cdn',
  };

  static String _stripReleaseSiteTags(String raw) {
    return raw
        .replaceAll(
          RegExp(
            r'[\(\[][^\)\]]*\.(?:com|foo|tv|ag|nl|org|net|in|site|cc|ws|to|mx|io|pro|lol|xyz|me|info|club|vip|fun|hub|hd)[^\)\]]*[\)\]]',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\b(?:www\.)?[a-z0-9-]+\.(?:com|foo|tv|ag|nl|org|net|in|site|cc|ws|to|mx|io|pro|lol|xyz|me|info|club|vip|fun)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'@[a-z0-9_]+', caseSensitive: false), ' ')
        .replaceAll(
          RegExp(
            r'\b(?:movies4u|hdhub4u|vegamovies|vegamoviez|4khdhub|tamilmv|tamilblasters|filmyzilla|movierulz|bollyflix|katmoviehd|mkvcinemas|skymovieshd|desiremovies|downloadhub|framestor|cinephiles|torrentio|comet|mediafusion|aiostreams|flixbox)\b',
            caseSensitive: false,
          ),
          ' ',
        );
  }

  static List<String> _tokenize(String raw) {
    return _stripReleaseSiteTags(raw)
        .replaceAll(RegExp(r"['’`]"), '')
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
  }

  static bool isClearTextMismatch({
    required String candidateText,
    required String requestedTitle,
    String? requestedYear,
    bool isSeries = false,
    int? season,
    int? episode,
  }) {
    final trimmed = candidateText.trim();
    if (trimmed.isEmpty || requestedTitle.trim().isEmpty) return false;

    if (isSeries && season != null && episode != null) {
      final seMatches = RegExp(
        r'\bS(\d{1,2})[\s._-]*E(\d{1,3})\b',
        caseSensitive: false,
      ).allMatches(trimmed).toList();
      if (seMatches.isNotEmpty) {
        final matched = seMatches.any((m) =>
            int.tryParse(m.group(1) ?? '') == season &&
            int.tryParse(m.group(2) ?? '') == episode);
        if (!matched) return true;
      }
    }

    final folderIdx = trimmed.lastIndexOf('📁');
    var slug = (folderIdx >= 0 ? trimmed.substring(folderIdx + 2) : trimmed)
        .split(RegExp(r'[\r\n]'))
        .first
        .replaceAll(RegExp(r'\.(mkv|mp4|avi|mov|webm|m3u8|ts)$', caseSensitive: false), '')
        .trim();

    if (slug.isEmpty ||
        RegExp(
          r'^(?:\[hls stream\]|auto hd|\d{3,4}p\b|hd\b|uhd\b|sd\b|unknown\b|[0-9a-f]{16,}$)',
          caseSensitive: false,
        ).hasMatch(slug) ||
        RegExp(
          r'^(?:video|index(?:_\d+)?|playlist|master|stream|signin)$',
          caseSensitive: false,
        ).hasMatch(slug)) {
      return false;
    }

    final reqTokens = _tokenize(requestedTitle);
    if (reqTokens.isEmpty) return false;
    final reqSet = reqTokens.toSet();

    // Check clear year conflict (> 2 years off for movies)
    final reqYearNum = int.tryParse((requestedYear ?? '').length >= 4
        ? requestedYear!.substring(0, 4)
        : (requestedYear ?? ''));
    final hasReqYear =
        reqYearNum != null && reqYearNum >= 1920 && reqYearNum <= 2035;
    final yrRegex = RegExp(r'(?:^|[\s.(\[_-])(19\d{2}|20[0-3]\d)(?=$|[\s.)\]_-])');
    final candYears = <int>[];
    for (final m in yrRegex.allMatches(slug)) {
      final yStr = m.group(1) ?? '';
      if (!reqSet.contains(yStr)) {
        final y = int.tryParse(yStr);
        if (y != null) candYears.add(y);
      }
    }
    if (!isSeries && hasReqYear && candYears.isNotEmpty) {
      if (!candYears.any((y) => (y - reqYearNum).abs() <= 2)) {
        return true;
      }
    }

    for (final pat in [
      RegExp(r'\bS\d{1,2}(?:[\s._-]*E\d{1,3})?\b', caseSensitive: false),
      RegExp(r'\bSeason[\s._-]*\d+\b', caseSensitive: false),
      RegExp(
        r'\b(2160p|1440p|1080p|720p|480p|360p|pre[\s._-]*hd|web[\s._-]*dl|webrip|bluray|blu[\s._-]*ray|hdrip|hdtc|hdcam|camrip|remux|imax|hevc|x264|x265|h[\s._-]*264|h[\s._-]*265|avc|10bit|ddp\d|dd\+|eac3|ac3|aac|dts|truehd|atmos)\b',
        caseSensitive: false,
      ),
    ]) {
      final m = pat.firstMatch(slug);
      if (m != null && m.start >= 0) {
        slug = slug.substring(0, m.start);
      }
    }
    for (final m in yrRegex.allMatches(slug)) {
      final yStr = m.group(1) ?? '';
      if (!reqSet.contains(yStr) && m.start >= 0) {
        slug = slug.substring(0, m.start);
        break;
      }
    }

    final candTokens = _tokenize(slug)
        .where((t) => !_genericLabelWords.contains(t))
        .toList();
    if (candTokens.isEmpty) return false;
    final candSet = candTokens.toSet();

    final coreReq = reqTokens
        .where((t) =>
            !_stopWords.contains(t) &&
            (t.length >= 2 || RegExp(r'^\d+$').hasMatch(t)))
        .toList();
    final checkReq = coreReq.isNotEmpty ? coreReq : reqTokens;
    final matchedCount = checkReq.where(candSet.contains).length;

    if (matchedCount / checkReq.length < 0.55) {
      return true;
    }
    for (final t in reqTokens) {
      if (RegExp(r'^\d+$').hasMatch(t) && !candSet.contains(t)) return true;
    }
    for (final t in candTokens) {
      if (_sequelMarkers.contains(t) && !reqSet.contains(t)) return true;
    }
    return false;
  }

  static bool isPlaceholderError(Map<String, dynamic> src) {
    final url = (src['url'] ?? '').toString().toLowerCase();
    final meta = '${src['description'] ?? ''} ${src['title'] ?? ''}'.toLowerCase();
    return url.contains('pengu.uk/signin') ||
        meta.contains('authentication is missing') ||
        meta.contains('invalid, or revoked') ||
        meta.contains('select this stream to');
  }
}
