import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';

/// Local-only aliases for anonymous project hashes.
///
/// Aliases live exclusively in SharedPreferences under
/// [AppConstants.uiProjectAliasesKey]. They are never attached to API
/// requests, cached server payloads or SSE messages — the repository and
/// networking layers have no reference to this store.
class ProjectAliasStore {
  ProjectAliasStore(this._prefs);

  final SharedPreferences _prefs;

  /// Returns the persisted `project_hash -> alias` map. Corrupt entries are
  /// ignored rather than crashing startup.
  Map<String, String> readAll() {
    final raw = _prefs.getString(AppConstants.uiProjectAliasesKey);
    if (raw == null || raw.isEmpty) return const <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, String>{};
      final result = <String, String>{};
      decoded.forEach((key, value) {
        if (key is String && value is String) {
          final trimmed = value.trim();
          if (key.isNotEmpty && trimmed.isNotEmpty) result[key] = trimmed;
        }
      });
      return result;
    } catch (_) {
      return const <String, String>{};
    }
  }

  String? aliasFor(String projectHash) => readAll()[projectHash];

  /// Persists [alias] for [projectHash] locally. A blank alias removes it.
  Future<void> setAlias(String projectHash, String alias) async {
    final next = Map<String, String>.of(readAll());
    final trimmed = alias.trim();
    if (trimmed.isEmpty) {
      next.remove(projectHash);
    } else {
      next[projectHash] = trimmed;
    }
    await _write(next);
  }

  Future<void> removeAlias(String projectHash) async {
    final next = Map<String, String>.of(readAll())..remove(projectHash);
    await _write(next);
  }

  Future<void> _write(Map<String, String> aliases) async {
    if (aliases.isEmpty) {
      await _prefs.remove(AppConstants.uiProjectAliasesKey);
    } else {
      await _prefs.setString(AppConstants.uiProjectAliasesKey, jsonEncode(aliases));
    }
  }
}
