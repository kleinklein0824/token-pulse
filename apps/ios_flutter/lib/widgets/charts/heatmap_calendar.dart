import 'package:flutter/material.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/heatmap.dart';
import '../tabular_number.dart';

/// Maps a day token count to one of five intensity levels (0 = empty).
int heatmapLevelFor(int tokens, int maxTokens) {
  if (tokens <= 0 || maxTokens <= 0) return 0;
  final ratio = tokens / maxTokens;
  if (ratio <= 0.25) return 1;
  if (ratio <= 0.5) return 2;
  if (ratio <= 0.75) return 3;
  return 4;
}

/// GitHub-style yearly contribution grid. Weeks run Monday→Sunday as columns,
/// colors use [AppPalette.heatmapLevels] scaled by `max_tokens`. Tapping a cell
/// selects the day and shows its numbers below the grid (long-press also shows
/// the platform tooltip).
class HeatmapCalendar extends StatefulWidget {
  const HeatmapCalendar({super.key, required this.data, this.cellSize = 12, this.cellGap = 3});

  final HeatmapResponse data;
  final double cellSize;
  final double cellGap;

  @override
  State<HeatmapCalendar> createState() => _HeatmapCalendarState();
}

class _HeatmapCalendarState extends State<HeatmapCalendar> {
  String? _selectedDate;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final data = widget.data;
    final byDate = <String, HeatmapDay>{};
    for (final day in data.days) {
      byDate[day.date] = day;
    }
    final year = data.year;
    final weeks = _buildWeeks(year, byDate);
    final cell = widget.cellSize;
    final gap = widget.cellGap;
    final columnWidth = cell + gap;
    final now = DateTime.now();
    final todayKey = formatDate(now);
    var selected = _selectedDate;
    if (selected == null || !byDate.containsKey(selected)) {
      if (byDate.containsKey(todayKey)) {
        selected = todayKey;
      } else {
        HeatmapDay? best;
        for (final day in data.days) {
          if (best == null || day.totalTokens > best.totalTokens) best = day;
        }
        selected = best?.date;
      }
    }
    final selectedDay = selected == null ? null : byDate[selected];
    final activeDays = data.days.where((day) => day.totalTokens > 0).length;
    final totalTokens = data.days.fold<int>(0, (sum, day) => sum + day.totalTokens);
    final reversedWeeks = weeks.reversed.toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '$year 年 · 累计 ${formatCompact(totalTokens)} tokens · 活跃 $activeDays 天',
                style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontWeight: FontWeight.w600),
              ),
            ),
            _Legend(levels: palette.heatmapLevels),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 18,
              height: 7 * columnWidth,
              child: Column(
                children: <Widget>[
                  for (var row = 0; row < 7; row++) SizedBox(height: columnWidth, child: row == 0 || row == 2 || row == 4 ? Text(<String>['一', '', '三', '', '五', '', ''][row], style: TextStyle(fontSize: 9, color: palette.onMuted, height: 1.2)) : null),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      height: 14,
                      child: Row(
                        children: <Widget>[
                          for (final week in reversedWeeks)
                            SizedBox(
                              width: columnWidth,
                              height: 14,
                              child: week.monthLabel == null
                                  ? null
                                  : OverflowBox(
                                      alignment: Alignment.centerLeft,
                                      maxWidth: 44,
                                      child: Text(week.monthLabel!, style: TextStyle(fontSize: 9.5, color: palette.onMuted, fontWeight: FontWeight.w600)),
                                    ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        for (final week in reversedWeeks)
                          SizedBox(
                            width: columnWidth,
                            child: Column(
                              children: <Widget>[
                                for (final day in week.days)
                                  SizedBox(
                                    width: columnWidth,
                                    height: columnWidth,
                                    child: day == null
                                        ? null
                                        : Align(
                                            alignment: Alignment.centerLeft,
                                            child: Tooltip(
                                              message: _tooltip(day),
                                              waitDuration: const Duration(milliseconds: 250),
                                              child: GestureDetector(
                                                key: ValueKey<String>('heatmap-cell-${day.date}'),
                                                behavior: HitTestBehavior.opaque,
                                                onTap: () => setState(() => _selectedDate = day.date),
                                                child: Container(
                                                  width: cell,
                                                  height: cell,
                                                  decoration: BoxDecoration(
                                                    color: palette.heatmapLevels[heatmapLevelFor(day.totalTokens, data.maxTokens)],
                                                    borderRadius: BorderRadius.circular(2.5),
                                                    border: day.date == selected ? Border.all(color: palette.accent, width: 1.4) : null,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (selectedDay != null)
          Row(
            children: <Widget>[
              Icon(Icons.calendar_today_rounded, size: 12, color: palette.accent),
              const SizedBox(width: 6),
              TabularNumber(selectedDay.date, style: context.texts.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              Expanded(
                child: TabularNumber(
                  '${formatInt(selectedDay.totalTokens)} tokens · ${formatUsd(selectedDay.estimatedCostUsd)} · ${selectedDay.eventCount} 次',
                  style: context.texts.labelSmall?.copyWith(color: palette.onMuted),
                ),
              ),
            ],
          ),
      ],
    );
  }

  String _tooltip(HeatmapDay day) =>
      '${day.date}\n${formatInt(day.totalTokens)} tokens · ${formatUsd(day.estimatedCostUsd)} · ${day.eventCount} 次';

  static List<_HeatmapWeek> _buildWeeks(int year, Map<String, HeatmapDay> byDate) {
    final weeks = <_HeatmapWeek>[];
    final first = DateTime(year, 1, 1);
    final last = DateTime(year, 12, 31);
    var current = <HeatmapDay?>[];
    final leading = first.weekday - 1;
    for (var i = 0; i < leading; i++) {
      current.add(null);
    }
    var day = first;
    while (!day.isAfter(last)) {
      final key = formatDate(day);
      final entry = byDate[key] ?? HeatmapDay(date: key);
      current.add(entry);
      if (current.length == 7) {
        weeks.add(_HeatmapWeek(days: current, monthLabel: _monthLabel(current)));
        current = <HeatmapDay?>[];
      }
      day = DateTime(year, day.month, day.day + 1);
    }
    if (current.isNotEmpty) {
      while (current.length < 7) {
        current.add(null);
      }
      weeks.add(_HeatmapWeek(days: current, monthLabel: _monthLabel(current)));
    }
    return weeks;
  }

  static String? _monthLabel(List<HeatmapDay?> week) {
    for (final day in week) {
      if (day == null) continue;
      final parsed = day.dateTime;
      if (parsed != null && parsed.day == 1) return '${parsed.month}月';
    }
    final entries = week.whereType<HeatmapDay>();
    final firstDay = entries.isEmpty ? null : entries.first;
    if (firstDay != null) {
      final parsed = firstDay.dateTime;
      if (parsed != null && parsed.day <= 7) return '${parsed.month}月';
    }
    return null;
  }
}

class _HeatmapWeek {
  const _HeatmapWeek({required this.days, this.monthLabel});

  final List<HeatmapDay?> days;
  final String? monthLabel;
}

class _Legend extends StatelessWidget {
  const _Legend({required this.levels});

  final List<Color> levels;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text('少', style: TextStyle(fontSize: 9.5, color: palette.onMuted)),
        const SizedBox(width: 4),
        for (final level in levels) ...<Widget>[
          Container(width: 9, height: 9, decoration: BoxDecoration(color: level, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 2),
        ],
        Text('多', style: TextStyle(fontSize: 9.5, color: palette.onMuted)),
      ],
    );
  }
}
