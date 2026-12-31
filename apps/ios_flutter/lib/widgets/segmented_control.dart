import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';

class GlassSegment<T> {
  const GlassSegment({required this.value, required this.label});

  final T value;
  final String label;
}

/// Glass capsule segmented control with a sliding accent-tinted indicator.
/// Used for range presets and any small exclusive choice. Compact by default;
/// pass [expanded] to fill the available width.
class GlassSegmentedControl<T> extends StatelessWidget {
  const GlassSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.keyBuilder,
    this.height = 34,
    this.expanded = false,
    this.segmentWidth = 58,
    this.semanticsLabel,
  });

  final List<GlassSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;
  final Key Function(T value)? keyBuilder;
  final double height;
  final bool expanded;
  final double segmentWidth;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final count = segments.length;
    final index = segments.indexWhere((segment) => segment.value == selected);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 240);
    final innerWidth = expanded ? null : segmentWidth * count;

    Widget buildControl(double width) {
      final itemWidth = (width - 6) / count;
      final alignment = count <= 1 || index < 0 ? Alignment.centerLeft : Alignment(-1 + 2 * index / (count - 1), 0);
      return Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: palette.ink.withValues(alpha: isDark ? 0.08 : 0.05),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: palette.hairline, width: 0.8),
        ),
        child: Stack(
          children: <Widget>[
            if (index >= 0)
              AnimatedAlign(
                duration: duration,
                curve: Curves.easeOutCubic,
                alignment: alignment,
                child: AnimatedContainer(
                  duration: duration,
                  width: itemWidth,
                  height: height - 6,
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: isDark ? 0.22 : 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: palette.accent.withValues(alpha: 0.36), width: 0.8),
                  ),
                ),
              ),
            Row(
              children: <Widget>[
                for (final segment in segments)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: segment.value == selected,
                      child: GestureDetector(
                        key: keyBuilder?.call(segment.value),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (segment.value == selected) return;
                          HapticFeedback.selectionClick();
                          onChanged(segment.value);
                        },
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: duration,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: segment.value == selected ? FontWeight.w700 : FontWeight.w600,
                              color: segment.value == selected ? palette.accent : palette.onMuted,
                              height: 1.2,
                            ),
                            child: Text(segment.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final Widget control = expanded
        ? LayoutBuilder(builder: (context, constraints) => buildControl(constraints.maxWidth))
        : buildControl(innerWidth ?? segmentWidth * count);
    return semanticsLabel == null ? control : Semantics(label: semanticsLabel, child: control);
  }
}