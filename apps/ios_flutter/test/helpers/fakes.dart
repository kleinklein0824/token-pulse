import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/network/sse.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/data/cache/snapshot_cache.dart';
import 'package:token_pulse/data/models/budget.dart';
import 'package:token_pulse/data/models/catalog.dart';
import 'package:token_pulse/data/models/devices.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/models/heatmap.dart';
import 'package:token_pulse/data/models/local_lan.dart';
import 'package:token_pulse/data/models/model_overview.dart';
import 'package:token_pulse/data/models/model_vendors.dart';
import 'package:token_pulse/data/models/projects.dart';
import 'package:token_pulse/data/models/summary.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/live_stream_provider.dart';
import 'package:token_pulse/providers/tray_provider.dart';
import 'package:token_pulse/services/tray_platform.dart';
import 'package:token_pulse/services/widget_bridge.dart';
import 'package:token_pulse/services/local_discovery.dart';
import 'package:token_pulse/services/local_backend.dart';

import 'fixtures.dart';

/// In-memory [ConfigStore] standing in for the Keychain in tests.
class InMemoryConfigStore implements ConfigStore {
  InMemoryConfigStore([AppConfig initial = const AppConfig()])
      : value = initial,
        _profiles = ConfigProfiles(
          cloud: initial.isLocal ? AppConfig.empty : AppConfig(baseUrl: initial.baseUrl, readToken: initial.readToken),
          local: initial.isLocal
              ? AppConfig(baseUrl: initial.baseUrl, readToken: initial.readToken, mode: AppMode.local)
              : const AppConfig(mode: AppMode.local),
          mode: initial.mode,
        );

  AppConfig value;
  int writes = 0;
  int clears = 0;
  ConfigProfiles _profiles;

  @override
  Future<AppConfig> read() async => value;

  @override
  Future<void> write(AppConfig config) async {
    writes++;
    value = config;
    _profiles = config.isLocal
        ? _profiles.copyWith(local: AppConfig(baseUrl: config.baseUrl, readToken: config.readToken, mode: AppMode.local), mode: AppMode.local)
        : _profiles.copyWith(cloud: AppConfig(baseUrl: config.baseUrl, readToken: config.readToken), mode: AppMode.cloud);
  }

  @override
  Future<void> clear() async {
    clears++;
    _profiles = ConfigProfiles(cloud: AppConfig.empty, local: _profiles.local, mode: _profiles.mode);
    value = _profiles.active;
  }

  @override
  Future<ConfigProfiles> readProfiles() async => _profiles;

  @override
  Future<void> writeProfiles(ConfigProfiles profiles) async {
    writes++;
    _profiles = profiles;
    value = profiles.active;
  }
}

/// Test double for [LocalDiscovery]; set [pairing] to simulate a running
/// `token-pulse local` instance and [error] to simulate discovery failure.
class FakeLocalDiscovery implements LocalDiscovery {
  FakeLocalDiscovery({this.pairing, this.error});

  LocalPairing? pairing;
  Object? error;
  int calls = 0;

  @override
  List<String> get candidates => const <String>[];

  @override
  Future<LocalPairing> discover() async {
    calls++;
    final failure = error;
    if (failure != null) throw failure;
    final found = pairing;
    if (found == null) {
      throw const ApiException(
        code: 'local_unavailable',
        message: '未发现本机服务：请先在电脑上运行 token-pulse local（默认 http://127.0.0.1:8787），再点击“自动发现本机服务”',
        kind: ApiErrorKind.configuration,
      );
    }
    return found;
  }
}

class FakeWidgetBridge implements WidgetBridge {
  final List<WidgetSnapshot> snapshots = <WidgetSnapshot>[];

  @override
  Future<void> sync(WidgetSnapshot snapshot) async {
    snapshots.add(snapshot);
  }
}

/// Test double for the desktop local backend supervisor.
class FakeLocalBackendSupervisor extends ChangeNotifier implements LocalBackendSupervisor {
  FakeLocalBackendSupervisor({LocalBackendStatus? initial, LocalBackendStatus? result})
      : _status = initial ?? const LocalBackendStatus(state: LocalBackendState.idle),
        _result = result ?? const LocalBackendStatus(state: LocalBackendState.running, owned: true, port: 8787);

  LocalBackendStatus _status;
  LocalBackendStatus _result;
  int ensureRunningCalls = 0;
  int shutdownCalls = 0;

  @override
  LocalBackendStatus get status => _status;

  @override
  LocalBackendStatus get value => _status;

  void setResult(LocalBackendStatus result) => _result = result;

  @override
  Future<LocalBackendStatus> ensureRunning() async {
    ensureRunningCalls++;
    _status = _result;
    notifyListeners();
    return _status;
  }

  @override
  Future<void> shutdown() async {
    shutdownCalls++;
    _status = const LocalBackendStatus(state: LocalBackendState.idle);
    notifyListeners();
  }
}

/// Hand-written test double for [Repository] (no code generation needed).
class FakeRepository implements Repository {
  FakeRepository({
    RepositoryResult<SummaryResponse>? summary,
    this.harnessSummary,
    RepositoryResult<HarnessOverviewResponse>? overview,
    RepositoryResult<ModelOverviewResponse>? modelOverview,
    RepositoryResult<VendorOverviewResponse>? vendorOverview,
    RepositoryResult<ModelVendorsResponse>? modelVendors,
    RepositoryResult<HeatmapResponse>? heatmap,
    RepositoryResult<HeatmapYearsResponse>? heatmapYears,
    RepositoryResult<DevicesResponse>? devices,
    RepositoryResult<CatalogConfig>? catalog,
    RepositoryResult<BudgetStatusResponse>? budgetStatus,
    RepositoryResult<ProjectOverviewResponse>? projects,
    DateTime? fetchedAt,
  })  : summary = summary ?? RepositoryResult<SummaryResponse>(data: results.summary(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        overview = overview ?? RepositoryResult<HarnessOverviewResponse>(data: results.overview(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        modelOverview = modelOverview ?? RepositoryResult<ModelOverviewResponse>(data: results.modelOverview(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        vendorOverview = vendorOverview ?? RepositoryResult<VendorOverviewResponse>(data: results.vendorOverview(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        modelVendors = modelVendors ?? RepositoryResult<ModelVendorsResponse>(data: results.modelVendors(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        heatmap = heatmap ?? RepositoryResult<HeatmapResponse>(data: results.heatmap(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        heatmapYears = heatmapYears ??
            RepositoryResult<HeatmapYearsResponse>(data: const HeatmapYearsResponse(years: <int>[2026, 2025, 2024]), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        devices = devices ?? RepositoryResult<DevicesResponse>(data: results.devices(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        catalog = catalog ?? RepositoryResult<CatalogConfig>(data: results.catalog(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        projects = projects ?? RepositoryResult<ProjectOverviewResponse>(data: results.projects(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        budgetStatus = budgetStatus ?? RepositoryResult<BudgetStatusResponse>(data: const BudgetStatusResponse(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10));

  RepositoryResult<SummaryResponse> summary;
  RepositoryResult<SummaryResponse>? harnessSummary;
  RepositoryResult<HarnessOverviewResponse> overview;
  RepositoryResult<ModelOverviewResponse> modelOverview;
  RepositoryResult<VendorOverviewResponse> vendorOverview;
  RepositoryResult<ModelVendorsResponse> modelVendors;
  RepositoryResult<HeatmapResponse> heatmap;
  RepositoryResult<HeatmapYearsResponse> heatmapYears;
  RepositoryResult<DevicesResponse> devices;
  RepositoryResult<CatalogConfig> catalog;
  RepositoryResult<BudgetStatusResponse> budgetStatus;
  RepositoryResult<ProjectOverviewResponse> projects;

  final List<String> calls = <String>[];
  final List<String> summaryRanges = <String>[];
  final List<String?> summaryHarnesses = <String?>[];
  final List<String?> summaryFroms = <String?>[];
  final List<String?> summaryTos = <String?>[];
  final List<String> overviewRanges = <String>[];
  final List<String?> overviewFroms = <String?>[];
  final List<String?> overviewTos = <String?>[];
  final List<String> modelOverviewRanges = <String>[];
  final List<String?> modelOverviewHarnesses = <String?>[];
  final List<String?> modelOverviewFroms = <String?>[];
  final List<String?> modelOverviewTos = <String?>[];
  final List<String> vendorOverviewRanges = <String>[];
  final List<String?> vendorOverviewHarnesses = <String?>[];
  final List<String> modelVendorModels = <String>[];
  final List<String> modelVendorRanges = <String>[];
  final List<String?> modelVendorHarnesses = <String?>[];
  int heatmapCalls = 0;
  int heatmapYearsCalls = 0;
  final List<int> heatmapRequestedYears = <int>[];
  int devicesCalls = 0;
  int projectsCalls = 0;
  final List<String> projectsRanges = <String>[];
  final List<int> projectsLimits = <int>[];
  Object? projectsError;
  int catalogCalls = 0;
  int clearCacheCalls = 0;
  int validateCalls = 0;
  int saveCatalogCalls = 0;
  int budgetStatusCalls = 0;
  int budgetAdminCalls = 0;
  int saveBudgetCalls = 0;
  int testWebhookCalls = 0;
  AppConfig? lastValidated;
  Object? validateError;
  Object? saveCatalogError;
  CatalogConfig? savedCatalog;
  CatalogUpdateRequest? lastSavedRequest;
  int? lastSavedExpectedVersion;
  int clearCacheResult = 0;
  Object? summaryError;
  Object? overviewError;
  Object? modelOverviewError;
  Object? vendorOverviewError;
  Object? modelVendorsError;
  Object? heatmapError;
  Object? heatmapYearsError;
  Object? devicesError;
  Object? catalogError;
  Object? budgetStatusError;
  Object? budgetAdminError;
  Object? saveBudgetError;
  Object? testWebhookError;
  BudgetAdminResponse budgetAdmin = const BudgetAdminResponse();
  BudgetConfig? savedBudget;
  String? lastSavedAdminKey;
  String? lastFetchedAdminKey;
  BudgetTestResponse testWebhookResult = const BudgetTestResponse(ok: true, kind: 'generic', statusCode: 200, durationMs: 12);
  Future<BudgetTestResponse> Function()? testWebhookHandler;
  final List<({String? webhookId, BudgetWebhookConfig? webhook, String? adminKey})> testWebhookRequests =
      <({String? webhookId, BudgetWebhookConfig? webhook, String? adminKey})>[];
  LocalLanInfo localLanInfo = const LocalLanInfo(
    serverUrl: 'http://127.0.0.1:8787',
    readToken: 'read-local',
    deviceName: 'Klein',
    lanEnabled: false,
    lanUrls: <String>[],
  );
  Object? localLanError;
  Object? localLanToggleError;
  final List<bool> lanToggleRequests = <bool>[];

  @override
  SnapshotCache get cache => throw UnimplementedError('FakeRepository has no cache');

  @override
  Future<RepositoryResult<SummaryResponse>> fetchSummary({
    String range = 'today',
    String? from,
    String? to,
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) async {
    calls.add('summary');
    summaryRanges.add(range);
    summaryHarnesses.add(harness);
    summaryFroms.add(from);
    summaryTos.add(to);
    final error = summaryError;
    if (error != null) throw error;
    final source = harness == null ? summary : (harnessSummary ?? RepositoryResult<SummaryResponse>(data: summary.data, stale: summary.stale, fetchedAt: summary.fetchedAt));
    return source;
  }

  @override
  Future<RepositoryResult<HarnessOverviewResponse>> fetchHarnessOverview({
    String range = 'today',
    String? device,
    String? from,
    String? to,
  }) async {
    calls.add('harnessOverview');
    overviewRanges.add(range);
    overviewFroms.add(from);
    overviewTos.add(to);
    final error = overviewError;
    if (error != null) throw error;
    return overview;
  }

  @override
  Future<RepositoryResult<ModelVendorsResponse>> fetchModelVendors({
    required String canonicalModel,
    String range = 'today',
    String? harness,
    String? device,
  }) async {
    calls.add('modelVendors');
    modelVendorModels.add(canonicalModel);
    modelVendorRanges.add(range);
    modelVendorHarnesses.add(harness);
    final error = modelVendorsError;
    if (error != null) throw error;
    return modelVendors;
  }

  @override
  Future<RepositoryResult<ModelOverviewResponse>> fetchModelOverview({
    String range = 'today',
    String? harness,
    String? model,
    String? vendor,
    String? device,
    String? from,
    String? to,
  }) async {
    calls.add('modelOverview');
    modelOverviewRanges.add(range);
    modelOverviewHarnesses.add(harness);
    modelOverviewFroms.add(from);
    modelOverviewTos.add(to);
    final error = modelOverviewError;
    if (error != null) throw error;
    return modelOverview;
  }

  @override
  Future<RepositoryResult<VendorOverviewResponse>> fetchVendorOverview({
    String range = 'today',
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) async {
    calls.add('vendorOverview');
    vendorOverviewRanges.add(range);
    vendorOverviewHarnesses.add(harness);
    final error = vendorOverviewError;
    if (error != null) throw error;
    return vendorOverview;
  }

  @override
  Future<RepositoryResult<HeatmapResponse>> fetchHeatmap({required int year, String? harness, String? model, String? vendor, String? device}) async {
    calls.add('heatmap');
    heatmapCalls++;
    heatmapRequestedYears.add(year);
    final error = heatmapError;
    if (error != null) throw error;
    return heatmap;
  }

  @override
  Future<RepositoryResult<HeatmapYearsResponse>> fetchHeatmapYears() async {
    calls.add('heatmapYears');
    heatmapYearsCalls++;
    final error = heatmapYearsError;
    if (error != null) throw error;
    return heatmapYears;
  }

  @override
  Future<RepositoryResult<DevicesResponse>> fetchDevices() async {
    calls.add('devices');
    devicesCalls++;
    final error = devicesError;
    if (error != null) throw error;
    return devices;
  }

  @override
  Future<RepositoryResult<CatalogConfig>> fetchCatalog() async {
    calls.add('catalog');
    catalogCalls++;
    final error = catalogError;
    if (error != null) throw error;
    return catalog;
  }

  @override
  Future<RepositoryResult<ProjectOverviewResponse>> fetchProjects({String range = 'today', String? device, int limit = 20}) async {
    calls.add('projects');
    projectsCalls++;
    projectsRanges.add(range);
    projectsLimits.add(limit);
    final error = projectsError;
    if (error != null) throw error;
    return projects;
  }

  @override
  Future<RepositoryResult<CatalogConfig>> saveCatalog({required CatalogUpdateRequest request, required int expectedVersion}) async {
    saveCatalogCalls++;
    lastSavedRequest = request;
    lastSavedExpectedVersion = expectedVersion;
    final error = saveCatalogError;
    if (error != null) throw error;
    final updated = savedCatalog ?? catalog.data.copyWith(version: expectedVersion + 1);
    catalog = RepositoryResult<CatalogConfig>(data: updated, stale: false, fetchedAt: DateTime(2026, 3, 15, 10, 30));
    return catalog;
  }

  @override
  Future<RepositoryResult<BudgetStatusResponse>> fetchBudgetStatus() async {
    calls.add('budgetStatus');
    budgetStatusCalls++;
    final error = budgetStatusError;
    if (error != null) throw error;
    return budgetStatus;
  }

  @override
  Future<BudgetAdminResponse> fetchBudgetAdmin({String? adminKey}) async {
    calls.add('budgetAdmin');
    budgetAdminCalls++;
    lastFetchedAdminKey = adminKey;
    final error = budgetAdminError;
    if (error != null) throw error;
    return budgetAdmin;
  }

  @override
  Future<BudgetAdminResponse> saveBudget(BudgetConfig budget, {String? adminKey}) async {
    calls.add('saveBudget');
    saveBudgetCalls++;
    savedBudget = budget;
    lastSavedAdminKey = adminKey;
    final error = saveBudgetError;
    if (error != null) throw error;
    final updated = BudgetAdminResponse(
      config: budget,
      updatedAt: DateTime(2026, 3, 15, 10, 30),
      alerts: budgetAdmin.alerts,
    );
    budgetAdmin = updated;
    return updated;
  }

  @override
  Future<BudgetTestResponse> testBudgetWebhook({String? webhookId, BudgetWebhookConfig? webhook, String? adminKey}) async {
    calls.add('testBudgetWebhook');
    testWebhookCalls++;
    testWebhookRequests.add((webhookId: webhookId, webhook: webhook, adminKey: adminKey));
    final error = testWebhookError;
    if (error != null) throw error;
    final handler = testWebhookHandler;
    if (handler != null) return handler();
    return testWebhookResult;
  }

  @override
  Future<void> validateConfig(AppConfig config) async {
    validateCalls++;
    lastValidated = config;
    final error = validateError;
    if (error != null) throw error;
  }

  @override
  Future<LocalLanInfo> fetchLocalLanInfo() async {
    calls.add('localLanInfo');
    final error = localLanError;
    if (error != null) throw error;
    return localLanInfo;
  }

  @override
  Future<LocalLanInfo> setLocalLanAccess({required bool enabled}) async {
    calls.add('setLocalLanAccess');
    lanToggleRequests.add(enabled);
    final error = localLanToggleError;
    if (error != null) throw error;
    localLanInfo = LocalLanInfo(
      serverUrl: localLanInfo.serverUrl,
      readToken: localLanInfo.readToken,
      deviceName: localLanInfo.deviceName,
      lanEnabled: enabled,
      lanUrls: enabled ? const <String>['http://192.168.1.20:8787'] : const <String>[],
    );
    return localLanInfo;
  }

  @override
  Future<int> clearCache() async {
    clearCacheCalls++;
    return clearCacheResult;
  }
}

/// Builds a configured [ProviderScope] override list for widget tests.
/// [liveEvents] can be used to drive SSE behaviour; by default nothing is emitted.
List<Override> testOverrides({
  required SharedPreferences prefs,
  required FakeRepository repository,
  FakeWidgetBridge? bridge,
  InMemoryConfigStore? configStore,
  Stream<LiveEvent>? liveEvents,
  LocalDiscovery? localDiscovery,
  LocalBackendSupervisor? localBackend,
  TrayPlatform? trayPlatform,
}) =>
    <Override>[
      sharedPreferencesProvider.overrideWithValue(prefs),
      configStoreProvider.overrideWithValue(configStore ?? InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'test-read-token'))),
      repositoryProvider.overrideWithValue(repository),
      widgetBridgeProvider.overrideWithValue(bridge ?? FakeWidgetBridge()),
      liveEventsProvider.overrideWith((ref) => liveEvents ?? const Stream<LiveEvent>.empty()),
      localDiscoveryProvider.overrideWithValue(localDiscovery ?? FakeLocalDiscovery()),
      localBackendProvider.overrideWithValue(localBackend ?? NoopLocalBackendSupervisor()),
      if (trayPlatform != null) trayPlatformProvider.overrideWithValue(trayPlatform),
    ];

/// Recording test double for the Windows tray channel.
class FakeTrayPlatform implements TrayPlatform {
  FakeTrayPlatform({
    this.isSupported = true,
    this.initializeResult = true,
    this.autoStart = false,
    this.autoStartSucceeds = true,
  });

  @override
  final bool isSupported;
  bool initializeResult;
  bool autoStart;
  bool autoStartSucceeds;
  TrayActionHandler? handler;
  final List<String> calls = <String>[];
  final List<bool> closeToTrayValues = <bool>[];
  final List<String> tooltips = <String>[];
  final List<String> summaries = <String>[];
  final List<({bool available, bool enabled})> lanStates = <({bool available, bool enabled})>[];
  int showWindowCalls = 0;
  int quitCalls = 0;

  @override
  void setActionHandler(TrayActionHandler? handler) {
    this.handler = handler;
  }

  @override
  Future<bool> initialize() async {
    calls.add('initialize');
    return initializeResult;
  }

  @override
  Future<void> setCloseToTray(bool enabled) async {
    calls.add('setCloseToTray');
    closeToTrayValues.add(enabled);
  }

  @override
  Future<void> setTooltip(String tooltip) async {
    calls.add('setTooltip');
    tooltips.add(tooltip);
  }

  @override
  Future<void> setSummary(String summary) async {
    calls.add('setSummary');
    summaries.add(summary);
  }

  @override
  Future<void> setLanState({required bool available, required bool enabled}) async {
    calls.add('setLanState');
    lanStates.add((available: available, enabled: enabled));
  }

  @override
  Future<void> showWindow() async {
    calls.add('showWindow');
    showWindowCalls++;
  }

  @override
  Future<void> quit() async {
    calls.add('quit');
    quitCalls++;
  }

  @override
  Future<bool> getAutoStart() async {
    calls.add('getAutoStart');
    return autoStart;
  }

  @override
  Future<bool> setAutoStart(bool enabled) async {
    calls.add('setAutoStart');
    if (autoStartSucceeds) autoStart = enabled;
    return autoStartSucceeds;
  }

  /// Simulates a native tray click/menu action arriving from Win32.
  void emit(String action) => handler?.call(action);
}
