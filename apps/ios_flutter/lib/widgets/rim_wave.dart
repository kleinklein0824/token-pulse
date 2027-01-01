import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// Static chrome-like gradient rim drawn over any rounded surface.
///
/// Used by [GlassCard], the floating tab bar, dialogs and other bordered
/// surfaces so the whole UI shares the same metallic, light-carrying edge as
/// the usage island. Purely decorative and never intercepts pointers.
class RimBorder extends StatelessWidget {
  const RimBorder({
    super.key,
    required this.child,
    required this.borderRadius,
    this.strokeWidth = 1,
    this.accent,
    this.subtle = false,
    this.glow = false,
    this.solidColor,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double strokeWidth;
  final Color? accent;
  final bool subtle;
  final bool glow;
  final Color? solidColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final accentColor = accent ?? palette.accentBright;
    final List<Color> colors;
    if (solidColor != null) {
      colors = <Color>[
        solidColor!,
        solidColor!,
        solidColor!,
        solidColor!,
        solidColor!,
      ];
    } else if (subtle) {
      colors = <Color>[
        Colors.white.withValues(alpha: isDark ? 0.20 : 0.60),
        accentColor.withValues(alpha: isDark ? 0.24 : 0.22),
        palette.hairline,
        accentColor.withValues(alpha: isDark ? 0.18 : 0.20),
        Colors.white.withValues(alpha: isDark ? 0.14 : 0.55),
      ];
    } else {
      colors = <Color>[
        Colors.white.withValues(alpha: isDark ? 0.54 : 0.95),
        accentColor.withValues(alpha: isDark ? 0.50 : 0.40),
        Colors.white.withValues(alpha: isDark ? 0.12 : 0.55),
        palette.accent.withValues(alpha: isDark ? 0.42 : 0.30),
        Colors.white.withValues(alpha: isDark ? 0.40 : 0.90),
      ];
    }
    // Paint the rim above [child] without wrapping the child in an
    // IgnorePointer: buttons inside glass cards must stay tappable. The
    // foreground painter never blocks the child's own hit test.
    return CustomPaint(
      foregroundPainter: _RimBorderPainter(
        borderRadius: borderRadius,
        colors: colors,
        strokeWidth: strokeWidth,
        glow: glow && solidColor == null,
      ),
      child: child,
    );
  }
}

class _RimBorderPainter extends CustomPainter {
  const _RimBorderPainter({
    required this.borderRadius,
    required this.colors,
    required this.strokeWidth,
    required this.glow,
  });

  final BorderRadius borderRadius;
  final List<Color> colors;
  final double strokeWidth;
  final bool glow;

  // Never claim pointer events: the rim is decoration above the card and
  // the card's own buttons must receive taps.
  @override
  bool hitTest(Offset position) => false;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(strokeWidth / 2);
    if (glow) {
      final glowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 3
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors
              .map((Color c) => c.withValues(alpha: c.a * 0.42))
              .toList(growable: false),
          stops: const <double>[0.0, 0.24, 0.50, 0.76, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect, glowPaint);
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
        stops: const <double>[0.0, 0.24, 0.50, 0.76, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _RimBorderPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.glow != glow ||
        oldDelegate.colors != colors;
  }
}

/// Thin iridescent frame around the whole viewport so every page carries the
/// same living rim as the cards. Painted by [AppBackground].
class AppScreenRim extends StatelessWidget {
  const AppScreenRim({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    return IgnorePointer(
      child: CustomPaint(
        painter: _AppScreenRimPainter(
          colors: <Color>[
            palette.accentBright.withValues(alpha: isDark ? 0.50 : 0.42),
            Colors.white.withValues(alpha: isDark ? 0.30 : 0.80),
            palette.accent.withValues(alpha: isDark ? 0.36 : 0.30),
            palette.accentSecondary.withValues(alpha: isDark ? 0.22 : 0.16),
            palette.accentBright.withValues(alpha: isDark ? 0.46 : 0.40),
          ],
        ),
      ),
    );
  }
}

class _AppScreenRimPainter extends CustomPainter {
  const _AppScreenRimPainter({required this.colors});

  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.8),
      const Radius.circular(22),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = SweepGradient(
        transform: const GradientRotation(-math.pi / 3),
        colors: colors,
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5)
      ..shader = SweepGradient(
        transform: const GradientRotation(-math.pi / 3),
        colors: colors
            .map((Color c) => c.withValues(alpha: c.a * 0.34))
            .toList(growable: false),
      ).createShader(rect);
    canvas.drawRRect(rrect, glow);
  }

  @override
  bool shouldRepaint(covariant _AppScreenRimPainter oldDelegate) =>
      oldDelegate.colors != colors;
}

/// A one-shot energy wave that starts at the centre of the screen and expands
/// outward until it reaches the viewport rim.
///
/// Inspired by Sharkode's `DistortionWave` in `.center` mode and `WaveRim`:
/// a fast, blurred ring races from the centre, a soft radial flash leads it,
/// and once the ring reaches the border seven uneven light lumps drift and
/// breathe along the rim before fading into the static [AppScreenRim].
///
/// The widget is purely decorative and driven by a finite [animation] (0..1),
/// so it never blocks hit testing and never leaves an infinite animation.
class CenterRimWave extends StatelessWidget {
  const CenterRimWave({
    super.key,
    required this.animation,
    required this.color,
    required this.secondaryColor,
  });

  final Animation<double> animation;
  final Color color;
  final Color secondaryColor;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _CenterRimWavePainter(
          animation: animation,
          color: color,
          secondaryColor: secondaryColor,
        ),
      ),
    );
  }
}

class _CenterRimWavePainter extends CustomPainter {
  _CenterRimWavePainter({
    required this.animation,
    required this.color,
    required this.secondaryColor,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final Color secondaryColor;

  static const List<double> _lumpDepths = <double>[
    0.72,
    1.0,
    0.55,
    0.9,
    0.66,
    1.0,
    0.8,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final double t = animation.value.clamp(0.0, 1.0);
    if (t <= 0.0 || t >= 1.0 || size.isEmpty) return;
    final rect = Offset.zero & size;
    final center = rect.center;

    // 1. Soft radial flash leading the wave out of the centre.
    final double flashWindow = (t / 0.34).clamp(0.0, 1.0);
    final double flashAlpha = math.sin(math.pi * flashWindow) * 0.78;
    if (flashAlpha > 0.01) {
      final double flashRadius =
          40 + Curves.easeOutCubic.transform(flashWindow) * 180;
      final Rect flashRect = Rect.fromCircle(
        center: center,
        radius: flashRadius,
      );
      final Paint flash = Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withValues(alpha: 0.70 * flashAlpha),
            color.withValues(alpha: 0.55 * flashAlpha),
            secondaryColor.withValues(alpha: 0.22 * flashAlpha),
            Colors.transparent,
          ],
          stops: const <double>[0.0, 0.28, 0.62, 1.0],
        ).createShader(flashRect);
      canvas.drawCircle(center, flashRadius, flash);
    }

    // 2. Expanding ring travelling from the centre to the viewport rim.
    final double ringT = (t / 0.82).clamp(0.0, 1.0);
    final double eased = Curves.easeOutCubic.transform(ringT);
    final double ringWidth = 54 + (size.width - 54) * eased;
    final double ringHeight = 40 + (size.height - 40) * eased;
    final Rect ringRect = Rect.fromCenter(
      center: center,
      width: ringWidth,
      height: ringHeight,
    );
    final RRect ring = RRect.fromRectAndRadius(
      ringRect,
      Radius.circular(24 + 10 * eased),
    );
    final double ringAlpha =
        (ringT < 0.14
                ? ringT / 0.14
                : (ringT > 0.72 ? (1 - ringT) / 0.28 : 1.0))
            .clamp(0.0, 1.0);
    if (ringAlpha > 0.01) {
      final Paint halo = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8 + 6 * eased
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12)
        ..shader = SweepGradient(
          transform: GradientRotation(-math.pi / 2 + t * 2.4),
          colors: <Color>[
            color.withValues(alpha: 0.0),
            color.withValues(alpha: 0.72 * ringAlpha),
            Colors.white.withValues(alpha: 0.82 * ringAlpha),
            secondaryColor.withValues(alpha: 0.55 * ringAlpha),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(ringRect);
      canvas.drawRRect(ring, halo);
      final Paint core = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = SweepGradient(
          transform: GradientRotation(-math.pi / 2 + t * 2.4),
          colors: <Color>[
            Colors.white.withValues(alpha: 0.0),
            color.withValues(alpha: 0.85 * ringAlpha),
            Colors.white.withValues(alpha: 0.95 * ringAlpha),
            secondaryColor.withValues(alpha: 0.75 * ringAlpha),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(ringRect);
      canvas.drawRRect(ring, core);
    }

    // 3. WaveRim: seven uneven light lumps drifting along the border.
    final double reveal = ((t - 0.38) / 0.26).clamp(0.0, 1.0);
    final double fade = t > 0.80 ? ((1 - t) / 0.20).clamp(0.0, 1.0) : 1.0;
    if (reveal > 0.0 && fade > 0.0) {
      final RRect rim = RRect.fromRectAndRadius(
        rect.deflate(2.4),
        const Radius.circular(22),
      );
      final Path rimPath = Path()..addRRect(rim);
      final PathMetric? metric = rimPath.computeMetrics().isEmpty
          ? null
          : rimPath.computeMetrics().first;
      if (metric != null && metric.length > 0) {
        final double total = metric.length;
        for (int i = 0; i < _lumpDepths.length; i++) {
          final double depth = _lumpDepths[i];
          final double direction = i.isEven ? 1.0 : -1.0;
          final double phase =
              ((i / _lumpDepths.length) + 0.05 + t * 0.34 * direction) % 1.0;
          final double centre = phase * total;
          final double breath =
              0.72 + 0.28 * math.sin(t * math.pi * 4.2 + i * 2.4);
          final double segmentLength = total * (0.036 + 0.026 * depth) * breath;
          final double start = (centre - segmentLength / 2).clamp(0.0, total);
          final double end = (centre + segmentLength / 2).clamp(0.0, total);
          if (end - start < 1.0) continue;
          final double pulse =
              0.55 + 0.45 * math.sin(t * math.pi * 5.0 + i * 1.7).abs();
          final double alpha = (reveal * fade * pulse).clamp(0.0, 1.0);
          if (alpha < 0.02) continue;
          final Path segment = metric.extractPath(start, end);
          final Paint lumpGlow = Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 7 + 4 * depth
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8)
            ..color = color.withValues(alpha: 0.62 * alpha);
          canvas.drawPath(segment, lumpGlow);
          final Paint lumpCore = Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.2 + 1.1 * depth
            ..color = Color.lerp(
              color,
              Colors.white,
              0.68,
            )!.withValues(alpha: 0.92 * alpha);
          canvas.drawPath(segment, lumpCore);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CenterRimWavePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.secondaryColor != secondaryColor ||
        oldDelegate.animation != animation;
  }
}
