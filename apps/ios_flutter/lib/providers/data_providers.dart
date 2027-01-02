import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/api_exception.dart';
import '../core/formatters/formatters.dart';
import '../core/storage/config_store.dart';
import '../data/models/budget.dart';
import '../data/models/catalog.dart';
import '../data/models/devices.dart';
import '../data/models/harness_overview.dart';
import '../data/models/heatmap.dart';
import '../data/models/model_overview.dart';
import '../data/models/model_vendors.dart';
import '../data/models/projects.dart';
import '../data/models/summary.dart';
import '../data/repository.dart';
import 'core_providers.dart';
import 'timezone_provider.dart';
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
      throw const ApiException(
        code: 'config_loading',
        message: '正在读取本地配置…',
        kind: ApiErrorKind.configuration,
      );
    }
    throw _notConfigured;
  }
  if (!config.isConfigured) {
    if (config.isLocal) {
      throw const ApiException(
        code: 'not_configured',
        message: '尚未连接本机服务，请前往「设置」点击「自动发现本机服务」',
        kind: ApiErrorKind.configuration,
      );
    }
    throw _notConfigured;
  }
  return config;
}

/// Today totals + 24h hourly trend for the Overview tab.
final todaySummaryProvider = FutureProvider<RepositoryResult<SummaryResponse>>((
  ref,
) async {
  requireConfig(ref);
  ref.watch(timezoneOffsetProvider);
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
final summaryRangeProvider =
    FutureProvider.family<RepositoryResult<SummaryResponse>, String>((
      ref,
      range,
    ) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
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

/// Month-to-date summary for the Overview month card: from the 1st of the
/// viewer's current local month through today (YYYY-MM-DD). The local calendar
/// follows [nowProvider]; the repository sends the viewer's timezone offset so
/// the server buckets days the same way. Day-card data is
/// [todaySummaryProvider]. SSE refreshes invalidate this provider so the month
/// total stays live.
final monthSummaryProvider = FutureProvider<RepositoryResult<SummaryResponse>>((
  ref,
) async {
  requireConfig(ref);
  ref.watch(timezoneOffsetProvider);
  final now = ref.watch(nowProvider)();
  final monthStart = DateTime(now.year, now.month, 1);
  final filters = ref.watch(filtersProvider);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchSummary(
    range: 'custom',
    from: formatDate(monthStart),
    to: formatDate(now),
    harness: filters.harness,
    model: filters.model,
    vendor: filters.vendor,
    device: filters.device,
  );
});

/// Current-year GitHub-style activity heatmap.
final todayHeatmapProvider = FutureProvider<RepositoryResult<HeatmapResponse>>((
  ref,
) async {
  requireConfig(ref);
  ref.watch(timezoneOffsetProvider);
  final year = ref.watch(nowProvider)().year;
  final filters = ref.watch(filtersProvider);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchHeatmap(
    year: year,
    harness: filters.harness,
    model: filters.model,
    vendor: filters.vendor,
    device: filters.device,
  );
});

/// Years available for the yearly heatmap selector, sorted newest first.
///
/// Calls `GET /heatmap/years` (the server already includes the current year)
/// and always merges the viewer's current year. When the endpoint is missing,
/// fails, or returns no usable years, degrades to the current year plus the
/// previous five years so the selector stays usable offline and on older
/// servers.
final heatmapYearsProvider = FutureProvider<List<int>>((ref) async {
  requireConfig(ref);
  ref.watch(timezoneOffsetProvider);
  final currentYear = ref.watch(nowProvider)().year;
  final fallback = List<int>.unmodifiable(<int>[
    for (var i = 0; i < 6; i++) currentYear - i,
  ]);
  final repository = ref.watch(repositoryProvider);
  try {
    final result = await repository.fetchHeatmapYears();
    // Older servers answer 404/405/501 with an empty list (see
    // Repository.fetchHeatmapYears); treat that like a failure so the selector
    // still offers local fallback years instead of collapsing to one option.
    if (result.data.years.isEmpty) return fallback;
    final years = <int>{currentYear, ...result.data.years}.toList()
      ..sort((a, b) => b.compareTo(a));
    return List<int>.unmodifiable(years);
  } on ApiException {
    // The year list is an optional enhancement: network, auth, server and
    // parse failures degrade to local fallback years instead of breaking the
    // selector or the yearly heatmap itself.
    return fallback;
  }
});

/// Currently selected heatmap year, defaulting to the viewer's current year.
///
/// The user's selection is remembered across refreshes of
/// [heatmapYearsProvider]. If the selected year is not in the available list
/// it falls back to the current year when available, otherwise to the newest
/// available year.
class SelectedHeatmapYearNotifier extends Notifier<int> {
  int? _preferred;

  @override
  int build() {
    final currentYear = ref.watch(nowProvider)().year;
    return _resolve(currentYear, ref.watch(heatmapYearsProvider).value);
  }

  /// Selects [year]. A year outside the available list falls back to the
  /// current year when available, otherwise to the newest available year.
  void select(int year) {
    final currentYear = ref.read(nowProvider)().year;
    final available = ref.read(heatmapYearsProvider).value;
    if (available != null &&
        available.isNotEmpty &&
        !available.contains(year)) {
      _preferred = available.contains(currentYear)
          ? currentYear
          : available.first;
    } else {
      _preferred = year;
    }
    state = _resolve(currentYear, available);
  }

  int _resolve(int currentYear, List<int>? available) {
    final preferred = _preferred;
    if (available == null || available.isEmpty) return preferred ?? currentYear;
    if (preferred != null && available.contains(preferred)) return preferred;
    if (available.contains(currentYear)) return currentYear;
    return available.first;
  }
}

final selectedHeatmapYearProvider =
    NotifierProvider<SelectedHeatmapYearNotifier, int>(
      SelectedHeatmapYearNotifier.new,
    );

/// Yearly activity heatmap for an explicit year. New UI pairs this with
/// [selectedHeatmapYearProvider]:
/// `ref.watch(heatmapForYearProvider(ref.watch(selectedHeatmapYearProvider)))`.
/// [todayHeatmapProvider] keeps its original current-year semantics for the
/// legacy UI and tests.
final heatmapForYearProvider =
    FutureProvider.family<RepositoryResult<HeatmapResponse>, int>((
      ref,
      year,
    ) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final filters = ref.watch(filtersProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchHeatmap(
        year: year,
        harness: filters.harness,
        model: filters.model,
        vendor: filters.vendor,
        device: filters.device,
      );
    });

/// Harness ranking for the selected global range.
final harnessOverviewProvider =
    FutureProvider<RepositoryResult<HarnessOverviewResponse>>((ref) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final range = ref.watch(rangeProvider);
      final filters = ref.watch(filtersProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchHarnessOverview(
        range: range,
        device: filters.device,
      );
    });

/// Registered devices (Settings tab + active harness pills).
/// Exact per-model overview with each model's real vendor split.
final modelOverviewProvider =
    FutureProvider<RepositoryResult<ModelOverviewResponse>>((ref) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final range = ref.watch(rangeProvider);
      final filters = ref.watch(filtersProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchModelOverview(
        range: range,
        harness: filters.harness,
        model: filters.model,
        vendor: filters.vendor,
        device: filters.device,
      );
    });

/// Period identity for the usage poster (week = `7d`, month = `custom` with
/// the local month-to-date window). Kept separate from the global dashboard
/// range so the poster always matches the summary card it is printed beside.
@immutable
class OverviewPeriodQuery {
  const OverviewPeriodQuery({required this.range, this.from, this.to});

  final String range;
  final String? from;
  final String? to;

  @override
  bool operator ==(Object other) =>
      other is OverviewPeriodQuery &&
      other.range == range &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(range, from, to);
}

/// Harness ranking for one poster period (lazy: only watched while the summary
/// poster template is visible, so the default receipt card issues no extra
/// requests).
final harnessOverviewForPeriodProvider =
    FutureProvider.family<
      RepositoryResult<HarnessOverviewResponse>,
      OverviewPeriodQuery
    >((ref, query) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final filters = ref.watch(filtersProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchHarnessOverview(
        range: query.range,
        device: filters.device,
        from: query.from,
        to: query.to,
      );
    });

/// Model ranking for one poster period, matching [harnessOverviewForPeriodProvider].
final modelOverviewForPeriodProvider =
    FutureProvider.family<
      RepositoryResult<ModelOverviewResponse>,
      OverviewPeriodQuery
    >((ref, query) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final filters = ref.watch(filtersProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchModelOverview(
        range: query.range,
        harness: filters.harness,
        model: filters.model,
        vendor: filters.vendor,
        device: filters.device,
        from: query.from,
        to: query.to,
      );
    });

/// Exact per-vendor overview with each vendor's model split.
final vendorOverviewProvider =
    FutureProvider<RepositoryResult<VendorOverviewResponse>>((ref) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final range = ref.watch(rangeProvider);
      final filters = ref.watch(filtersProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchVendorOverview(
        range: range,
        harness: filters.harness,
        model: filters.model,
        vendor: filters.vendor,
        device: filters.device,
      );
    });

/// Registered devices (Settings tab + active harness pills).
final devicesProvider = FutureProvider<RepositoryResult<DevicesResponse>>((
  ref,
) async {
  requireConfig(ref);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchDevices();
});

/// Anonymized project ranking for the selected range/device.
final projectsProvider =
    FutureProvider<RepositoryResult<ProjectOverviewResponse>>((ref) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final range = ref.watch(rangeProvider);
      final filters = ref.watch(filtersProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchProjects(
        range: range,
        device: filters.device,
        limit: 20,
      );
    });

/// Catalog configuration for the online editor.
final catalogProvider = FutureProvider<RepositoryResult<CatalogConfig>>((
  ref,
) async {
  requireConfig(ref);
  final repository = ref.watch(repositoryProvider);
  return repository.fetchCatalog();
});

/// Read-only budget progress, burn rate and spike state. Invalidated by SSE
/// `budget` events and dashboard refreshes so the Hero/island stay live.
final budgetStatusProvider =
    FutureProvider<RepositoryResult<BudgetStatusResponse>>((ref) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchBudgetStatus();
    });

@immutable
class ModelVendorsQuery {
  const ModelVendorsQuery({
    required this.canonicalModel,
    required this.range,
    this.harness,
  });

  final String canonicalModel;
  final String range;
  final String? harness;

  @override
  bool operator ==(Object other) =>
      other is ModelVendorsQuery &&
      other.canonicalModel == canonicalModel &&
      other.range == range &&
      other.harness == harness;

  @override
  int get hashCode => Object.hash(canonicalModel, range, harness);
}

/// Cross-vendor matrix for one canonical model.
final modelVendorsProvider =
    FutureProvider.family<
      RepositoryResult<ModelVendorsResponse>,
      ModelVendorsQuery
    >((ref, query) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchModelVendors(
        canonicalModel: query.canonicalModel,
        range: query.range,
        harness: query.harness,
      );
    });

@immutable
class HarnessSummaryQuery {
  const HarnessSummaryQuery({required this.harnessId, required this.range});

  final String harnessId;
  final String range;

  @override
  bool operator ==(Object other) =>
      other is HarnessSummaryQuery &&
      other.harnessId == harnessId &&
      other.range == range;

  @override
  int get hashCode => Object.hash(harnessId, range);
}

/// Per-harness summary + trend used by the harness detail page.
final harnessSummaryProvider =
    FutureProvider.family<
      RepositoryResult<SummaryResponse>,
      HarnessSummaryQuery
    >((ref, query) async {
      requireConfig(ref);
      ref.watch(timezoneOffsetProvider);
      final repository = ref.watch(repositoryProvider);
      return repository.fetchSummary(
        range: query.range,
        harness: query.harnessId,
      );
    });

/// Canonical model row with exact vendor/harness attribution from
/// `/matrix/model-overview`.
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

  /// Vendors that actually served this model, from `/matrix/model-overview`.
  final Set<String> vendors;
  final Set<String> harnesses;

  int get vendorCount => vendors.length;
  int get harnessCount => harnesses.length;
}

/// Exact model ranking derived from `/matrix/model-overview` (no upper-bound
/// vendor attribution from harness totals).
List<ModelAggregate> aggregateModelsFromModelOverview(
  ModelOverviewResponse? overview,
) {
  if (overview == null) return const <ModelAggregate>[];
  final result = <ModelAggregate>[];
  for (final model in overview.models) {
    if (model.canonicalModel.isEmpty) continue;
    result.add(
      ModelAggregate(
        canonicalModel: model.canonicalModel,
        modelFamily: model.modelFamily,
        totalTokens: model.totalTokens,
        estimatedCostUsd: model.estimatedCostUsd,
        eventCount: model.eventCount,
        vendors: Set<String>.unmodifiable(
          model.vendors
              .map((v) => v.providerVendor)
              .where((name) => name.isNotEmpty),
        ),
        harnesses: Set<String>.unmodifiable(model.harnesses),
      ),
    );
  }
  result.sort((a, b) {
    final byTokens = b.totalTokens.compareTo(a.totalTokens);
    if (byTokens != 0) return byTokens;
    return a.canonicalModel.compareTo(b.canonicalModel);
  });
  return result;
}

final modelAggregatesProvider = Provider<List<ModelAggregate>>(
  (ref) => aggregateModelsFromModelOverview(
    ref.watch(modelOverviewProvider).value?.data,
  ),
);

/// Harnesses ordered by total tokens (descending) for ranking + widget data.
List<HarnessOverviewItem> rankHarnessesFromOverview(
  HarnessOverviewResponse? overview,
) {
  if (overview == null) return const <HarnessOverviewItem>[];
  final items = List<HarnessOverviewItem>.of(overview.harnesses);
  items.sort((a, b) {
    final byTokens = b.totalTokens.compareTo(a.totalTokens);
    if (byTokens != 0) return byTokens;
    return a.harnessId.compareTo(b.harnessId);
  });
  return items;
}

final rankedHarnessesProvider = Provider<List<HarnessOverviewItem>>(
  (ref) =>
      rankHarnessesFromOverview(ref.watch(harnessOverviewProvider).value?.data),
);
