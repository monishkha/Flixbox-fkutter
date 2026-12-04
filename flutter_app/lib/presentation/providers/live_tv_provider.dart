import 'package:flutter/foundation.dart';
import '../../data/models/catalog_item.dart';
import '../../data/repositories/catalog_repository.dart';

/// Manages Live TV channels, top-10 dynamic categories, and instant channel search.
class LiveTvProvider extends ChangeNotifier {
  final ICatalogRepository _catalog;

  LiveTvProvider(this._catalog);

  List<LiveChannel> _channels = const [];
  List<LiveChannel> get channels => _channels;

  bool _loading = false;
  bool get loading => _loading;

  String? _error;
  String? get error => _error;

  String _selectedCategory = 'All';
  String get selectedCategory => _selectedCategory;

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  bool _loadedOnce = false;

  void ensureLoaded() {
    if (_loadedOnce && _channels.isNotEmpty) return;
    loadChannels();
  }

  Future<void> loadChannels({bool force = false}) async {
    if (_loading && !force) return;
    _loadedOnce = true;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _channels = await _catalog.loadLiveTvChannels();
      if (_channels.isEmpty) {
        _error = 'No live channels available right now.';
      }
    } catch (_) {
      _error = 'Could not load Live TV channels.';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  List<String> get categories {
    final counts = <String, int>{};
    for (final ch in _channels) {
      final cat = ch.category.trim().isEmpty ? 'General' : ch.category.trim();
      counts[cat] = (counts[cat] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ['All', ...sorted.take(10).map((e) => e.key)];
  }

  List<LiveChannel> get filteredChannels {
    final q = _searchQuery.trim().toLowerCase();
    return _channels.where((ch) {
      if (_selectedCategory != 'All' &&
          ch.category.trim().toLowerCase() != _selectedCategory.toLowerCase()) {
        return false;
      }
      if (q.isNotEmpty) {
        return ch.name.toLowerCase().contains(q) ||
            ch.category.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  void setCategory(String category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }
}
