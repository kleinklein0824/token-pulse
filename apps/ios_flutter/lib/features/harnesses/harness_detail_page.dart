import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/devices.dart';
import '../../data/models/harness_overview.dart';
import '../../data/models/model_vendors.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/charts/trend_line_chart.dart';
import '../../widgets/charts/vendor_stack_chart.dart';
import '../../widgets/detail_header.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/gauge_ring.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/pulse_trace.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';
import 'harness_detail_rows.dart';

/// Detail page `/harnesses/:id`: pulse hero + instrument table for one harness,
/// its model / vendor distribution and a cross-vendor comparison for the
/// selected model.
class HarnessDetailPage extends ConsumerStatefulWidget {
  const HarnessDetailPage({super.key, required this.harnessId});

  final String harnessId;

  @override
  ConsumerState<HarnessDetailPage> createState() => _HarnessDetailPageState();
}

class _HarnessDetailPageState extends ConsumerState<HarnessDetailPage> {
  String? _selectedModel;

  Future<void> _refresh() async {
    ref.invalidate(harnessSummaryProvider);
    ref.invalidate(harnessOverviewProvider);
    ref.invalidate(modelVendorsProvider);
    ref.invalidate(devicesProvider);
    final range = ref.read(rangeProvider);
    await Future.wait<void>(<Future<void>>[
      _ignore(ref.read(harnessSummaryProvider(HarnessSummaryQuery(harnessId: widget.harnessId, range: range)).future)),
      _ignore(ref.read(harnessOverviewProvider.future)),
    ]);
  }

  Future<void> _ignore(Future<Object?> future) async {
    try {
      await future;
    } catch (_) {
      // Errors are rendered by SnapshotView.
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final summaryQuery = HarnessSummaryQuery(harnessId: widget.harnessId, range: range);
    final summaryAsync = ref.watch(harnessSummaryProvider(summaryQuery));
    final overviewAsync = ref.watch(harnessOverviewProvider);
    final devicesAsync = ref.watch(devicesProvider);

    HarnessOverviewItem? harnessItem;
    final overviewData = overviewAsync.value?.data;
    if (overviewData != null) {
      for (final item in overviewData.harnesses) {
        if (item.harnessId == widget.harnessId) {
          harnessItem = item;
          break;
        }
      }
    }
    final models = harnessItem?.models ?? const <HarnessModelSummary>[];
    final vendors = harnessItem?.vendors ?? const <HarnessVendorSummary>[];
    String? selectedModel = _selectedModel;
    if (selectedModel == null || !models.any((model) => model.canonicalModel == selectedModel)) {
      selectedModel = models.isEmpty ? null : models.first.canonicalModel;
    }
    final ModelVendorsQuery? vendorsQuery = selectedModel == null ? null : ModelVendorsQuery(canonicalModel: selectedModel, range: range, harness: widget.harnessId);
    final vendorsAsync = vendorsQuery == null ? null : ref.watch(modelVendorsProvider(vendorsQuery));

    String? deviceName;
    final deviceList = devicesAsync.value?.data.devices ?? const <DeviceInfo>[];
    final onlineDevices = <String>[];
    for (final device in deviceList) {
      if (device.online && (device.enabledHarnesses.contains(widget.harnessId) || device.harnesses.contains(widget.harnessId))) {
        onlineDevices.add(device.deviceName.isEmpty ? device.deviceId : device.deviceName);
      }
    }
    if (onlineDevices.isNotEmpty) deviceName = onlineDevices.join('、');

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              key: const ValueKey<String>('harness-detail-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: <Widget>[
                DetailHeader(
                  title: harnessDisplayName(widget.harnessId),
                  titleLeading: BrandLogo.harness(widget.harnessId, size: 36),
                  subtitle: deviceName == null ? 'Harness 详情 · ${rangeLabel(range)}' : '在线设备：$deviceName',
                  below: const RangeSelector(),
                  fallbackLocation: '/harnesses',
                ),
                const SizedBox(height: 14),
                SnapshotView<SummaryResponse>(
                  value: summaryAsync,
                  onRetry: _refresh,
                  skeleton: const SkeletonList(count: 3, height: 120),
                  builder: (context, result) => _SummaryBlock(result: result, range: range),
                ),
                const SizedBox(height: 18),
                const SectionHeader(title: '模型分布', subtitle: '点击模型查看该 Harness 内的跨厂商对比'),
                if (harnessItem == null && overviewAsync.isLoading)
                  const SkeletonList(count: 1, height: 120)
                else if (harnessItem == null && overviewAsync.hasError)
                  ErrorState(message: asApiException(overviewAsync.error).userMessage, onRetry: _refresh)
                else if (models.isEmpty)
                  GlassCard(
                    padding: const EdgeInsets.all(14),
                    child: Text('该 Harness 在所选范围内没有模型分布数据', style: TextStyle(fontSize: 12.5, color: palette.onMuted)),
                  )
                else
                  GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(
                      children: <Widget>[
                        for (var i = 0; i < models.length; i++) ...<Widget>[
                          if (i > 0) Divider(height: 1, thickness: 0.8, color: palette.hairline),
                          HarnessModelRow(
                            model: models[i],
                            selected: models[i].canonicalModel == selectedModel,
                            onTap: () => setState(() => _selectedModel = models[i].canonicalModel),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                const SectionHeader(title: '厂商分布', subtitle: '该 Harness 在各 provider_vendor 上的消耗'),
                if (vendors.isEmpty)
                  GlassCard(
                    padding: const EdgeInsets.all(14),
                    child: Text('该 Harness 在所选范围内没有厂商分布数据', style: TextStyle(fontSize: 12.5, color: palette.onMuted)),
                  )
                else
                  GlassCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    child: Column(
                      children: <Widget>[
                        for (var i = 0; i < vendors.length; i++) ...<Widget>[
                          if (i > 0) Divider(height: 1, thickness: 0.8, color: palette.hairline),
                          HarnessVendorRow(vendor: vendors[i]),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                SectionHeader(
                  title: '跨厂商对比',
                  subtitle: selectedModel == null ? '选择模型后展示 /matrix/model-vendors 数据' : '$selectedModel · 仅统计本 Harness 内调用',
                ),
                if (vendorsAsync == null)
                  GlassCard(
                    padding: const EdgeInsets.all(14),
                    child: Text('暂无可对比的模型', style: TextStyle(fontSize: 12.5, color: palette.onMuted)),
                  )
                else
                  SnapshotView<ModelVendorsResponse>(
                    value: vendorsAsync,
                    onRetry: _refresh,
                    skeleton: const SkeletonCard(height: 220),
                    builder: (context, result) {
                      final data = result.data;
                      if (data.vendors.isEmpty) {
                        return GlassCard(
                          padding: const EdgeInsets.all(14),
                          child: Text('该模型在本 Harness 内暂无可对比的厂商数据', style: TextStyle(fontSize: 12.5, color: palette.onMuted)),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
                          GlassCard(
                            key: const ValueKey<String>('harness-detail-vendor-chart'),
                            child: VendorStackChart(vendors: data.vendors, height: 190),
                          ),
                          const SizedBox(height: 10),
                          GlassCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                            child: Column(
                              children: <Widget>[
                                for (var i = 0; i < data.vendors.length; i++) ...<Widget>[
                                  if (i > 0) Divider(height: 1, thickness: 0.8, color: palette.hairline),
                                  HarnessCrossVendorRow(vendor: data.vendors[i]),
                                ],
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryBlock extends StatelessWidget {
  const _SummaryBlock({required this.result, required this.range});

  final RepositoryResult<SummaryResponse> result;
  final String range;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final summary = result.data;
    final totals = summary.totals;
    final isToday = range == 'today';
    final points = isToday ? summary.trend.hourly : summary.trend.daily;
    final promptSide = totals.promptSideTokens;
    final hitRate = totals.cacheHitRate ?? (promptSide > 0 ? totals.cacheReadTokens / promptSide : null);
    final heroGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[
        Color.alphaBlend(palette.accent.withValues(alpha: isDark ? 0.22 : 0.11), palette.heroFill),
        Color.alphaBlend(palette.accentBright.withValues(alpha: isDark ? 0.06 : 0.04), palette.heroFill),
        palette.heroFill,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
        GlassCard(
          key: const ValueKey<String>('harness-detail-hero'),
          tier: GlassTier.hero,
          borderRadius: 26,
          padding: const EdgeInsets.fromLTRB(18, 15, 18, 14),
          gradient: heroGradient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(rangeLabel(range), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.onMuted)),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: TabularNumber(
                        formatCompact(totals.totalTokens),
                        key: const ValueKey<String>('harness-detail-tokens'),
                        style: TextStyle(fontSize: 36, fontWeight: FontWeight.w800, letterSpacing: -0.9, height: 1.04, color: palette.ink),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: TabularNumber(formatUsd(totals.estimatedCostUsd), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: palette.accent, letterSpacing: -0.5)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              PulseTrace(
                key: const ValueKey<String>('harness-detail-pulse'),
                values: <double>[for (final point in points) point.totalTokens.toDouble()],
                height: 54,
                strokeWidth: 1.6,
                semanticsLabel: 'Token 趋势脉冲',
              ),
              const SizedBox(height: 6),
              TabularNumber('${formatInt(totals.totalTokens)} tokens · ${formatInt(totals.eventCount)} 次调用', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          key: const ValueKey<String>('harness-detail-metrics'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          child: Column(
            children: <Widget>[
              _MetricRow(label: '总 Token', value: formatCompact(totals.totalTokens)),
              _MetricRow(label: '等效成本', value: formatUsd(totals.estimatedCostUsd), accent: true),
              _MetricRow(label: '调用事件', value: formatInt(totals.eventCount)),
              _MetricRow(label: 'Cache 命中率', value: formatPercent(totals.cacheHitRate), last: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          key: const ValueKey<String>('harness-detail-trend'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SectionHeader(
                title: isToday ? '24 小时趋势' : '每日趋势',
                subtitle: isToday ? '每小时 Token 总量' : '每日 Token 总量 · ${rangeLabel(range)}',
                padding: EdgeInsets.zero,
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 180,
                child: TrendLineChart(
                  points: points,
                  labelBuilder: isToday ? formatHourKey : formatDayKey,
                  tooltipTitleBuilder: isToday
                      ? (key) {
                          final day = key.length >= 10 ? key.substring(5, 10) : key;
                          return '$day ${formatHourKey(key)}';
                        }
                      : (key) => key,
                  height: 180,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          key: const ValueKey<String>('harness-detail-cache'),
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Row(
            children: <Widget>[
              GaugeRing(
                value: hitRate,
                size: 104,
                label: '命中率',
                semanticsLabel: 'Cache 命中率 ${formatPercent(totals.cacheHitRate, decimals: 1)}',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('缓存表现', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.ink)),
                    const SizedBox(height: 6),
                    _KeyValue(label: 'Cache 读取', value: formatCompact(totals.cacheReadTokens)),
                    const SizedBox(height: 4),
                    _KeyValue(label: '新鲜输入', value: formatCompact(totals.inputTokens)),
                    const SizedBox(height: 4),
                    _KeyValue(label: 'Cache 写入', value: formatCompact(totals.cacheWriteTokens)),
                    const SizedBox(height: 4),
                    _KeyValue(label: '输出', value: formatCompact(totals.outputTokens)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.label, required this.value, this.accent = false, this.last = false});

  final String label;
  final String value;
  final bool accent;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: palette.hairline, width: 0.8)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: palette.onMuted))),
          TabularNumber(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: accent ? palette.accent : palette.ink)),
        ],
      ),
    );
  }
}

class _KeyValue extends StatelessWidget {
  const _KeyValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(child: Text(label, style: TextStyle(fontSize: 11.5, color: context.palette.onMuted))),
        TabularNumber(value, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: context.palette.ink)),
      ],
    );
  }
}
