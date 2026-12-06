import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/camera_settings.dart';
import '../models/colorway.dart';
import '../models/film_style.dart';
import '../models/photo_entry.dart';

class StorageService {
  StorageService._();
  static final StorageService instance = StorageService._();

  static const _keySettings = 'kinetik_settings_v1';
  static const _keyEasyDefaultsMigrated = 'kinetik_easy_defaults_v2';
  static const _keyStyles = 'kinetik_styles_v1';
  static const _keyCustomColorways = 'kinetik_colorways_v1';
  static const _keyFilmRoll = 'kinetik_film_roll_v1';
  static const _keyActivityHeatmap = 'kinetik_activity_heatmap_v1';

  Future<SharedPreferences> _getPrefs() => SharedPreferences.getInstance();

  Future<CameraSettings> loadSettings() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_keySettings);
    if (raw == null || raw.isEmpty) {
      if (prefs.getBool(_keyEasyDefaultsMigrated) != true) {
        await prefs.setBool(_keyEasyDefaultsMigrated, true);
      }
      return const CameraSettings();
    }
    try {
      var settings = CameraSettings.fromJsonString(raw);
      if (prefs.getBool(_keyEasyDefaultsMigrated) != true) {
        settings = settings.copyWith(
          proModeEnabled: false,
          showFiltersStrip: true,
          gridType: GridOverlayType.none,
          showHorizonLevel: false,
          focusPeakingEnabled: false,
          showHistogram: false,
        );
        await prefs.setString(_keySettings, settings.toJsonString());
        await prefs.setBool(_keyEasyDefaultsMigrated, true);
      }
      return settings;
    } catch (_) {
      return const CameraSettings();
    }
  }

  Future<void> saveSettings(CameraSettings settings) async {
    final prefs = await _getPrefs();
    await prefs.setString(_keySettings, settings.toJsonString());
    if (prefs.getBool(_keyEasyDefaultsMigrated) != true) {
      await prefs.setBool(_keyEasyDefaultsMigrated, true);
    }
  }

  Future<List<FilmStyle>> loadStyles() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_keyStyles);
    if (raw == null || raw.isEmpty) return List<FilmStyle>.from(FilmStyle.defaults);
    try {
      final decoded = FilmStyle.decodeList(raw);
      if (decoded.isEmpty) return List<FilmStyle>.from(FilmStyle.defaults);
      // Merge in any newly shipped built-in styles if missing
      final byId = {for (final s in decoded) s.id: s};
      var maxOrder = decoded.fold<int>(0, (m, s) => s.sortOrder > m ? s.sortOrder : m);
      for (final def in FilmStyle.defaults) {
        if (!byId.containsKey(def.id)) {
          maxOrder++;
          decoded.add(def.copyWith(sortOrder: maxOrder));
        }
      }
      decoded.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return decoded;
    } catch (_) {
      return List<FilmStyle>.from(FilmStyle.defaults);
    }
  }

  Future<void> saveStyles(List<FilmStyle> styles) async {
    final prefs = await _getPrefs();
    await prefs.setString(_keyStyles, FilmStyle.encodeList(styles));
  }

  Future<List<CameraColorway>> loadCustomColorways() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_keyCustomColorways);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => CameraColorway.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCustomColorways(List<CameraColorway> list) async {
    final prefs = await _getPrefs();
    await prefs.setString(
      _keyCustomColorways,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<PhotoEntry>> loadFilmRoll() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_keyFilmRoll);
    if (raw == null || raw.isEmpty) return [];
    try {
      final items = PhotoEntry.decodeList(raw);
      items.sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
      return items;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveFilmRoll(List<PhotoEntry> items) async {
    final prefs = await _getPrefs();
    await prefs.setString(_keyFilmRoll, PhotoEntry.encodeList(items));
  }

  Future<Map<String, int>> loadActivityCounts() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_keyActivityHeatmap);
    if (raw == null || raw.isEmpty) return {};
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return map.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, int>> incrementActivityToday() async {
    final now = DateTime.now();
    final key = _dayKey(now);
    final counts = await loadActivityCounts();
    counts[key] = (counts[key] ?? 0) + 1;
    final prefs = await _getPrefs();
    await prefs.setString(_keyActivityHeatmap, jsonEncode(counts));
    return counts;
  }

  static String _dayKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
}
