import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';

/// Manages debounced remote + instant local catalog search.
class SearchProvider extends ChangeNotifier {
  final ICatalogRepository _catalog;
  final List<CatalogItem> localPool;

  SearchProvider({required ICatalogRepository catalog, required this.localPool});

  static const List<String> genreShortcuts = [
    'Action',
    'Thriller',
    'Comedy',
    'Drama',
    'Sci-Fi',
    'Horror',
    'Crime',
    'Romance',
    'Hindi',
    'Tamil',
    'Telugu',
    'Anime',
  ];

  String _query = '';
  String get query => _query;

  List<CatalogItem> _results = const [];
  List<CatalogItem> get results => _results;

  bool _loading = false;
  bool get loading => _loading;

  String? _error;
  String? get error => _error;

  Timer? _debounce;
  int _requestId = 0;

  void updateQuery(String value) {
    final trimmed = value.trim();
    _query = value;
    _error = null;
    _debounce?.cancel();

    if (trimmed.isEmpty) {
      _results = const [];
      _loading = false;
      notifyListeners();
      return;
    }

    // Immediate local match for zero-latency feedback
    final qLower = trimmed.toLowerCase();
    final localMatches = localPool.where((item) {
      return item.title.toLowerCase().contains(qLower) ||
          item.overview.toLowerCase().contains(qLower) ||
          item.genres.any((g) => g.toLowerCase().contains(qLower));
    }).take(24).toList();

    _results = localMatches;
    _loading = trimmed.length >= 2;
    notifyListeners();

    if (trimmed.length < 2) return;

    final reqId = ++_requestId;
    _debounce = Timer(const Duration(milliseconds: 320), () async {
      try {
        final remote = await _catalog.searchMovies(trimmed, limit: 30);
        if (reqId != _requestId) return;
        final seen = <String>{};
        final merged = <CatalogItem>[];
        for (final item in [...remote, ...localMatches]) {
          final key =
              '${item.isSeries ? 's' : 'm'}:${item.effectiveTmdbId.isNotEmpty ? item.effectiveTmdbId : item.title.toLowerCase()}';
          if (seen.add(key)) merged.add(item);
        }
        _results = merged;
        _loading = false;
        notifyListeners();
      } catch (_) {
        if (reqId != _requestId) return;
        _loading = false;
        if (_results.isEmpty) {
          _error = 'Search temporarily unavailable. Please try again.';
        }
        notifyListeners();
      }
    });
  }

  void clear() {
    _debounce?.cancel();
    _requestId++;
    _query = '';
    _results = const [];
    _loading = false;
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}
