import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/common.dart';
import '../tabular_number.dart';

/// Rounds [value] up to a friendly axis maximum (1/2/5 × 10^n).
double niceAxisMax(int value) {
  if (value <= 0) return 4;
  final magnitude = math.pow(10, (math.log(value) / math.ln10).floor()).toDouble();
  final normalized = value / magnitude;
  final double nice;
  if (normalized <= 1) {
    nice = 1;
  } else if (normalized <= 2) {
    nice = 2;
  } else if (normalized <= 5) {
    nice = 5;
  } else {
    nice = 10;
  }
  return nice * magnitude;
}

/// Line chart for the 24h hourly trend or the daily trend. [labelBuilder]
/// turns a bucket key (`YYYY-MM-DDTHH` or `YYYY-MM-DD`) into an axis label.
class TrendLineChart extends StatelessWidget {
  const TrendLineChart({super.key, required this.points, required this.labelBuilder, this.height = 180, this.tooltipTitleBuilder});

  final List<TrendPoint> points;
  final String Function(String key) labelBuilder;
  final String Function(String key)? tooltipTitleBuilder;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    if (points.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(child: Text('暂无趋势数据', style: context.texts.bodySmall?.copyWith(color: palette.onMuted))),
      );
    }
    final maxTokens = points.fold<int>(0, (previous, point) => math.max(previous, point.totalTokens));
    final maxY = niceAxisMax(maxTokens);
    final interval = maxY / 3;
    final spots = <FlSpot>[
      for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].totalTokens.toDouble()),
    ];
    final labelStep = math.max(1, (points.length / 6).ceil());
    final axisStyle = TextStyle(fontSize: 10, color: palette.onMuted);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: (points.length - 1).toDouble(),
          minY: 0,
          maxY: maxY,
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
                  return SideTitleWidget(
                    meta: meta,
                    space: 4,
                    child: TabularNumber(formatCompact(value), style: axisStyle),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: 1,
                getTitlesWidget: (value, meta) {
                  final index = value.round();
                  if (index < 0 || index >= points.length) return const SizedBox.shrink();
                  if (index % labelStep != 0 && index != points.length - 1) return const SizedBox.shrink();
                  return SideTitleWidget(
                    meta: meta,
                    space: 6,
                    child: Text(labelBuilder(points[index].key), style: axisStyle),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            enabled: true,
            touchTooltipData: LineTouchTooltipData(
              tooltipBorderRadius: BorderRadius.circular(10),
              fitInsideHorizontally: true,
              fitInsideVertically: true,
              maxContentWidth: 150,
              getTooltipColor: (spot) => palette.tooltipBackground,
              getTooltipItems: (touchedSpots) => <LineTooltipItem>[
                for (final spot in touchedSpots)
                  () {
                    final index = spot.x.round().clamp(0, points.length - 1);
                    final point = points[index];
                    final title = tooltipTitleBuilder?.call(point.key) ?? labelBuilder(point.key);
                    return LineTooltipItem('$title\n${formatInt(point.totalTokens)} tokens\n${formatUsd(point.estimatedCostUsd)}', const TextStyle(color: Colors.white, fontSize: 11, height: 1.35));
                  }(),
              ],
            ),
          ),
          lineBarsData: <LineChartBarData>[
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.25,
              preventCurveOverShooting: true,
              color: palette.accent,
              barWidth: 2.6,
              isStrokeCapRound: true,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[palette.accent.withValues(alpha: 0.30), palette.accent.withValues(alpha: 0.0)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
