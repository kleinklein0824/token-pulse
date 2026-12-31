import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/api_exception.dart';
import '../core/storage/config_store.dart';
import '../data/models/catalog.dart';
import '../data/models/devices.dart';
import '../data/models/harness_overview.dart';
import '../data/models/heatmap.dart';
import '../data/models/model_vendors.dart';
import '../data/models/summary.dart';
import '../data/repository.dart';
import 'core_providers.dart';
import 'ui_state_providers.dart';

const ApiException _notConfigured = ApiException(
  code: 'not_configured',
  message: '尚未配置云端服务地址与 Read Token，请前往「设置」完成配置',
  kind: ApiErrorKind.configuration,
);

/// Watches the secure configuration and throws a configuration error while
/// it is loading or missing. Every data provider starts with this guard.
AppConfig requireConfig(Ref ref) {
  final async = ref.watch(configProvider);
  final config = async.value;
  if (config == null) {
    if (async.isLoading) {
      throw const ApiException(code: 'config_loading', message: '正在读取本地配置…', kind: ApiErrorKind.configuration);
    }
    throw _notConfigured;
  }
  if (!config.isConfigured) throw _notConfigured;
  return config;
}

/// Today totals + 24h hourly trend for the Overview tab.
final todaySummaryProvider = FutureProvider<RepositoryResult<SummaryResponse>>((ref) async {
  requireConfig(ref);
  final filters = ref.watch(filtersProvider);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchSummary(
    range: 'today',
    harness: filters.harness,
    model: filters.model,
    vendor: filters.vendor,
    device: filters.device,
  );
});

/// Summary for an arbitrary range preset (used by the Overview trend card when
/// the user switches away from `today`). `today` itself is served by
/// [todaySummaryProvider] so the hero and the live stream share one request.
final summaryRangeProvider = FutureProvider.family<RepositoryResult<SummaryResponse>, String>((ref, range) async {
  requireConfig(ref);
  final filters = ref.watch(filtersProvider);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchSummary(
    range: range,
    harness: filters.harness,
    model: filters.model,
    vendor: filters.vendor,
    device: filters.device,
  );
});

/// Current-year GitHub-style activity heatmap.
final todayHeatmapProvider = FutureProvider<RepositoryResult<HeatmapResponse>>((ref) async {
  requireConfig(ref);
  final filters = ref.watch(filtersProvider);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchHeatmap(
    year: DateTime.now().year,
    harness: filters.harness,
    model: filters.model,
    vendor: filters.vendor,
    device: filters.device,
  );
});

/// Harness ranking for the selected global range.
final harnessOverviewProvider = FutureProvider<RepositoryResult<HarnessOverviewResponse>>((ref) async {
  requireConfig(ref);
  final range = ref.watch(rangeProvider);
  final filters = ref.watch(filtersProvider);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchHarnessOverview(range: range, device: filters.device);
});

/// Registered devices (Settings tab + active harness pills).
final devicesProvider = FutureProvider<RepositoryResult<DevicesResponse>>((ref) async {
  requireConfig(ref);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchDevices();
});

/// Catalog configuration for the online editor.
final catalogProvider = FutureProvider<RepositoryResult<CatalogConfig>>((ref) async {
  requireConfig(ref);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchCatalog();
});

@immutable
class ModelVendorsQuery {
  const ModelVendorsQuery({required this.canonicalModel, required this.range, this.harness});

  final String canonicalModel;
  final String range;
  final String? harness;

  @override
  bool operator ==(Object other) => other is ModelVendorsQuery && other.canonicalModel == canonicalModel && other.range == range && other.harness == harness;

  @override
  int get hashCode => Object.hash(canonicalModel, range, harness);
}

/// Cross-vendor matrix for one canonical model.
final modelVendorsProvider = FutureProvider.family<RepositoryResult<ModelVendorsResponse>, ModelVendorsQuery>((ref, query) async {
  requireConfig(ref);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchModelVendors(canonicalModel: query.canonicalModel, range: query.range, harness: query.harness);
});

@immutable
class HarnessSummaryQuery {
  const HarnessSummaryQuery({required this.harnessId, required this.range});

  final String harnessId;
  final String range;

  @override
  bool operator ==(Object other) => other is HarnessSummaryQuery && other.harnessId == harnessId && other.range == range;

  @override
  int get hashCode => Object.hash(harnessId, range);
}

/// Per-harness summary + trend used by the harness detail page.
final harnessSummaryProvider = FutureProvider.family<RepositoryResult<SummaryResponse>, HarnessSummaryQuery>((ref, query) async {
  requireConfig(ref);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchSummary(range: query.range, harness: query.harnessId);
});

/// Canonical model row aggregated from every harness in the overview payload.
class ModelAggregate {
  const ModelAggregate({
    required this.canonicalModel,
    this.modelFamily,
    this.totalTokens = 0,
    this.estimatedCostUsd = 0,
    this.eventCount = 0,
    this.vendors = const <String>{},
    this.harnesses = const <String>{},
  });

  final String canonicalModel;
  final String? modelFamily;
  final int totalTokens;
  final double estimatedCostUsd;
  final int eventCount;

  /// Vendors seen on harnesses that consumed this model (upper bound; the
  /// exact vendor breakdown comes from `/matrix/model-vendors`).
  final Set<String> vendors;
  final Set<String> harnesses;

  int get vendorCount => vendors.length;
  int get harnessCount => harnesses.length;
}

class _ModelAccumulator {
  _ModelAccumulator(this.canonicalModel, this.modelFamily);

  final String canonicalModel;
  String? modelFamily;
  int totalTokens = 0;
  double estimatedCostUsd = 0;
  int eventCount = 0;
  final Set<String> vendors = <String>{};
  final Set<String> harnesses = <String>{};

  ModelAggregate build() => ModelAggregate(
        canonicalModel: canonicalModel,
        modelFamily: modelFamily,
        totalTokens: totalTokens,
        estimatedCostUsd: estimatedCostUsd,
        eventCount: eventCount,
        vendors: Set<String>.unmodifiable(vendors),
        harnesses: Set<String>.unmodifiable(harnesses),
      );
}

/// Deduplicated canonical models derived from `/matrix/harness-overview`.
List<ModelAggregate> aggregateModelsFromOverview(HarnessOverviewResponse? overview) {
  if (overview == null) return const <ModelAggregate>[];
  final map = <String, _ModelAccumulator>{};
  for (final harness in overview.harnesses) {
    final vendorNames = harness.vendors.map((vendor) => vendor.providerVendor).where((name) => name.isNotEmpty);
    for (final model in harness.models) {
      if (model.canonicalModel.isEmpty) continue;
      final accumulator = map.putIfAbsent(model.canonicalModel, () => _ModelAccumulator(model.canonicalModel, model.modelFamily));
      accumulator.modelFamily ??= model.modelFamily;
      accumulator.totalTokens += model.totalTokens;
      accumulator.estimatedCostUsd += model.estimatedCostUsd;
      accumulator.eventCount += model.eventCount;
      accumulator.harnesses.add(harness.harnessId);
      accumulator.vendors.addAll(vendorNames);
    }
  }
  final result = map.values.map((accumulator) => accumulator.build()).toList()
    ..sort((a, b) => b.totalTokens.compareTo(a.totalTokens));
  return result;
}

final modelAggregatesProvider = Provider<List<ModelAggregate>>((ref) => aggregateModelsFromOverview(ref.watch(harnessOverviewProvider).value?.data));

/// Harnesses ordered by total tokens (descending) for ranking + widget data.
List<HarnessOverviewItem> rankHarnessesFromOverview(HarnessOverviewResponse? overview) {
  if (overview == null) return const <HarnessOverviewItem>[];
  final items = List<HarnessOverviewItem>.of(overview.harnesses);
  items.sort((a, b) {
    final byTokens = b.totalTokens.compareTo(a.totalTokens);
    if (byTokens != 0) return byTokens;
    return a.harnessId.compareTo(b.harnessId);
  });
  return items;
}

final rankedHarnessesProvider = Provider<List<HarnessOverviewItem>>((ref) => rankHarnessesFromOverview(ref.watch(harnessOverviewProvider).value?.data));