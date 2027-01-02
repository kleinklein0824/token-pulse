import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../models/json_utils.dart';

/// A cached API snapshot together with the local time it was fetched.
class CachedSnapshot<T> {
  const CachedSnapshot({required this.data, required this.fetchedAt});

  final T data;
  final DateTime fetchedAt;
}

/// Stable cache keys per endpoint + query identity. Only the Read Token and
/// server URL are excluded from the cache — snapshots never contain secrets.
class CacheKeys {
  CacheKeys._();

  static String summary(
    String range, {
    String? harness,
    String? model,
    String? vendor,
    String? device,
    String? from,
    String? to,
  }) {
    final base =
        'summary:$range:${harness ?? '*'}:${model ?? '*'}:${vendor ?? '*'}:${device ?? '*'}';
    final hasFrom = from != null && from.isNotEmpty;
    final hasTo = to != null && to.isNotEmpty;
    if (!hasFrom && !hasTo) return base;
    return '$base:from=${from ?? ''}:to=${to ?? ''}';
  }

  static String harnessOverview(
    String range, {
    String? device,
    String? from,
    String? to,
  }) {
    final base = 'harness_overview:$range:${device ?? '*'}';
    return _appendWindow(base, from, to);
  }

  static String modelVendors(
    String canonicalModel,
    String range, {
    String? harness,
    String? device,
  }) =>
      'model_vendors:$canonicalModel:$range:${harness ?? '*'}:${device ?? '*'}';

  static String modelOverview(
    String range, {
    String? harness,
    String? model,
    String? vendor,
    String? device,
    String? from,
    String? to,
  }) {
    final base =
        'model_overview:$range:${harness ?? '*'}:${model ?? '*'}:${vendor ?? '*'}:${device ?? '*'}';
    return _appendWindow(base, from, to);
  }

  /// Custom windows append `:from=<from>:to=<to>`; preset ranges keep the
  /// original key shape so existing cached snapshots stay valid.
  static String _appendWindow(String base, String? from, String? to) {
    final hasFrom = from != null && from.isNotEmpty;
    final hasTo = to != null && to.isNotEmpty;
    if (!hasFrom && !hasTo) return base;
    return '$base:from=${from ?? ''}:to=${to ?? ''}';
  }

  static String vendorOverview(
    String range, {
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) =>
      'vendor_overview:$range:${harness ?? '*'}:${model ?? '*'}:${vendor ?? '*'}:${device ?? '*'}';

  static String heatmap(
    int year, {
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) =>
      'heatmap:$year:${harness ?? '*'}:${model ?? '*'}:${vendor ?? '*'}:${device ?? '*'}';

  static const String devices = 'devices';
  static const String catalog = 'catalog';
  static const String heatmapYears = 'heatmap_years';
  static const String budgetStatus = 'budget_status';

  static String projects(String range, {String? device, int limit = 20}) =>
      'projects:$range:${device ?? '*'}:$limit';
}

/// Persistent last-known-good snapshots stored as JSON in SharedPreferences
/// (`<prefix><key>` -> `{"fetched_at": ISO8601, "data": {...}}`).
class SnapshotCache {
  SnapshotCache(this._prefs);

  final SharedPreferences _prefs;

  String _storageKey(String key) => '${AppConstants.cacheKeyPrefix}$key';

  Future<void> write(
    String key,
    Map<String, dynamic> data, {
    DateTime? fetchedAt,
  }) async {
    final payload = jsonEncode(<String, dynamic>{
      'fetched_at': (fetchedAt ?? DateTime.now()).toUtc().toIso8601String(),
      'data': data,
    });
    await _prefs.setString(_storageKey(key), payload);
  }

  /// Returns null when the entry is missing or corrupted (corrupt entries are
  /// ignored rather than crashing the offline start-up).
  CachedSnapshot<T>? read<T>(
    String key,
    T Function(Map<String, dynamic>) parser,
  ) {
    final raw = _prefs.getString(_storageKey(key));
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final fetchedAt = DateTime.tryParse(asString(decoded['fetched_at']));
      final data = decoded['data'];
      if (fetchedAt == null || data is! Map) return null;
      return CachedSnapshot<T>(
        data: parser(data.cast<String, dynamic>()),
        fetchedAt: fetchedAt.toLocal(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> remove(String key) => _prefs.remove(_storageKey(key));

  /// Removes every TokenPulse snapshot, leaving other preferences untouched.
  Future<int> clear() async {
    final keys = _prefs
        .getKeys()
        .where((key) => key.startsWith(AppConstants.cacheKeyPrefix))
        .toList(growable: false);
    for (final key in keys) {
      await _prefs.remove(key);
    }
    return keys.length;
  }

  int get entryCount => _prefs
      .getKeys()
      .where((key) => key.startsWith(AppConstants.cacheKeyPrefix))
      .length;
}
