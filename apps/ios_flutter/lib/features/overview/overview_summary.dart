import 'package:flutter/material.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/common.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../widgets/gauge_ring.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/pulse_trace.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';
import '../budget/budget_widgets.dart';
import 'overview_metrics_panel.dart';

/// Hero + instrument cluster of the Overview tab: today's pulse (tokens,
/// animated PulseTrace, equivalent cost / events / priced events), the cache
/// hit gauge, input:output ratio, unclassified note and token composition.
/// Purely presentational: the page owns fetching, staleness and SSE state.
class OverviewSummarySections extends StatelessWidget {
  const OverviewSummarySections({
    super.key,
    required this.result,
    required this.live,
  });

  final RepositoryResult<SummaryResponse> result;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final summary = result.data;
    final totals = summary.totals;
    final hourly = summary.trend.hourly;
    final promptSide = totals.promptSideTokens;
    final hitRate =
        totals.cacheHitRate ??
        (promptSide > 0 ? totals.cacheReadTokens / promptSide : null);
    final heroGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[
        Color.alphaBlend(
          palette.accent.withValues(alpha: isDark ? 0.22 : 0.11),
          palette.heroFill,
        ),
        Color.alphaBlend(
          palette.accentBright.withValues(alpha: isDark ? 0.06 : 0.04),
          palette.heroFill,
        ),
        palette.heroFill,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        GlassCard(
          key: const ValueKey<String>('overview-hero'),
          tier: GlassTier.hero,
          borderRadius: 26,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          gradient: heroGradient,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text(
                    '今日 Token',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.onMuted,
                      letterSpacing: 0.1,
                    ),
                  ),
                  const Spacer(),
                  InfoChip(
                    label: result.stale ? '缓存快照' : '刚刚更新',
                    color: result.stale ? palette.warning : palette.success,
                    icon: result.stale
                        ? Icons.cloud_off_rounded
                        : Icons.sync_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: TabularNumber(
                        formatCompact(totals.totalTokens),
                        key: const ValueKey<String>('overview-today-tokens'),
                        semanticsLabel:
                            '今日 Token 总量 ${formatInt(totals.totalTokens)} tokens',
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1.0,
                          height: 1.02,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Text(
                      'tokens',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: palette.onMuted,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              PulseTrace(
                key: const ValueKey<String>('overview-pulse-trace'),
                values: <double>[
                  for (final point in hourly) point.totalTokens.toDouble(),
                ],
                height: 86,
                animate: true,
                live: live,
                strokeWidth: 1.9,
                semanticsLabel: '今日 Token 脉冲趋势，${hourly.length} 个时段',
              ),
              const SizedBox(height: 8),
              Divider(height: 1, thickness: 0.8, color: palette.hairline),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '等效成本',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: palette.onMuted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: TabularNumber(
                            formatUsd(totals.estimatedCostUsd),
                            key: const ValueKey<String>('overview-today-cost'),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: palette.accent,
                              letterSpacing: -0.5,
                              height: 1.15,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const _VDivider(),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '调用事件',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: palette.onMuted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: TabularNumber(
                            formatInt(totals.eventCount),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              height: 1.15,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const _VDivider(),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '覆盖定价事件',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: palette.onMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: TabularNumber(
                            formatInt(totals.pricedEventCount),
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              height: 1.15,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const BudgetHeroStrip(),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final cacheCard = _CacheGaugeCard(totals: totals, hitRate: hitRate);
            final ratioColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _RatioCard(totals: totals),
                if (totals.unclassifiedTokens > 0) ...<Widget>[
                  const SizedBox(height: 10),
                  _UnclassifiedNote(tokens: totals.unclassifiedTokens),
                ],
              ],
            );
            if (constraints.maxWidth < 340) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  cacheCard,
                  const SizedBox(height: 10),
                  ratioColumn,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(flex: 5, child: cacheCard),
                const SizedBox(width: 10),
                Expanded(flex: 4, child: ratioColumn),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        _CompositionCard(totals: totals),
        const SizedBox(height: 12),
        OverviewMetricQuartetCard(totals: totals),
      ],
    );
  }
}

class _VDivider extends StatelessWidget {
  const _VDivider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 32,
    margin: const EdgeInsets.symmetric(horizontal: 10),
    color: context.palette.hairline,
  );
}

class _CacheGaugeCard extends StatelessWidget {
  const _CacheGaugeCard({required this.totals, required this.hitRate});

  final Aggregates totals;
  final double? hitRate;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      key: const ValueKey<String>('overview-cache'),
      padding: const EdgeInsets.fromLTRB(12, 13, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Text(
            'Cache 命中率',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.ink,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '复用 Token / 总 Token',
            style: TextStyle(
              fontSize: 10.5,
              color: palette.onMuted,
              height: 1.25,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          GaugeRing(
            value: hitRate,
            size: 108,
            label: '命中率',
            semanticsLabel: 'Cache 命中率 ${formatPercent(hitRate, decimals: 0)}',
          ),
          const SizedBox(height: 10),
          _CacheLegendRow(
            color: palette.chartSeries[2],
            label: 'Cache 读取',
            value: formatCompact(totals.cacheReadTokens),
          ),
          const SizedBox(height: 7),
          _CacheLegendRow(
            color: palette.chartSeries[0],
            label: '新鲜输入',
            value: formatCompact(totals.inputTokens),
          ),
          const SizedBox(height: 7),
          _CacheLegendRow(
            color: palette.chartSeries[3],
            label: 'Cache 写入',
            value: formatCompact(totals.cacheWriteTokens),
          ),
        ],
      ),
    );
  }
}

class _CacheLegendRow extends StatelessWidget {
  const _CacheLegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: <Widget>[
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2.5),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: palette.onMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 4),
        TabularNumber(
          value,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: palette.ink,
          ),
        ),
      ],
    );
  }
}

class _RatioCard extends StatelessWidget {
  const _RatioCard({required this.totals});

  final Aggregates totals;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final input = totals.inputTokens;
    final output = totals.outputTokens;
    final sum = input + output;
    final ratio = totals.inputOutputRatio;
    final inputShare = sum > 0 ? input / sum : 0.0;
    final outputShare = sum > 0 ? output / sum : 0.0;
    return GlassCard(
      key: const ValueKey<String>('overview-ratio'),
      padding: const EdgeInsets.fromLTRB(12, 13, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '输入 : 输出',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.ink,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '新鲜输入与输出 Token',
            style: TextStyle(
              fontSize: 10.5,
              color: palette.onMuted,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: TabularNumber(
                    formatCompact(input),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: palette.chartSeries[0],
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                ':',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.onMuted,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: TabularNumber(
                    formatCompact(output),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: palette.chartSeries[1],
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          StackedShareBar(
            height: 8,
            radius: 4,
            segments: <ShareSegment>[
              ShareSegment(
                label: '输入',
                value: input.toDouble(),
                color: palette.chartSeries[0],
              ),
              ShareSegment(
                label: '输出',
                value: output.toDouble(),
                color: palette.chartSeries[1],
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '输入 ${sum > 0 ? formatPercent(inputShare, decimals: 0) : '—'}',
                    maxLines: 1,
                    style: TextStyle(fontSize: 10.5, color: palette.onMuted),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '输出 ${sum > 0 ? formatPercent(outputShare, decimals: 0) : '—'}',
                    maxLines: 1,
                    style: TextStyle(fontSize: 10.5, color: palette.onMuted),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '输入 / 输出 = ${ratio == null ? '—' : ratio.toStringAsFixed(2)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: palette.onMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _UnclassifiedNote extends StatelessWidget {
  const _UnclassifiedNote({required this.tokens});

  final int tokens;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      key: const ValueKey<String>('overview-unclassified'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: palette.accentSecondary.withValues(
          alpha: context.isDark ? 0.10 : 0.07,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: palette.accentSecondary.withValues(alpha: 0.38),
          width: 0.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.info_outline_rounded,
              size: 14,
              color: palette.accentSecondary,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '未分类 Token',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: palette.accentSecondary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${formatInt(tokens)} tokens 未归类到模型',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: palette.onMuted,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompositionCard extends StatelessWidget {
  const _CompositionCard({required this.totals});

  final Aggregates totals;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final total = totals.totalTokens;
    final items = <({String label, int value, Color color})>[
      (label: '输入', value: totals.inputTokens, color: palette.chartSeries[0]),
      (label: '输出', value: totals.outputTokens, color: palette.chartSeries[1]),
      (
        label: 'Cache 读',
        value: totals.cacheReadTokens,
        color: palette.chartSeries[2],
      ),
      (
        label: 'Cache 写',
        value: totals.cacheWriteTokens,
        color: palette.chartSeries[3],
      ),
    ];
    return GlassCard(
      key: const ValueKey<String>('overview-composition'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Token 构成',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: palette.ink,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '输入 / 输出 / Cache 读写占总量的比例',
            style: TextStyle(fontSize: 10.5, color: palette.onMuted),
          ),
          const SizedBox(height: 10),
          StackedShareBar(
            height: 10,
            radius: 5,
            segments: <ShareSegment>[
              for (final item in items)
                ShareSegment(
                  label: item.label,
                  value: item.value.toDouble(),
                  color: item.color,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 7,
            children: <Widget>[
              for (final item in items)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: item.color,
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: palette.onMuted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 4),
                    TabularNumber(
                      total > 0
                          ? formatPercent(item.value / total, decimals: 0)
                          : '—',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
