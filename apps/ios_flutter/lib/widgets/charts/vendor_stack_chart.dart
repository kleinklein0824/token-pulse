import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/model_vendors.dart';
import '../tabular_number.dart';
import 'trend_line_chart.dart' show niceAxisMax;

/// Stacked bar chart comparing vendors of one canonical model. Each bar stacks
/// input / cache read / cache write / output tokens (same color order as the
/// legend in the theme: input, output, cache read, cache write).
class VendorStackChart extends StatelessWidget {
  const VendorStackChart({super.key, required this.vendors, this.height = 220});

  final List<ModelVendorCell> vendors;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (vendors.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(child: Text('暂无可对比的厂商数据', style: context.texts.bodySmall?.copyWith(color: palette.onMuted))),
      );
    }
    final colors = <Color>[palette.chartSeries[0], palette.chartSeries[2], palette.chartSeries[3], palette.chartSeries[1]];
    final totals = <double>[];
    final stackLists = <List<BarChartRodStackItem>>[];
    for (final vendor in vendors) {
      var cursor = 0.0;
      final stack = <BarChartRodStackItem>[];
      void add(num value, Color color) {
        if (value <= 0) return;
        stack.add(BarChartRodStackItem(cursor, cursor + value.toDouble(), color));
        cursor += value.toDouble();
      }

      add(vendor.inputTokens, colors[0]);
      add(vendor.cacheReadTokens, colors[1]);
      add(vendor.cacheWriteTokens, colors[2]);
      add(vendor.outputTokens, colors[3]);
      if (cursor <= 0 && vendor.totalTokens > 0) {
        stack.add(BarChartRodStackItem(0, vendor.totalTokens.toDouble(), palette.accent));
        cursor = vendor.totalTokens.toDouble();
      }
      totals.add(cursor);
      stackLists.add(stack);
    }
    final maxTotal = totals.fold<double>(0, math.max).round();
    final maxY = niceAxisMax(maxTotal);
    final interval = maxY / 3;
    final axisStyle = TextStyle(fontSize: 10, color: palette.onMuted);
    final barWidth = vendors.length <= 2 ? 40.0 : 24.0;
    final groups = <BarChartGroupData>[
      for (var i = 0; i < vendors.length; i++)
        BarChartGroupData(
          x: i,
          barRods: <BarChartRodData>[
            BarChartRodData(
              toY: totals[i],
              rodStackItems: stackLists[i],
              color: palette.accent,
              width: barWidth,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
            ),
          ],
        ),
    ];
    final legend = <Widget>[
      _LegendDot(color: palette.chartSeries[0], label: '输入'),
      _LegendDot(color: palette.chartSeries[1], label: '输出'),
      _LegendDot(color: palette.chartSeries[2], label: 'Cache 读'),
      _LegendDot(color: palette.chartSeries[3], label: 'Cache 写'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(spacing: 12, runSpacing: 4, children: legend),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final chartWidth = math.max(constraints.maxWidth, vendors.length * 86.0);
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: chartWidth,
                height: height,
                child: BarChart(
                  BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: maxY,
                    minY: 0,
                    groupsSpace: 14,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: interval,
                      getDrawingHorizontalLine: (value) => FlLine(color: palette.muted.withValues(alpha: 0.16), strokeWidth: 1),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      show: true,
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 40,
                          interval: interval,
                          getTitlesWidget: (value, meta) {
                            if (value <= 0 || value >= maxY) return const SizedBox.shrink();
                            return SideTitleWidget(meta: meta, space: 4, child: TabularNumber(formatCompact(value), style: axisStyle));
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 34,
                          interval: 1,
                          getTitlesWidget: (value, meta) {
                            final index = value.round();
                            if (index < 0 || index >= vendors.length) return const SizedBox.shrink();
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              child: SizedBox(
                                width: 70,
                                child: Text(
                                  vendors[index].providerVendor,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: axisStyle.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barTouchData: BarTouchData(
                      enabled: true,
                      touchTooltipData: BarTouchTooltipData(
                        tooltipBorderRadius: BorderRadius.circular(10),
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        maxContentWidth: 170,
                        getTooltipColor: (group) => palette.tooltipBackground,
                        getTooltipItem: (group, groupIndex, rod, rodIndex) {
                          final vendor = vendors[group.x];
                          return BarTooltipItem(
                            '${vendor.providerVendor} · ${vendor.providerType.label}\n${formatInt(vendor.totalTokens)} tokens\n${formatUsd(vendor.estimatedCostUsd)}',
                            const TextStyle(color: Colors.white, fontSize: 11, height: 1.35),
                          );
                        },
                      ),
                    ),
                    barGroups: groups,
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(label, style: context.texts.labelSmall?.copyWith(color: context.palette.onMuted)),
      ],
    );
  }
}
