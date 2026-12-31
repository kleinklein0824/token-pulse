import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// Thin linear share/progress bar with rounded ends and a soft gradient.
class ShareBar extends StatelessWidget {
  const ShareBar({super.key, required this.fraction, this.color, this.height = 6, this.trackColor, this.semanticsLabel});

  final double fraction;
  final Color? color;
  final double height;
  final Color? trackColor;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final base = color ?? palette.accent;
    final value = fraction.isNaN ? 0.0 : fraction.clamp(0.0, 1.0);
    final bar = LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
        return SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            alignment: Alignment.centerLeft,
            children: <Widget>[
              Container(
                decoration: BoxDecoration(color: trackColor ?? palette.ink.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(height)),
              ),
              Container(
                width: width * value,
                height: height,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(height),
                  gradient: LinearGradient(colors: <Color>[base.withValues(alpha: 0.80), base]),
                ),
              ),
            ],
          ),
        );
      },
    );
    return semanticsLabel == null ? bar : Semantics(label: semanticsLabel, child: bar);
  }
}

class ShareSegment {
  const ShareSegment({required this.label, required this.value, required this.color});

  final String label;
  final double value;
  final Color color;
}

/// One horizontal ribbon split into proportional segments with small gaps.
/// Used for the token composition bar and the vendor share ribbon.
class StackedShareBar extends StatelessWidget {
  const StackedShareBar({super.key, required this.segments, this.height = 10, this.radius = 5, this.gap = 2, this.semanticsLabel});

  final List<ShareSegment> segments;
  final double height;
  final double radius;
  final double gap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final positive = segments.where((segment) => segment.value > 0).toList(growable: false);
    final total = positive.fold<double>(0, (sum, segment) => sum + segment.value);
    final Widget bar;
    if (total <= 0) {
      bar = Container(
        height: height,
        decoration: BoxDecoration(color: palette.ink.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(radius)),
      );
    } else {
      bar = SizedBox(
        height: height,
        child: Row(
          children: <Widget>[
            for (var i = 0; i < positive.length; i++) ...<Widget>[
              if (i > 0) SizedBox(width: gap),
              Expanded(
                flex: math.max(1, (positive[i].value / total * 1000).round()),
                child: Container(
                  height: height,
                  decoration: BoxDecoration(color: positive[i].color, borderRadius: BorderRadius.circular(radius)),
                ),
              ),
            ],
          ],
        ),
      );
    }
    final description = semanticsLabel ??
        (total <= 0
            ? '占比图：暂无数据'
            : '占比图：${positive.map((segment) => '${segment.label} ${(segment.value / total * 100).toStringAsFixed(1)}%').join('，')}');
    return Semantics(label: description, child: ExcludeSemantics(child: bar));
  }
}

/// Segmented ribbon that assigns one category colour per vendor (in order).
class VendorShareRibbon extends StatelessWidget {
  const VendorShareRibbon({super.key, required this.segments, this.height = 10});

  final List<ShareSegment> segments;
  final double height;

  @override
  Widget build(BuildContext context) => StackedShareBar(segments: segments, height: height, radius: 5, gap: 2);
}