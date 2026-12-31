import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../constants/app_constants.dart';

/// Which backend the dashboard talks to. Both profiles are persisted side by
/// side so the user can switch at any time without re-entering credentials.
enum AppMode { cloud, local }

/// Server URL + Read Token. Never persisted outside the Keychain / secure storage.
class AppConfig {
  const AppConfig({this.baseUrl = '', this.readToken = '', this.mode = AppMode.cloud});

  /// Either `https://host` or `https://host/api/v1`; normalized on save.
  final String baseUrl;
  final String readToken;
  final AppMode mode;

  bool get isLocal => mode == AppMode.local;
  bool get isCloud => mode == AppMode.cloud;
  bool get isConfigured => baseUrl.trim().isNotEmpty && readToken.trim().isNotEmpty;

  AppConfig copyWith({String? baseUrl, String? readToken, AppMode? mode}) => AppConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        readToken: readToken ?? this.readToken,
        mode: mode ?? this.mode,
      );

  static const AppConfig empty = AppConfig();

  @override
  bool operator ==(Object other) =>
      other is AppConfig && other.baseUrl == baseUrl && other.readToken == readToken && other.mode == mode;

  @override
  int get hashCode => Object.hash(baseUrl, readToken, mode);

  // Intentionally no toString() with the token: it must never end up in logs.
}

/// Both saved connection profiles plus the currently active mode.
class ConfigProfiles {
  const ConfigProfiles({this.cloud = AppConfig.empty, this.local = const AppConfig(mode: AppMode.local), this.mode = AppMode.cloud});

  final AppConfig cloud;
  final AppConfig local;
  final AppMode mode;

  AppConfig get active => mode == AppMode.local ? local : cloud;
  bool get hasCloud => cloud.isConfigured;
  bool get hasLocal => local.isConfigured;

  ConfigProfiles copyWith({AppConfig? cloud, AppConfig? local, AppMode? mode}) => ConfigProfiles(
        cloud: cloud ?? this.cloud,
        local: local ?? this.local,
        mode: mode ?? this.mode,
      );

  static const ConfigProfiles empty = ConfigProfiles();
}

abstract class ConfigStore {
  /// The active configuration (cloud or local, depending on the active mode).
  Future<AppConfig> read();

  /// Saves [config] into its own profile (by [AppConfig.mode]) and activates it.
  Future<void> write(AppConfig config);

  /// Clears the cloud profile (existing behaviour of "清除配置").
  Future<void> clear();

  /// Reads both saved profiles and the active mode.
  Future<ConfigProfiles> readProfiles();

  /// Persists both profiles and the active mode.
  Future<void> writeProfiles(ConfigProfiles profiles);
}

/// Keychain-backed store (`server_url` and `read_token` hold the active config
/// for compatibility; each mode also keeps its own profile keys).
class SecureConfigStore implements ConfigStore {
  SecureConfigStore(this._storage);

  final FlutterSecureStorage _storage;

  @override
  Future<AppConfig> read() async {
    final profiles = await readProfiles();
    return profiles.active;
  }

  @override
  Future<ConfigProfiles> readProfiles() async {
    final modeRaw = await _storage.read(key: AppConstants.configModeKey);
    final mode = modeRaw == 'local' ? AppMode.local : AppMode.cloud;
    var cloudUrl = await _storage.read(key: AppConstants.cloudServerUrlKey) ?? '';
    var cloudToken = await _storage.read(key: AppConstants.cloudReadTokenKey) ?? '';
    var localUrl = await _storage.read(key: AppConstants.localServerUrlKey) ?? '';
    var localToken = await _storage.read(key: AppConstants.localReadTokenKey) ?? '';
    // Migration from the single-profile layout: the active keys are the cloud
    // profile unless the mode says the active config is local.
    final activeUrl = await _storage.read(key: AppConstants.serverUrlKey) ?? '';
    final activeToken = await _storage.read(key: AppConstants.readTokenKey) ?? '';
    if (cloudUrl.isEmpty && cloudToken.isEmpty && activeUrl.isNotEmpty && mode == AppMode.cloud) {
      cloudUrl = activeUrl;
      cloudToken = activeToken;
    }
    if (localUrl.isEmpty && localToken.isEmpty && activeUrl.isNotEmpty && mode == AppMode.local) {
      localUrl = activeUrl;
      localToken = activeToken;
    }
    return ConfigProfiles(
      cloud: AppConfig(baseUrl: cloudUrl, readToken: cloudToken),
      local: AppConfig(baseUrl: localUrl, readToken: localToken, mode: AppMode.local),
      mode: mode,
    );
  }

  @override
  Future<void> write(AppConfig config) async {
    final profiles = await readProfiles();
    final next = config.mode == AppMode.local
        ? profiles.copyWith(local: AppConfig(baseUrl: config.baseUrl, readToken: config.readToken, mode: AppMode.local), mode: AppMode.local)
        : profiles.copyWith(cloud: AppConfig(baseUrl: config.baseUrl, readToken: config.readToken), mode: AppMode.cloud);
    await writeProfiles(next);
  }

  @override
  Future<void> clear() async {
    final profiles = await readProfiles();
    await writeProfiles(ConfigProfiles(
      cloud: AppConfig.empty,
      local: profiles.local,
      mode: profiles.mode == AppMode.local ? AppMode.local : AppMode.cloud,
    ));
  }

  @override
  Future<void> writeProfiles(ConfigProfiles profiles) async {
    await _storage.write(key: AppConstants.cloudServerUrlKey, value: profiles.cloud.baseUrl);
    await _storage.write(key: AppConstants.cloudReadTokenKey, value: profiles.cloud.readToken);
    await _storage.write(key: AppConstants.localServerUrlKey, value: profiles.local.baseUrl);
    await _storage.write(key: AppConstants.localReadTokenKey, value: profiles.local.readToken);
    await _storage.write(key: AppConstants.configModeKey, value: profiles.mode == AppMode.local ? 'local' : 'cloud');
    final active = profiles.active;
    await _storage.write(key: AppConstants.serverUrlKey, value: active.baseUrl);
    await _storage.write(key: AppConstants.readTokenKey, value: active.readToken);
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
