import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/constants/api_config.dart';

class _CacheEntry {
  final DateTime ts;
  final dynamic data;
  const _CacheEntry(this.ts, this.data);
}

class FlixBoxHttpClient {
  final http.Client _client;
  final Map<String, _CacheEntry> _cache = {};
  final Map<String, Future<dynamic>> _inflight = {};
  bool worldRegionMode = false;

  FlixBoxHttpClient({http.Client? client}) : _client = client ?? http.Client();

  Uri buildUri(
    String path, {
    Map<String, dynamic>? params,
    bool? worldRegionOverride,
  }) {
    final clean = <String, String>{};
    if (params != null) {
      params.forEach((k, v) {
        if (v != null && v.toString().isNotEmpty) {
          clean[k] = v.toString();
        }
      });
    }

    if (path.startsWith('/catalog/')) {
      final useWorld = worldRegionOverride ?? worldRegionMode;
      final brand = (clean['brand'] ?? '').toLowerCase();
      final isGlobal = ApiConfig.globalBrands.contains(brand);

      if (useWorld) clean.remove('language');
      if (isGlobal) {
        clean.remove('region');
        clean.remove('language');
      } else if (useWorld) {
        clean.remove('region');
      } else {
        clean['region'] = 'IN';
      }
    }

    final base = Uri.parse('${ApiConfig.baseUrl}$path');
    return base.replace(queryParameters: clean.isEmpty ? null : clean);
  }

  dynamic peekCache(Uri uri) {
    final hit = _cache[uri.toString()];
    if (hit == null) return null;
    if (DateTime.now().difference(hit.ts) > ApiConfig.staleCacheTtl) {
      _cache.remove(uri.toString());
      return null;
    }
    return hit.data;
  }

  Future<dynamic> getJson(
    String path, {
    Map<String, dynamic>? params,
    bool? worldRegionOverride,
    bool forceRefresh = false,
  }) async {
    final uri = buildUri(
      path,
      params: params,
      worldRegionOverride: worldRegionOverride,
    );
    final key = uri.toString();

    if (!forceRefresh) {
      final hit = _cache[key];
      if (hit != null) {
        final age = DateTime.now().difference(hit.ts);
        if (age <= ApiConfig.freshCacheTtl) {
          return hit.data;
        }
        if (age <= ApiConfig.staleCacheTtl) {
          unawaited(_fetchFresh(uri, key).catchError((_) => null));
          return hit.data;
        }
        _cache.remove(key);
      }
    }

    return _fetchFresh(uri, key);
  }

  Future<dynamic> _fetchFresh(Uri uri, String key) {
    final existing = _inflight[key];
    if (existing != null) return existing;

    final future = () async {
      var lastStatus = 0;
      for (var attempt = 0; attempt < 3; attempt++) {
        final res = await _client
            .get(uri, headers: const {'Accept': 'application/json'})
            .timeout(ApiConfig.requestTimeout);
        lastStatus = res.statusCode;
        if (res.statusCode == 429 && attempt < 2) {
          await Future<void>.delayed(Duration(milliseconds: 500 * (attempt + 1)));
          continue;
        }
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw Exception('API HTTP ${res.statusCode}');
        }
        final decoded = jsonDecode(res.body);
        _cache[key] = _CacheEntry(DateTime.now(), decoded);
        return decoded;
      }
      throw Exception('API HTTP $lastStatus');
    }()
        .whenComplete(() => _inflight.remove(key));

    _inflight[key] = future;
    return future;
  }

  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final res = await _client
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);

    dynamic decoded;
    try {
      decoded = jsonDecode(res.body);
    } catch (_) {
      decoded = <String, dynamic>{};
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = decoded is Map && decoded['error'] != null
          ? decoded['error'].toString()
          : 'API HTTP ${res.statusCode}';
      throw Exception(msg);
    }
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  void dispose() => _client.close();
}
