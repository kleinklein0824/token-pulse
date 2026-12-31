import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/api_client.dart';
import '../core/network/sse.dart';
import '../core/storage/config_store.dart';
import '../data/cache/snapshot_cache.dart';
import '../data/repository.dart';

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

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());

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
    final normalized = AppConfig(baseUrl: normalizeBaseUrl(config.baseUrl), readToken: config.readToken.trim());
    await ref.read(configStoreProvider).write(normalized);
    state = AsyncData(normalized);
    return normalized;
  }

  Future<void> clear() async {
    await ref.read(configStoreProvider).clear();
    state = const AsyncData(AppConfig.empty);
  }
}

final configProvider = AsyncNotifierProvider<ConfigNotifier, AppConfig>(ConfigNotifier.new);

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
