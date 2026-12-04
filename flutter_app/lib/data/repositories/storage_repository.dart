import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/catalog_item.dart';

/// Dependency Inversion interface for local persistence.
abstract interface class IStorageRepository {
  Future<Set<String>> loadSavedIds();
  Future<void> saveSavedIds(Set<String> ids);
  Future<List<ContinueWatchingEntry>> loadContinueWatching();
  Future<void> saveContinueWatching(List<ContinueWatchingEntry> entries);
  Future<bool> loadWorldRegion();
  Future<void> saveWorldRegion(bool world);
}

class SharedPreferencesStorageRepository implements IStorageRepository {
  static const _savedKey = 'flixbox_saved_ids_v1';
  static const _cwKey = 'flixbox_continue_watching_v1';
  static const _regionKey = 'flixbox_world_region_v1';

  SharedPreferences? _prefs;

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  @override
  Future<Set<String>> loadSavedIds() async {
    final prefs = await _ensurePrefs();
    final list = prefs.getStringList(_savedKey) ?? const [];
    return list.where((e) => e.trim().isNotEmpty).toSet();
  }

  @override
  Future<void> saveSavedIds(Set<String> ids) async {
    final prefs = await _ensurePrefs();
    await prefs.setStringList(_savedKey, ids.toList());
  }

  @override
  Future<List<ContinueWatchingEntry>> loadContinueWatching() async {
    final prefs = await _ensurePrefs();
    final raw = prefs.getString(_cwKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(ContinueWatchingEntry.fromJson)
          .where((e) => e.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveContinueWatching(List<ContinueWatchingEntry> entries) async {
    final prefs = await _ensurePrefs();
    final encoded = jsonEncode(entries.take(20).map((e) => e.toJson()).toList());
    await prefs.setString(_cwKey, encoded);
  }

  @override
  Future<bool> loadWorldRegion() async {
    final prefs = await _ensurePrefs();
    return prefs.getBool(_regionKey) ?? false;
  }

  @override
  Future<void> saveWorldRegion(bool world) async {
    final prefs = await _ensurePrefs();
    await prefs.setBool(_regionKey, world);
  }
}
