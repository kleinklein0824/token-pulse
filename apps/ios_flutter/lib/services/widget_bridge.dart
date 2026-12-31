import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

import '../core/constants/app_constants.dart';
import '../data/models/harness_overview.dart';
import '../data/models/summary.dart';
import '../providers/data_providers.dart';

/// Immutable snapshot pushed to the iOS WidgetKit extension via the App Group.
@immutable
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.todayTokens,
    required this.todayCostUsd,
    this.todayCacheHitRate,
    this.topHarnessName,
    this.topHarnessId,
    this.topHarnessTokens,
    this.topModelName,
    this.topModelTokens,
    required this.updatedAt,
  });

  final int todayTokens;
  final double todayCostUsd;
  final double? todayCacheHitRate;
  final String? topHarnessName;
  final String? topHarnessId;
  final int? topHarnessTokens;
  final String? topModelName;
  final int? topModelTokens;
  final DateTime updatedAt;

  /// Flat snake_case map written through `HomeWidget.saveWidgetData`.
  Map<String, Object> toWidgetData() => <String, Object>{
        AppConstants.widgetTodayTokens: todayTokens,
        AppConstants.widgetTodayCostUsd: todayCostUsd,
        AppConstants.widgetTodayCacheHitRate: ?todayCacheHitRate,
        AppConstants.widgetTopHarness: topHarnessName ?? '—',
        AppConstants.widgetTopHarnessId: topHarnessId ?? '',
        AppConstants.widgetTopHarnessTokens: topHarnessTokens ?? 0,
        AppConstants.widgetTopModel: topModelName ?? '—',
        AppConstants.widgetTopModelTokens: topModelTokens ?? 0,
        AppConstants.widgetUpdatedAt: updatedAt.toUtc().toIso8601String(),
      };
}

/// Builds the widget snapshot from the Overview data. Top harness / model are
/// the highest-token entries (lists are expected pre-sorted, but we sort again
/// defensively so callers cannot get it wrong).
WidgetSnapshot buildWidgetSnapshot({
  required SummaryResponse summary,
  required List<HarnessOverviewItem> harnesses,
  required List<ModelAggregate> models,
  required DateTime fetchedAt,
}) {
  HarnessOverviewItem? topHarness;
  for (final item in harnesses) {
    if (topHarness == null || item.totalTokens > topHarness.totalTokens) topHarness = item;
  }
  ModelAggregate? topModel;
  for (final model in models) {
    if (topModel == null || model.totalTokens > topModel.totalTokens) topModel = model;
  }
  return WidgetSnapshot(
    todayTokens: summary.totals.totalTokens,
    todayCostUsd: summary.totals.estimatedCostUsd,
    todayCacheHitRate: summary.totals.cacheHitRate,
    topHarnessName: topHarness == null ? null : harnessDisplayName(topHarness.harnessId),
    topHarnessId: topHarness?.harnessId,
    topHarnessTokens: topHarness?.totalTokens,
    topModelName: topModel?.canonicalModel,
    topModelTokens: topModel?.totalTokens,
    updatedAt: fetchedAt,
  );
}

/// Bridge used by the Overview tab; overridable in widget tests.
abstract class WidgetBridge {
  Future<void> sync(WidgetSnapshot snapshot);
}

/// home_widget backed implementation. Failures (e.g. running on a simulator
/// without the extension, or a widget test) are swallowed after a debug log —
/// a widget refresh must never break the dashboard.
class HomeWidgetBridge implements WidgetBridge {
  HomeWidgetBridge({this.appGroupId = AppConstants.appGroupId, this.widgetKind = AppConstants.widgetKind});

  final String appGroupId;
  final String widgetKind;
  bool _groupConfigured = false;

  @override
  Future<void> sync(WidgetSnapshot snapshot) async {
    try {
      if (!_groupConfigured) {
        await HomeWidget.setAppGroupId(appGroupId);
        _groupConfigured = true;
      }
      final data = snapshot.toWidgetData();
      for (final entry in data.entries) {
        final value = entry.value;
        if (value is int) {
          await HomeWidget.saveWidgetData<int>(entry.key, value);
        } else if (value is double) {
          await HomeWidget.saveWidgetData<double>(entry.key, value);
        } else {
          await HomeWidget.saveWidgetData<String>(entry.key, value.toString());
        }
      }
      await HomeWidget.updateWidget(name: widgetKind, iOSName: widgetKind);
    } on MissingPluginException {
      if (kDebugMode) debugPrint('TokenPulse widget bridge unavailable (missing platform plugin).');
    } catch (error) {
      if (kDebugMode) debugPrint('TokenPulse widget sync failed: $error');
    }
  }
}

final widgetBridgeProvider = Provider<WidgetBridge>((ref) => HomeWidgetBridge());
