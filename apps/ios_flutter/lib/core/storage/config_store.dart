import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../constants/app_constants.dart';

/// Server URL + Read Token. Never persisted outside the Keychain / secure storage.
class AppConfig {
  const AppConfig({this.baseUrl = '', this.readToken = ''});

  /// Either `https://host` or `https://host/api/v1`; normalized on save.
  final String baseUrl;
  final String readToken;

  bool get isConfigured => baseUrl.trim().isNotEmpty && readToken.trim().isNotEmpty;

  AppConfig copyWith({String? baseUrl, String? readToken}) => AppConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        readToken: readToken ?? this.readToken,
      );

  static const AppConfig empty = AppConfig();

  @override
  bool operator ==(Object other) => other is AppConfig && other.baseUrl == baseUrl && other.readToken == readToken;

  @override
  int get hashCode => Object.hash(baseUrl, readToken);

  // Intentionally no toString() with the token: it must never end up in logs.
}

abstract class ConfigStore {
  Future<AppConfig> read();
  Future<void> write(AppConfig config);
  Future<void> clear();
}

/// Keychain-backed store (`server_url` and `read_token` keys per DESIGN §13).
class SecureConfigStore implements ConfigStore {
  SecureConfigStore(this._storage);

  final FlutterSecureStorage _storage;

  @override
  Future<AppConfig> read() async {
    final url = await _storage.read(key: AppConstants.serverUrlKey) ?? '';
    final token = await _storage.read(key: AppConstants.readTokenKey) ?? '';
    return AppConfig(baseUrl: url, readToken: token);
  }

  @override
  Future<void> write(AppConfig config) async {
    await _storage.write(key: AppConstants.serverUrlKey, value: config.baseUrl);
    await _storage.write(key: AppConstants.readTokenKey, value: config.readToken);
  }

  @override
  Future<void> clear() async {
    await _storage.delete(key: AppConstants.serverUrlKey);
    await _storage.delete(key: AppConstants.readTokenKey);
  }
}

/// Normalize a user-entered server URL to the API base (`.../api/v1`).
/// Returns an empty string for blank input. Accepts URLs that already end in
/// `/api/v1` (with or without a trailing slash).
String normalizeBaseUrl(String raw) {
  var url = raw.trim();
  if (url.isEmpty) return '';
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  if (url.isEmpty) return '';
  if (url.endsWith(AppConstants.apiPrefix)) return url;
  return '$url${AppConstants.apiPrefix}';
}
