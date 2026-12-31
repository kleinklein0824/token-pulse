import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/network/sse.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/data/cache/snapshot_cache.dart';
import 'package:token_pulse/data/models/catalog.dart';
import 'package:token_pulse/data/models/devices.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/models/heatmap.dart';
import 'package:token_pulse/data/models/model_overview.dart';
import 'package:token_pulse/data/models/model_vendors.dart';
import 'package:token_pulse/data/models/summary.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/live_stream_provider.dart';
import 'package:token_pulse/services/widget_bridge.dart';

import 'fixtures.dart';

/// In-memory [ConfigStore] standing in for the Keychain in tests.
class InMemoryConfigStore implements ConfigStore {
  InMemoryConfigStore([this.value = const AppConfig()]);

  AppConfig value;
  int writes = 0;
  int clears = 0;

  @override
  Future<AppConfig> read() async => value;

  @override
  Future<void> write(AppConfig config) async {
    writes++;
    value = config;
  }

  @override
  Future<void> clear() async {
    clears++;
    value = const AppConfig();
  }
}

class FakeWidgetBridge implements WidgetBridge {
  final List<WidgetSnapshot> snapshots = <WidgetSnapshot>[];

  @override
  Future<void> sync(WidgetSnapshot snapshot) async {
    snapshots.add(snapshot);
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
    RepositoryResult<DevicesResponse>? devices,
    RepositoryResult<CatalogConfig>? catalog,
    DateTime? fetchedAt,
  })  : summary = summary ?? RepositoryResult<SummaryResponse>(data: results.summary(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        overview = overview ?? RepositoryResult<HarnessOverviewResponse>(data: results.overview(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        modelOverview = modelOverview ?? RepositoryResult<ModelOverviewResponse>(data: results.modelOverview(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        vendorOverview = vendorOverview ?? RepositoryResult<VendorOverviewResponse>(data: results.vendorOverview(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        modelVendors = modelVendors ?? RepositoryResult<ModelVendorsResponse>(data: results.modelVendors(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        heatmap = heatmap ?? RepositoryResult<HeatmapResponse>(data: results.heatmap(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        devices = devices ?? RepositoryResult<DevicesResponse>(data: results.devices(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10)),
        catalog = catalog ?? RepositoryResult<CatalogConfig>(data: results.catalog(), stale: false, fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10));

  RepositoryResult<SummaryResponse> summary;
  RepositoryResult<SummaryResponse>? harnessSummary;
  RepositoryResult<HarnessOverviewResponse> overview;
  RepositoryResult<ModelOverviewResponse> modelOverview;
  RepositoryResult<VendorOverviewResponse> vendorOverview;
  RepositoryResult<ModelVendorsResponse> modelVendors;
  RepositoryResult<HeatmapResponse> heatmap;
  RepositoryResult<DevicesResponse> devices;
  RepositoryResult<CatalogConfig> catalog;

  final List<String> calls = <String>[];
  final List<String> summaryRanges = <String>[];
  final List<String?> summaryHarnesses = <String?>[];
  final List<String> overviewRanges = <String>[];
  final List<String> modelOverviewRanges = <String>[];
  final List<String?> modelOverviewHarnesses = <String?>[];
  final List<String> vendorOverviewRanges = <String>[];
  final List<String?> vendorOverviewHarnesses = <String?>[];
  final List<String> modelVendorModels = <String>[];
  final List<String> modelVendorRanges = <String>[];
  final List<String?> modelVendorHarnesses = <String?>[];
  int heatmapCalls = 0;
  int devicesCalls = 0;
  int catalogCalls = 0;
  int clearCacheCalls = 0;
  int validateCalls = 0;
  int saveCatalogCalls = 0;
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
  Object? devicesError;
  Object? catalogError;

  @override
  SnapshotCache get cache => throw UnimplementedError('FakeRepository has no cache');

  @override
  Future<RepositoryResult<SummaryResponse>> fetchSummary({
    String range = 'today',
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) async {
    calls.add('summary');
    summaryRanges.add(range);
    summaryHarnesses.add(harness);
    final error = summaryError;
    if (error != null) throw error;
    final source = harness == null ? summary : (harnessSummary ?? RepositoryResult<SummaryResponse>(data: summary.data, stale: summary.stale, fetchedAt: summary.fetchedAt));
    return source;
  }

  @override
  Future<RepositoryResult<HarnessOverviewResponse>> fetchHarnessOverview({String range = 'today', String? device}) async {
    calls.add('harnessOverview');
    overviewRanges.add(range);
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
  }) async {
    calls.add('modelOverview');
    modelOverviewRanges.add(range);
    modelOverviewHarnesses.add(harness);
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
    final error = heatmapError;
    if (error != null) throw error;
    return heatmap;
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
  Future<void> validateConfig(AppConfig config) async {
    validateCalls++;
    lastValidated = config;
    final error = validateError;
    if (error != null) throw error;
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
}) =>
    <Override>[
      sharedPreferencesProvider.overrideWithValue(prefs),
      configStoreProvider.overrideWithValue(configStore ?? InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'test-read-token'))),
      repositoryProvider.overrideWithValue(repository),
      widgetBridgeProvider.overrideWithValue(bridge ?? FakeWidgetBridge()),
      liveEventsProvider.overrideWith((ref) => liveEvents ?? const Stream<LiveEvent>.empty()),
    ];
