import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/formatters/formatters.dart';
import '../core/theme/app_theme.dart';
import 'tabular_number.dart';

/// Tick-ring instrument gauge for a 0..1 rate. Instead of a plain progress
/// ring it draws calibrated radial ticks (every fourth tick longer), a subtle
/// inner rail and a marker at the current reading — like the dial of an audio
/// instrument. The centre shows the percentage and a short caption.
class GaugeRing extends StatelessWidget {
  const GaugeRing({
    super.key,
    required this.value,
    this.size = 118,
    this.label = '命中率',
    this.ticks = 44,
    this.semanticsLabel,
    this.emptyLabel = '—',
    this.valueStyle,
  });

  /// Normalized reading in 0..1, or null when there is no data yet.
  final double? value;
  final double size;
  final String label;
  final int ticks;
  final String? semanticsLabel;
  final String emptyLabel;
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reading = value?.clamp(0.0, 1.0);
    final percent = reading == null ? emptyLabel : formatPercent(reading, decimals: 0);
    final semantic = semanticsLabel ?? '$label $percent';
    return Semantics(
      container: true,
      label: semantic,
      child: ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(size),
                  painter: _GaugePainter(
                    value: reading,
                    ticks: ticks,
                    accent: palette.accent,
                    accentBright: palette.accentBright,
                    idle: palette.muted.withValues(alpha: 0.30),
                    rail: palette.hairline,
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TabularNumber(
                    percent,
                    style: (valueStyle ?? TextStyle(fontSize: size * 0.21, fontWeight: FontWeight.w800, letterSpacing: -0.7, height: 1.0)).copyWith(color: palette.ink),
                  ),
                  const SizedBox(height: 4),
                  Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: palette.onMuted, letterSpacing: 0.2, height: 1.1)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({required this.value, required this.ticks, required this.accent, required this.accentBright, required this.idle, required this.rail});

  final double? value;
  final int ticks;
  final Color accent;
  final Color accentBright;
  final Color idle;
  final Color rail;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final activeTicks = value == null ? 0 : (value! * ticks).round();

    // Inner rail — a faint circle that ties the ticks into a dial.
    final railPaint = Paint()
      ..color = rail
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(center, radius * 0.64, railPaint);

    for (var i = 0; i < ticks; i++) {
      final angle = -math.pi / 2 + 2 * math.pi * i / ticks;
      final major = i % 4 == 0;
      final outer = radius - 2;
      final inner = outer - (major ? 9.5 : 6.0);
      final paint = Paint()
        ..strokeWidth = major ? 2.2 : 1.7
        ..strokeCap = StrokeCap.round;
      if (i < activeTicks) {
        final t = ticks <= 1 ? 0.0 : i / (ticks - 1);
        paint.color = Color.lerp(accent, accentBright, t) ?? accent;
      } else {
        paint.color = idle;
      }
      final cosA = math.cos(angle);
      final sinA = math.sin(angle);
      canvas.drawLine(
        Offset(center.dx + cosA * inner, center.dy + sinA * inner),
        Offset(center.dx + cosA * outer, center.dy + sinA * outer),
        paint,
      );
    }

    // Reading marker sits on the dial at the current value.
    if (value != null) {
      final angle = -math.pi / 2 + 2 * math.pi * value!;
      final markerRadius = radius - 17;
      final marker = Offset(center.dx + math.cos(angle) * markerRadius, center.dy + math.sin(angle) * markerRadius);
      canvas.drawCircle(marker, 4.6, Paint()..color = accentBright.withValues(alpha: 0.22));
      canvas.drawCircle(marker, 2.3, Paint()..color = accentBright);
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.ticks != ticks || oldDelegate.accent != accent || oldDelegate.accentBright != accentBright || oldDelegate.idle != idle || oldDelegate.rail != rail;
}