import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/charts/trend_line_chart.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';

/// Trend chart card with the glass range switch (today = hourly, 7d/30d =
/// daily). Keeps the last good chart while a new range loads.
class OverviewTrendCard extends ConsumerWidget {
  const OverviewTrendCard({super.key, required this.todayAsync});

  final AsyncValue<RepositoryResult<SummaryResponse>> todayAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final isToday = range == AppConstants.defaultRange;
    final AsyncValue<RepositoryResult<SummaryResponse>> value = isToday ? todayAsync : ref.watch(summaryRangeProvider(range));
    // The hero already renders the error state for today's summary; avoid a
    // second identical "加载失败" block further down the page.
    if (value.hasError && !value.hasValue) return const SizedBox.shrink();
    return GlassCard(
      key: const ValueKey<String>('overview-trend'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(isToday ? '24 小时消耗' : '消耗趋势', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.3, height: 1.2)),
                    const SizedBox(height: 3),
                    Text(isToday ? '每小时 Token 总量 · 本地时区' : '每日 Token 总量 · ${rangeLabel(range)}', style: TextStyle(fontSize: 12, color: palette.onMuted, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const RangeSelector(),
            ],
          ),
          const SizedBox(height: 12),
          SnapshotView<SummaryResponse>(
            value: value,
            skeleton: const SkeletonCard(height: 228),
            onRetry: () async {
              ref.invalidate(todaySummaryProvider);
              if (!isToday) ref.invalidate(summaryRangeProvider(range));
            },
            builder: (context, result) {
              final points = isToday ? result.data.trend.hourly : result.data.trend.daily;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  InfoChip(label: '${points.length} 个时段', color: palette.accentSecondary),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 190,
                    child: TrendLineChart(
                      points: points,
                      labelBuilder: isToday ? formatHourKey : formatDayKey,
                      tooltipTitleBuilder: (key) {
                        if (!isToday) return formatDayKey(key);
                        final day = key.length >= 10 ? key.substring(5, 10) : key;
                        return '$day ${formatHourKey(key)}';
                      },
                      height: 190,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
