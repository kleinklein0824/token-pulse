import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/common.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/charts/cache_hit_bars.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';

/// VibeBar-style per-hour (today) or per-day Cache hit-rate bar panel.
/// Reuses the already-fetched summary provider; never introduces an extra
/// request for the default range and hides itself when summary is missing.
class OverviewCacheHitRateCard extends ConsumerStatefulWidget {
  const OverviewCacheHitRateCard({super.key, required this.todayAsync});

  final AsyncValue<RepositoryResult<SummaryResponse>> todayAsync;

  @override
  ConsumerState<OverviewCacheHitRateCard> createState() => _OverviewCacheHitRateCardState();
}

class _OverviewCacheHitRateCardState extends ConsumerState<OverviewCacheHitRateCard> {
  String? _selectedKey;

  double? _rateOf(TrendPoint point) {
    final denom = point.inputTokens + point.cacheReadTokens + point.cacheWriteTokens;
    if (denom <= 0) return null;
    return point.cacheReadTokens / denom;
  }

  String _hourFullLabel(String key) {
    if (key.length >= 10) return '${key.substring(0, 10)} ${formatHourKey(key)}';
    return formatHourKey(key);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final isToday = range == AppConstants.defaultRange;
    final AsyncValue<RepositoryResult<SummaryResponse>> value =
        isToday ? widget.todayAsync : ref.watch(summaryRangeProvider(range));
    final result = value.value;
    if (result == null) return const SizedBox.shrink();
    final data = result.data;
    final rawPoints = isToday ? data.trend.hourly : data.trend.daily;
    final points = <CacheRateBarPoint>[
      for (final point in rawPoints)
        CacheRateBarPoint(
          key: point.key,
          label: isToday ? formatHourKey(point.key) : formatDayKey(point.key),
          fullLabel: isToday ? _hourFullLabel(point.key) : point.key,
          hitRate: _rateOf(point),
          cacheReadTokens: point.cacheReadTokens,
          inputTokens: point.inputTokens,
          cacheWriteTokens: point.cacheWriteTokens,
          totalTokens: point.totalTokens,
        ),
    ];
    final selected = points.isEmpty
        ? null
        : points.firstWhere((point) => point.key == _selectedKey, orElse: () => points.last);
    final sumRead = points.fold<int>(0, (sum, point) => sum + point.cacheReadTokens);
    final sumPrompt = points.fold<int>(0, (sum, point) => sum + point.promptSideTokens);
    final weightedRate = sumPrompt > 0 ? sumRead / sumPrompt : null;
    final rateLabel = weightedRate == null ? '—' : formatPercent(weightedRate);
    final title = isToday ? '每小时 Cache 命中率' : '每日 Cache 命中率';
    return GlassCard(
      key: const ValueKey<String>('overview-cache-rate-card'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Cache 读取 / 提示侧 Token · ${rangeLabel(range)} · 点击柱状图查看时段明细',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InfoChip(label: '平均 $rateLabel', color: palette.chartSeries[2], icon: Icons.cached_rounded),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            key: const ValueKey<String>('overview-cache-savings'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: palette.insetFill,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.hairline, width: 0.8),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.savings_outlined, size: 13, color: palette.chartSeries[2]),
                const SizedBox(width: 6),
                Text(
                  '缓存已节省',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.2),
                ),
                const SizedBox(width: 6),
                TabularNumber(
                  formatUsd(data.totals.cacheSavingsUsd),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: palette.chartSeries[2], height: 1.2),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '按输入价差估算',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.2),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (points.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  '当前时间范围内还没有可计算的 Cache 命中率数据',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: palette.onMuted, height: 1.4),
                ),
              ),
            )
          else ...<Widget>[
            CacheHitBars(
              points: points,
              selectedKey: selected?.key,
              onSelect: (key) => setState(() => _selectedKey = key),
            ),
            const SizedBox(height: 8),
            _SelectedRateDetail(point: selected),
          ],
        ],
      ),
    );
  }
}

class _SelectedRateDetail extends StatelessWidget {
  const _SelectedRateDetail({required this.point});

  final CacheRateBarPoint? point;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final selected = point;
    return Container(
      key: const ValueKey<String>('cache-rate-selected'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: palette.insetFill,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: palette.hairline, width: 0.8),
      ),
      child: selected == null
          ? Text('—', style: TextStyle(fontSize: 11.5, color: palette.onMuted))
          : Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  selected.fullLabel,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: palette.ink, height: 1.2),
                ),
                Text(
                  '命中率 ${selected.hitRate == null ? '—' : formatPercent(selected.hitRate)}',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: palette.chartSeries[2], height: 1.2),
                ),
                Text(
                  '读取 ${formatCompact(selected.cacheReadTokens)} / 提示侧 ${formatCompact(selected.promptSideTokens)}',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.2),
                ),
              ],
            ),
    );
  }
}
