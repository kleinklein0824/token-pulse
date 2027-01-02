import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/api_client.dart';
import '../core/network/sse.dart';
import '../core/storage/config_store.dart';
import '../data/cache/snapshot_cache.dart';
import '../data/repository.dart';
import '../data/storage/project_alias_store.dart';
import '../services/local_backend.dart';
import '../services/local_discovery.dart';

/// Overridden in `main()` with the loaded [SharedPreferences] instance.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden with SharedPreferences.getInstance()');
});

final secureStorageProvider = Provider<FlutterSecureStorage>((ref) {
  return const FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
});

final configStoreProvider = Provider<ConfigStore>((ref) => SecureConfigStore(ref.watch(secureStorageProvider)));

final snapshotCacheProvider = Provider<SnapshotCache>((ref) => SnapshotCache(ref.watch(sharedPreferencesProvider)));

/// Local-only project aliases; no networking layer depends on this store.
final projectAliasStoreProvider = Provider<ProjectAliasStore>((ref) => ProjectAliasStore(ref.watch(sharedPreferencesProvider)));

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

/// Discovers a running `token-pulse local` instance for the local mode.
final localDiscoveryProvider = Provider<LocalDiscovery>((ref) => LocalDiscovery(client: ref.watch(apiClientProvider)));

/// Desktop shell supervisor for the local backend; overridden in `main()` on
/// desktop platforms and a no-op elsewhere (web, mobile, tests).
final localBackendProvider = Provider<LocalBackendSupervisor>((ref) => NoopLocalBackendSupervisor());

/// Injectable clock used for request timestamps and timezone detection.
final nowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Resolves the viewer's UTC offset in minutes for a given instant.
final timezoneOffsetResolverProvider = Provider<int Function(DateTime)>(
  (ref) => (DateTime instant) => instant.timeZoneOffset.inMinutes,
);

final repositoryProvider = Provider<Repository>((ref) {
  final now = ref.watch(nowProvider);
  final offsetResolver = ref.watch(timezoneOffsetResolverProvider);
  return Repository(
    client: ref.watch(apiClientProvider),
    configStore: ref.watch(configStoreProvider),
    cache: ref.watch(snapshotCacheProvider),
    clock: now,
    timezoneOffsetMinutes: () => offsetResolver(now()),
  );
});

final liveStreamClientProvider = Provider<LiveStreamClient>((ref) => LiveStreamClient());

/// Server URL + Read Token, loaded from secure storage and updated in place.
class ConfigNotifier extends AsyncNotifier<AppConfig> {
  @override
  Future<AppConfig> build() => ref.read(configStoreProvider).read();

  /// Normalizes the URL, persists to secure storage and notifies every
  /// provider that watches the configuration.
  Future<AppConfig> save(AppConfig config) async {
    final normalized = AppConfig(baseUrl: normalizeBaseUrl(config.baseUrl), readToken: config.readToken.trim(), mode: config.mode);
    await ref.read(configStoreProvider).write(normalized);
    state = AsyncData(normalized);
    return normalized;
  }

  Future<void> clear() async {
    final store = ref.read(configStoreProvider);
    await store.clear();
    state = AsyncData(await store.read());
  }

  /// Switches the active backend mode, restoring that mode's saved profile.
  /// The other profile stays untouched in secure storage.
  Future<AppConfig> activateMode(AppMode mode) async {
    final store = ref.read(configStoreProvider);
    final profiles = await store.readProfiles();
    final next = profiles.copyWith(mode: mode);
    await store.writeProfiles(next);
    final active = next.active;
    state = AsyncData(active);
    return active;
  }

  /// Removes only the saved local pairing (the cloud profile is kept).
  Future<void> clearLocal() async {
    final store = ref.read(configStoreProvider);
    final profiles = await store.readProfiles();
    final next = ConfigProfiles(cloud: profiles.cloud, local: const AppConfig(mode: AppMode.local), mode: AppMode.local);
    await store.writeProfiles(next);
    state = AsyncData(next.active);
  }
}

final configProvider = AsyncNotifierProvider<ConfigNotifier, AppConfig>(ConfigNotifier.new);

/// Both saved profiles (cloud + local) and the active mode, for the Settings UI.
final configProfilesProvider = FutureProvider<ConfigProfiles>((ref) async {
  ref.watch(configProvider);
  return ref.read(configStoreProvider).readProfiles();
});

/// Outcome of the connection check performed after saving the configuration.
class ConnectionStatus {
  const ConnectionStatus({this.checking = false, this.ok, this.message});

  final bool checking;
  final bool? ok;
  final String? message;
}

class ConnectionStatusNotifier extends Notifier<ConnectionStatus> {
  @override
  ConnectionStatus build() => const ConnectionStatus();

  void markChecking() => state = const ConnectionStatus(checking: true);

  void markSuccess() => state = const ConnectionStatus(ok: true);

  void markFailure(String message) => state = ConnectionStatus(ok: false, message: message);

  void reset() => state = const ConnectionStatus();
}

final connectionStatusProvider = NotifierProvider<ConnectionStatusNotifier, ConnectionStatus>(ConnectionStatusNotifier.new);
