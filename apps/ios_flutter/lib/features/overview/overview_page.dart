import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/devices.dart';
import '../../data/models/harness_overview.dart';
import '../../data/models/heatmap.dart';
import '../../data/models/model_overview.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../providers/core_providers.dart';
import '../../providers/data_providers.dart';
import '../../providers/live_stream_provider.dart';
import '../../providers/ui_state_providers.dart';
import '../../services/widget_bridge.dart';
import '../../widgets/charts/heatmap_calendar.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/section_header.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/status_pill.dart';
import '../../widgets/tabular_number.dart';
import '../../widgets/theme_button.dart';
import 'overview_summary.dart';
import 'overview_cache_rate_card.dart';
import 'overview_top_models_card.dart';
import 'overview_trend_card.dart';

/// Tab 1 — the "today pulse" dashboard: hero with the signature PulseTrace,
/// instrument gauges (cache hit dial, input:output ratio, unclassified note),
/// trend chart with range switch, token composition, active harness pills and
/// the yearly activity heatmap. Refreshes itself from the SSE live stream.
class OverviewPage extends ConsumerStatefulWidget {
  const OverviewPage({super.key});

  @override
  ConsumerState<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends ConsumerState<OverviewPage> {
  String? _lastWidgetSignature;

  Future<void> _refresh() async {
    final range = ref.read(rangeProvider);
    ref.invalidate(todaySummaryProvider);
    ref.invalidate(summaryRangeProvider);
    ref.invalidate(harnessOverviewProvider);
    ref.invalidate(modelOverviewProvider);
    ref.invalidate(todayHeatmapProvider);
    ref.invalidate(devicesProvider);
    await Future.wait<void>(<Future<void>>[
      _ignore(ref.read(todaySummaryProvider.future)),
      _ignore(ref.read(harnessOverviewProvider.future)),
      _ignore(ref.read(modelOverviewProvider.future)),
      _ignore(ref.read(todayHeatmapProvider.future)),
      _ignore(ref.read(devicesProvider.future)),
      if (range != AppConstants.defaultRange) _ignore(ref.read(summaryRangeProvider(range).future)),
    ]);
  }

  Future<void> _ignore(Future<Object?> future) async {
    try {
      await future;
    } catch (_) {
      // Errors surface through the AsyncValue and the section error views.
    }
  }

  void _syncWidget(RepositoryResult<SummaryResponse> summaryResult) {
    // Derive directly from the latest overview payload instead of provider
    // caches: a listener can fire before dependent providers are recomputed.
    final overview = ref.read(harnessOverviewProvider).value?.data;
    final modelOverview = ref.read(modelOverviewProvider).value?.data;
    final snapshot = buildWidgetSnapshot(
      summary: summaryResult.data,
      harnesses: rankHarnessesFromOverview(overview),
      models: aggregateModelsFromModelOverview(modelOverview),
      fetchedAt: summaryResult.fetchedAt,
    );
    final signature = '${snapshot.todayTokens}|${snapshot.todayCostUsd}|${snapshot.todayCacheHitRate}|${snapshot.topHarnessId}|${snapshot.topHarnessTokens}|${snapshot.topModelName}|${snapshot.topModelTokens}';
    if (signature == _lastWidgetSignature) return;
    _lastWidgetSignature = signature;
    unawaited(ref.read(widgetBridgeProvider).sync(snapshot));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final summaryAsync = ref.watch(todaySummaryProvider);
    final overviewAsync = ref.watch(harnessOverviewProvider);
    final modelOverviewAsync = ref.watch(modelOverviewProvider);
    final heatmapAsync = ref.watch(todayHeatmapProvider);
    final devicesAsync = ref.watch(devicesProvider);
    final ranked = ref.watch(rankedHarnessesProvider);
    final liveConnected = ref.watch(liveRefreshProvider).connected;

    ref.listen<AsyncValue<RepositoryResult<SummaryResponse>>>(todaySummaryProvider, (previous, next) {
      final result = next.value;
      if (result != null && !result.stale) _syncWidget(result);
    });
    ref.listen<AsyncValue<RepositoryResult<HarnessOverviewResponse>>>(harnessOverviewProvider, (previous, next) {
      final result = next.value;
      if (result == null || result.stale) return;
      final summary = ref.read(todaySummaryProvider).value;
      if (summary != null && !summary.stale) _syncWidget(summary);
    });
    ref.listen<AsyncValue<RepositoryResult<ModelOverviewResponse>>>(modelOverviewProvider, (previous, next) {
      final result = next.value;
      if (result == null || result.stale) return;
      final summary = ref.read(todaySummaryProvider).value;
      final overview = ref.read(harnessOverviewProvider).value;
      if (summary != null && !summary.stale && overview != null && !overview.stale) _syncWidget(summary);
    });

    DateTime? staleAt;
    void consider<T>(AsyncValue<RepositoryResult<T>> value) {
      final result = value.value;
      if (result != null && result.stale) {
        if (staleAt == null || result.fetchedAt.isAfter(staleAt!)) staleAt = result.fetchedAt;
      }
    }

    consider<SummaryResponse>(summaryAsync);
    consider<HarnessOverviewResponse>(overviewAsync);
    consider<ModelOverviewResponse>(modelOverviewAsync);
    consider<HeatmapResponse>(heatmapAsync);

    final onlineHarnessIds = <String>{};
    final devices = devicesAsync.value?.data.devices ?? const <DeviceInfo>[];
    for (final device in devices) {
      if (!device.online) continue;
      onlineHarnessIds.addAll(device.enabledHarnesses);
      onlineHarnessIds.addAll(device.harnesses);
    }
    final pills = <_HarnessPillData>[];
    final seen = <String>{};
    for (final item in ranked) {
      if (!seen.add(item.harnessId)) continue;
      pills.add(_HarnessPillData(id: item.harnessId, tokens: item.totalTokens, online: onlineHarnessIds.contains(item.harnessId)));
    }
    for (final id in onlineHarnessIds) {
      if (seen.add(id)) pills.add(_HarnessPillData(id: id, tokens: 0, online: true));
    }

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          key: const ValueKey<String>('overview-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 112),
          children: <Widget>[
            const _OverviewHeader(),
            const SizedBox(height: 14),
            if (staleAt != null) OfflineBanner(lastSyncedAt: staleAt),
            SnapshotView<SummaryResponse>(
              value: summaryAsync,
              onRetry: _refresh,
              skeleton: const SkeletonCard(height: 300),
              builder: (context, result) => OverviewSummarySections(result: result, live: liveConnected),
            ),
            const SizedBox(height: 14),
            OverviewTrendCard(todayAsync: summaryAsync),
            const SizedBox(height: 14),
            OverviewCacheHitRateCard(todayAsync: summaryAsync),
            const SizedBox(height: 14),
            const OverviewTopModelsCard(),
            const SizedBox(height: 18),
            const SectionHeader(title: '活跃 Harness', subtitle: '设备上报状态与今日消耗概览'),
            if (pills.isEmpty)
              GlassCard(
                tier: GlassTier.inset,
                borderRadius: 16,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Text('暂无活跃 Harness 数据', style: TextStyle(fontSize: 12.5, color: palette.onMuted)),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[for (final pill in pills.take(16)) _HarnessPill(data: pill)],
              ),
            const SizedBox(height: 20),
            const SectionHeader(title: '年度活跃热力图', subtitle: '按日 Token 消耗，点击格子查看明细'),
            SnapshotView<HeatmapResponse>(
              value: heatmapAsync,
              onRetry: _refresh,
              skeleton: const SkeletonCard(height: 190),
              builder: (context, result) => GlassCard(
                key: const ValueKey<String>('overview-heatmap'),
                child: HeatmapCalendar(data: result.data),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewHeader extends ConsumerWidget {
  const _OverviewHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final live = ref.watch(liveRefreshProvider);
    final config = ref.watch(configProvider).value;
    final configured = config != null && config.isConfigured;
    final Color color;
    final String label;
    if (live.connected) {
      color = palette.success;
      label = '实时';
    } else if (live.message != null) {
      color = palette.warning;
      label = '重连中';
    } else {
      color = palette.muted;
      label = '实时未连接';
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('概览', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.7, color: palette.ink, height: 1.1)),
              const SizedBox(height: 3),
              Text('今日用量总览 · 实时监测', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
            ],
          ),
        ),
        if (configured)
          StatusPill(
            key: const ValueKey<String>('overview-live-status'),
            label: label,
            color: color,
            breathe: live.connected,
            tooltip: live.message ?? (live.connected ? 'SSE /stream/live 已连接' : 'SSE 尚未收到事件'),
          ),
        if (configured) const SizedBox(width: 8),
        const ThemeButton(key: ValueKey<String>('theme-button-overview')),
      ],
    );
  }
}


class _HarnessPillData {
  const _HarnessPillData({required this.id, required this.tokens, required this.online});

  final String id;
  final int tokens;
  final bool online;
}

class _HarnessPill extends StatelessWidget {
  const _HarnessPill({required this.data});

  final _HarnessPillData data;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dotColor = data.online ? palette.success : palette.muted;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 230),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => context.push('/harnesses/${Uri.encodeComponent(data.id)}'),
          child: Container(
            key: ValueKey<String>('overview-harness-pill-${data.id}'),
            padding: const EdgeInsets.fromLTRB(9, 7, 11, 7),
            decoration: BoxDecoration(
              color: palette.glassFill,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: palette.glassBorder, width: 0.9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                PulseDot(color: dotColor, size: 6.5),
                const SizedBox(width: 2),
                Flexible(child: Text(harnessDisplayName(data.id), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.ink, height: 1.2))),
                if (data.tokens > 0) ...<Widget>[
                  const SizedBox(width: 6),
                  TabularNumber(formatCompact(data.tokens), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: palette.accent, height: 1.2)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
