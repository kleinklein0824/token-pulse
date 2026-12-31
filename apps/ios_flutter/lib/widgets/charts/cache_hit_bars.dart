import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';

/// One time-bucket point for the Cache hit-rate bar panel.
class CacheRateBarPoint {
  const CacheRateBarPoint({
    required this.key,
    required this.label,
    required this.fullLabel,
    required this.hitRate,
    required this.cacheReadTokens,
    required this.inputTokens,
    required this.cacheWriteTokens,
    required this.totalTokens,
  });

  final String key;
  final String label;
  final String fullLabel;
  final double? hitRate;
  final int cacheReadTokens;
  final int inputTokens;
  final int cacheWriteTokens;
  final int totalTokens;

  int get promptSideTokens => inputTokens + cacheReadTokens + cacheWriteTokens;
}

/// Compact tappable bar chart for per-hour / per-day Cache hit rates.
class CacheHitBars extends StatelessWidget {
  const CacheHitBars({
    super.key,
    required this.points,
    required this.selectedKey,
    required this.onSelect,
    this.height = 150,
  });

  final List<CacheRateBarPoint> points;
  final String? selectedKey;
  final ValueChanged<String> onSelect;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();
    final count = points.length;
    final step = count <= 8 ? 1 : (count <= 16 ? 2 : (count / 5).ceil());
    final dense = count > 16;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < count; i++)
            Expanded(
              child: _CacheBar(
                point: points[i],
                selected: points[i].key == selectedKey,
                showLabel: i % step == 0 || i == count - 1,
                dense: dense,
                onTap: () => onSelect(points[i].key),
              ),
            ),
        ],
      ),
    );
  }
}

class _CacheBar extends StatelessWidget {
  const _CacheBar({
    required this.point,
    required this.selected,
    required this.showLabel,
    required this.dense,
    required this.onTap,
  });

  final CacheRateBarPoint point;
  final bool selected;
  final bool showLabel;
  final bool dense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final base = palette.chartSeries[2];
    final rate = point.hitRate;
    final normalized = rate?.clamp(0.0, 1.0).toDouble();
    final soft = base.withValues(alpha: isDark ? 0.58 : 0.62);
    final rateText = rate == null ? '—' : formatPercent(rate);
    return Semantics(
      button: true,
      selected: selected,
      label: '${point.fullLabel} Cache 命中率 $rateText，Cache 读取 ${formatInt(point.cacheReadTokens)}，提示侧 ${formatInt(point.promptSideTokens)}',
      child: GestureDetector(
        key: ValueKey<String>('cache-rate-bar-${point.key}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Tooltip(
          message: '${point.fullLabel}\n命中率 $rateText\nCache 读取 ${formatCompact(point.cacheReadTokens)} / 提示侧 ${formatCompact(point.promptSideTokens)}',
          waitDuration: const Duration(milliseconds: 350),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: dense ? 0.5 : 1.5),
            child: Column(
              children: <Widget>[
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final maxHeight = constraints.maxHeight;
                      final width = math.max(2.0, constraints.maxWidth * (dense ? 0.82 : 0.58));
                      final rawHeight = normalized == null ? 0.0 : normalized * maxHeight;
                      final barHeight = normalized == null ? 0.0 : rawHeight.clamp(2.0, maxHeight);
                      return Stack(
                        alignment: Alignment.bottomCenter,
                        children: <Widget>[
                          Positioned.fill(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: SizedBox(
                                width: width,
                                height: maxHeight,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: palette.ink.withValues(alpha: selected ? 0.06 : 0.03),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (normalized != null)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: width,
                                height: barHeight,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: <Color>[
                                      selected ? base : soft,
                                      selected ? base.withValues(alpha: 0.72) : soft.withValues(alpha: 0.45),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(3),
                                  boxShadow: selected
                                      ? <BoxShadow>[
                                          BoxShadow(
                                            color: base.withValues(alpha: isDark ? 0.38 : 0.22),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                            ),
                          if (selected)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: Container(
                                height: 2,
                                decoration: BoxDecoration(color: base, borderRadius: BorderRadius.circular(1)),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 16,
                  child: showLabel
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            point.label,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                              color: selected ? palette.ink : palette.onMuted,
                              height: 1.2,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
