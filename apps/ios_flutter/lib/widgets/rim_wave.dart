import 'dart:math' as math;
import 'dart:ui' show PathMetric, Tangent;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/liuli_style.dart';

/// Transient liquid glazed light (琉璃光) for the whole page.
///
/// Mounted only while the usage card is lifted into the top layer (or while a
/// style is being previewed from settings). Instead of drawing a rectangular
/// frame, light gathers in uneven, breathing pools along the outer edge of the
/// viewport, small specular streaks glide over the glass and two soft comets
/// trail around the perimeter. After about 2.8 seconds the light fades out
/// completely and every panel returns to its plain styling. Re-opening the
/// card mounts a fresh [AppScreenRim] and replays the effect.
///
/// [style] selects one of the user-selectable glazed-light moods; every style
/// shares the same organic bloom and motion quality.
class AppScreenRim extends StatefulWidget {
  const AppScreenRim({super.key, this.style = LiuliEffectStyle.liquid});

  final LiuliEffectStyle style;

  @override
  State<AppScreenRim> createState() => _AppScreenRimState();
}

class _AppScreenRimState extends State<AppScreenRim>
    with SingleTickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 2800);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
  );
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _finished = true);
      }
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_finished || !widget.style.isEnabled) return const SizedBox.shrink();
    final palette = context.palette;
    final isDark = context.isDark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final LiuliPalette colors = resolveLiuliPalette(
      widget.style,
      base: palette.accentBright,
      secondary: palette.accentSecondary,
      isDark: isDark,
    );
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey<String>('screen-liuli-rim'),
          painter: _AppScreenRimPainter(
            sweep: _controller,
            style: widget.style,
            colors: colors,
            isDark: isDark,
            reduceMotion: reduceMotion,
          ),
        ),
      ),
    );
  }
}

class _AppScreenRimPainter extends CustomPainter {
  _AppScreenRimPainter({
    required this.sweep,
    required this.style,
    required this.colors,
    required this.isDark,
    required this.reduceMotion,
  }) : super(repaint: sweep);

  final Animation<double> sweep;
  final LiuliEffectStyle style;
  final LiuliPalette colors;
  final bool isDark;
  final bool reduceMotion;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !style.isEnabled) return;
    final double t = sweep.value.clamp(0.0, 1.0);
    if (t <= 0.0 || t >= 1.0) return;
    final double env = _envelope(t, inEnd: 0.14, outStart: 0.62);
    if (env <= 0.001) return;

    final _LiuliTuning tune = _tuningFor(style);
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(1),
      const Radius.circular(22),
    );
    final Path path = Path()..addRRect(rrect);
    final List<PathMetric> metrics = path.computeMetrics().toList(
      growable: false,
    );
    if (metrics.isEmpty) return;
    final PathMetric metric = metrics.first;
    final double total = metric.length;
    if (total <= 0) return;

    final List<Color> pool = <Color>[
      colors.primary,
      Colors.white,
      colors.cool,
      colors.warm,
    ];

    // Soft pools of light breathing along the outer edge.
    _paintEdgePools(
      canvas,
      metric,
      total,
      t,
      env,
      pool,
      tune,
      count: tune.poolCount,
      baseAlpha: (isDark ? 0.30 : 0.20) * tune.poolAlphaScale,
      seed: 5,
    );
    // Tiny specular sparks and elongated glints sliding over the glass.
    _paintEdgeGlints(
      canvas,
      metric,
      total,
      t,
      env,
      isDark: isDark,
      seed: 11,
      tune: tune,
    );
    // Corner flares: light bleeding in from two opposite corners.
    final double minSide = math.min(size.width, size.height);
    _cornerFlare(
      canvas,
      Offset.zero,
      minSide * 0.34,
      colors.cool,
      colors.primary,
      env * (isDark ? 0.42 : 0.28) * tune.flareScale,
    );
    _cornerFlare(
      canvas,
      Offset(size.width, size.height),
      minSide * 0.38,
      colors.primary,
      colors.warm,
      env * (isDark ? 0.38 : 0.24) * tune.flareScale,
    );
    if (!reduceMotion) {
      // Two soft comets with long tails gliding around the perimeter.
      _paintComet(
        canvas,
        metric,
        total,
        t,
        env,
        start: 0.02,
        span: tune.cometSpan,
        offset: 0.06,
        direction: 1.0,
        head: Colors.white,
        tail: colors.cool,
        isDark: isDark,
        alphaScale: tune.cometAlphaScale,
      );
      _paintComet(
        canvas,
        metric,
        total,
        t,
        env,
        start: 0.10,
        span: tune.cometSpan * 0.94,
        offset: tune.cometOffset2,
        direction: -1.0,
        head: Colors.white,
        tail: colors.warm,
        isDark: isDark,
        alphaScale: tune.cometAlphaScale,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AppScreenRimPainter oldDelegate) {
    return oldDelegate.style != style ||
        oldDelegate.colors != colors ||
        oldDelegate.isDark != isDark ||
        oldDelegate.reduceMotion != reduceMotion ||
        oldDelegate.sweep != sweep;
  }
}

/// A one-shot liquid light bloom that rises from behind the lifted usage card
/// and flows outward to the outer edge of the page.
///
/// It deliberately avoids any expanding rectangle or stroked frame: the front
/// is a soft luminous cloud built from overlapping glow lobes with chromatic
/// separation, a central flash and soft radial tendrils. Once the bloom reaches
/// the viewport edge it melts into breathing pools of light and drifting lumps
/// that hug the perimeter before fading out.
class CenterRimWave extends StatelessWidget {
  const CenterRimWave({
    super.key,
    required this.animation,
    required this.color,
    required this.secondaryColor,
    this.coolColor,
    this.warmColor,
    this.isDark = true,
    this.style = LiuliEffectStyle.liquid,
  });

  final Animation<double> animation;
  final Color color;
  final Color secondaryColor;
  final Color? coolColor;
  final Color? warmColor;
  final bool isDark;
  final LiuliEffectStyle style;

  @override
  Widget build(BuildContext context) {
    if (!style.isEnabled) return const SizedBox.shrink();
    final LiuliPalette colors = resolveLiuliPalette(
      style,
      base: color,
      secondary: secondaryColor,
      cool: coolColor,
      warm: warmColor,
      isDark: isDark,
    );
    return IgnorePointer(
      child: CustomPaint(
        painter: _CenterRimWavePainter(
          animation: animation,
          style: style,
          colors: colors,
          isDark: isDark,
        ),
      ),
    );
  }
}

class _CenterRimWavePainter extends CustomPainter {
  _CenterRimWavePainter({
    required this.animation,
    required this.style,
    required this.colors,
    required this.isDark,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final LiuliEffectStyle style;
  final LiuliPalette colors;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final double t = animation.value.clamp(0.0, 1.0);
    if (t <= 0.0 || t >= 1.0 || size.isEmpty || !style.isEnabled) return;
    final _LiuliTuning tune = _tuningFor(style);
    final Offset origin = Offset(size.width * 0.5, size.height * 0.2);
    final double maxR =
        math.sqrt(size.width * size.width + size.height * size.height) * 0.6;
    final double darkScale = isDark ? 1.0 : 0.72;

    // 1. Central bloom: light rising from behind the card.
    final double bloomT = (t / 0.42).clamp(0.0, 1.0);
    final double bloomEnv = math.sin(math.pi * bloomT) * 0.9;
    if (bloomEnv > 0.01) {
      final double bloomRadius =
          120 +
          maxR * 0.55 * tune.bloomScale * Curves.easeOutCubic.transform(bloomT);
      _radialBloom(
        canvas,
        origin,
        bloomRadius,
        <Color>[
          Colors.white.withValues(alpha: 0.55 * bloomEnv * darkScale),
          colors.primary.withValues(alpha: 0.42 * bloomEnv * darkScale),
          colors.secondary.withValues(alpha: 0.20 * bloomEnv * darkScale),
          Colors.transparent,
        ],
        const <double>[0.0, 0.22, 0.55, 1.0],
      );
    }

    // 2. Organic bloom: a broad luminous cloud that swells from behind the
    // card toward the viewport edge. There are no rings or frames here: the
    // boundary is a soft mass of overlapping glow lobes with chromatic
    // separation (cool leading, warm trailing) so it reads as flowing light.
    final double p = Curves.easeOutCubic.transform((t / 0.80).clamp(0.0, 1.0));
    final double frontR = 60 + maxR * p * tune.bloomScale;
    final double frontEnv = t < 0.06
        ? Curves.easeOutCubic.transform(t / 0.06)
        : (t > 0.56
              ? 1.0 -
                    Curves.easeInOut.transform(
                      ((t - 0.56) / 0.30).clamp(0.0, 1.0),
                    )
              : 1.0);
    if (frontEnv > 0.01) {
      // Broad soft body of the bloom.
      _radialBloom(
        canvas,
        origin,
        frontR * 1.38,
        <Color>[
          Colors.white.withValues(alpha: 0.26 * frontEnv * darkScale),
          colors.primary.withValues(alpha: 0.40 * frontEnv * darkScale),
          colors.secondary.withValues(alpha: 0.24 * frontEnv * darkScale),
          colors.primary.withValues(alpha: 0.09 * frontEnv * darkScale),
          Colors.transparent,
        ],
        const <double>[0.0, 0.26, 0.50, 0.76, 1.0],
      );

      // Uneven glow lobes along the leading edge break the circular symmetry
      // and give the bloom a liquid, hand-blown outline.
      final int lobes = tune.lobeCount;
      const List<double> layerScale = <double>[1.10, 1.0, 0.90];
      const List<double> layerWeight = <double>[0.22, 0.42, 0.24];
      final List<Color> layerColor = <Color>[
        colors.cool,
        colors.primary,
        colors.warm,
      ];
      for (int layer = 0; layer < 3; layer++) {
        final double layerAlpha = layerWeight[layer] * frontEnv * darkScale;
        for (int i = 0; i < lobes; i++) {
          final double a =
              (i / lobes) * math.pi * 2 +
              0.6 +
              0.30 * math.sin(t * 4.6 + i * 1.7 + layer * 0.9) +
              layer * 0.13;
          final double wob =
              0.72 + 0.28 * math.sin(i * 2.3 + t * 5.2 + layer * 1.1);
          final double rr = frontR * layerScale[layer] * wob;
          final Offset c = origin + Offset(math.cos(a), math.sin(a)) * rr;
          final double thick =
              (frontR * 0.34 + 70) *
              tune.lobeRadiusScale *
              (0.72 + 0.36 * math.sin(i * 1.9 + t * 4.4 + layer * 0.7).abs());
          _glowLobe(
            canvas,
            c,
            thick,
            layerColor[layer],
            layerAlpha,
            whiteCore: layer == 1,
          );
        }
      }

      // Soft tendrils streaming out from the card toward the corners.
      final double tendrilT = ((t - 0.06) / 0.54).clamp(0.0, 1.0);
      if (tendrilT > 0.0 && tendrilT < 1.0) {
        final double te = math.sin(math.pi * tendrilT);
        final int n = tune.tendrilCount;
        for (int i = 0; i < n; i++) {
          final double a =
              (i / n) * math.pi * 2 + 0.35 + 0.14 * math.sin(t * 4.0 + i);
          final double dirLen =
              maxR *
              (0.55 + 0.45 * Curves.easeOutCubic.transform(tendrilT)) *
              (0.78 + 0.22 * math.sin(i * 2.1 + 0.6));
          final Offset dir = Offset(math.cos(a), math.sin(a));
          final double startR = 40 + dirLen * 0.26;
          final Offset start = origin + dir * startR;
          _tendril(
            canvas,
            start,
            a,
            dirLen * 0.68,
            14 + 8 * math.sin(i * 1.4 + 0.9).abs(),
            i.isEven ? colors.cool : colors.warm,
            te * 0.30 * darkScale,
          );
        }
      }
    }

    // 3. Edge pools + drifting rim lights once the bloom reaches the border.
    final double edgeReveal = ((t - 0.40) / 0.30).clamp(0.0, 1.0);
    final double edgeFade = t > 0.76
        ? 1.0 - Curves.easeInOut.transform(((t - 0.76) / 0.24).clamp(0.0, 1.0))
        : 1.0;
    final double edgeEnv = Curves.easeOutCubic.transform(edgeReveal) * edgeFade;
    if (edgeEnv > 0.01) {
      final RRect rrect = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(1),
        const Radius.circular(22),
      );
      final Path path = Path()..addRRect(rrect);
      final List<PathMetric> metrics = path.computeMetrics().toList(
        growable: false,
      );
      if (metrics.isNotEmpty) {
        final PathMetric metric = metrics.first;
        final double total = metric.length;
        if (total > 0) {
          final List<Color> pool = <Color>[
            colors.primary,
            Colors.white,
            colors.cool,
            colors.warm,
          ];
          _paintEdgePools(
            canvas,
            metric,
            total,
            t,
            edgeEnv,
            pool,
            tune,
            count: tune.poolCount,
            baseAlpha: (isDark ? 0.32 : 0.22) * tune.poolAlphaScale,
            seed: 21,
          );
          _paintEdgeLumps(
            canvas,
            metric,
            total,
            t,
            edgeEnv,
            pool,
            tune,
            count: tune.lumpCount,
            baseAlpha: (isDark ? 0.75 : 0.55) * tune.lumpAlphaScale,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CenterRimWavePainter oldDelegate) {
    return oldDelegate.style != style ||
        oldDelegate.colors != colors ||
        oldDelegate.isDark != isDark ||
        oldDelegate.animation != animation;
  }
}

/// A self-contained full-screen preview of [style] used by the settings
/// picker. It replays the same bloom + edge light as opening the usage card,
/// then calls [onFinished] so the shell can remove it again.
class LiuliPreview extends StatefulWidget {
  const LiuliPreview({super.key, required this.style, this.onFinished});

  final LiuliEffectStyle style;
  final VoidCallback? onFinished;

  @override
  State<LiuliPreview> createState() => _LiuliPreviewState();
}

class _LiuliPreviewState extends State<LiuliPreview>
    with TickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 2950);

  late final AnimationController _life = AnimationController(
    vsync: this,
    duration: _duration,
  );
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  );

  @override
  void initState() {
    super.initState();
    _life.addStatusListener((AnimationStatus status) {
      if (status == AnimationStatus.completed && mounted) {
        widget.onFinished?.call();
      }
    });
    _life.forward();
    _wave.forward();
  }

  @override
  void dispose() {
    _life.dispose();
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!widget.style.isEnabled) return const SizedBox.shrink();
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (!reduceMotion)
            CenterRimWave(
              animation: _wave,
              color: palette.accentBright,
              secondaryColor: palette.accentSecondary,
              isDark: isDark,
              style: widget.style,
            ),
          AppScreenRim(style: widget.style),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Per-style tuning. Every style shares the same machinery; these values only
// shift palette mood, softness, drift speed and sparkle density so the motion
// always feels equally fluid.
// ---------------------------------------------------------------------------

class _LiuliTuning {
  const _LiuliTuning({
    required this.poolCount,
    required this.poolRadiusMin,
    required this.poolRadiusMax,
    required this.poolElongation,
    required this.poolAlphaScale,
    required this.poolDriftScale,
    required this.poolBreathScale,
    required this.glintCount,
    required this.sparkCount,
    required this.twinkleSpeed,
    required this.lumpCount,
    required this.lumpDrift,
    required this.lumpAlphaScale,
    required this.lobeCount,
    required this.lobeRadiusScale,
    required this.bloomScale,
    required this.tendrilCount,
    required this.cometSpan,
    required this.cometOffset2,
    required this.cometAlphaScale,
    required this.flareScale,
  });

  final int poolCount;
  final double poolRadiusMin;
  final double poolRadiusMax;
  final double poolElongation;
  final double poolAlphaScale;
  final double poolDriftScale;
  final double poolBreathScale;
  final int glintCount;
  final int sparkCount;
  final double twinkleSpeed;
  final int lumpCount;
  final double lumpDrift;
  final double lumpAlphaScale;
  final int lobeCount;
  final double lobeRadiusScale;
  final double bloomScale;
  final int tendrilCount;
  final double cometSpan;
  final double cometOffset2;
  final double cometAlphaScale;
  final double flareScale;
}

_LiuliTuning _tuningFor(LiuliEffectStyle style) {
  return switch (style) {
    // 流光溢彩: the original liquid bloom that follows the card accent.
    LiuliEffectStyle.liquid => const _LiuliTuning(
      poolCount: 14,
      poolRadiusMin: 0.052,
      poolRadiusMax: 0.092,
      poolElongation: 0.34,
      poolAlphaScale: 1.0,
      poolDriftScale: 1.0,
      poolBreathScale: 1.0,
      glintCount: 6,
      sparkCount: 9,
      twinkleSpeed: 1.0,
      lumpCount: 7,
      lumpDrift: 0.30,
      lumpAlphaScale: 1.0,
      lobeCount: 11,
      lobeRadiusScale: 1.0,
      bloomScale: 1.0,
      tendrilCount: 7,
      cometSpan: 0.62,
      cometOffset2: 0.58,
      cometAlphaScale: 1.0,
      flareScale: 1.0,
    ),
    // 极光幻彩: slower, ribbon-like pools and wider lobes drifting like curtains.
    LiuliEffectStyle.aurora => const _LiuliTuning(
      poolCount: 16,
      poolRadiusMin: 0.060,
      poolRadiusMax: 0.105,
      poolElongation: 0.52,
      poolAlphaScale: 1.05,
      poolDriftScale: 0.62,
      poolBreathScale: 0.72,
      glintCount: 5,
      sparkCount: 6,
      twinkleSpeed: 0.7,
      lumpCount: 9,
      lumpDrift: 0.22,
      lumpAlphaScale: 1.0,
      lobeCount: 12,
      lobeRadiusScale: 1.15,
      bloomScale: 1.15,
      tendrilCount: 6,
      cometSpan: 0.72,
      cometOffset2: 0.50,
      cometAlphaScale: 0.9,
      flareScale: 1.15,
    ),
    // 星云星尘: deeper violet, smaller scattered pools and many twinkling sparks.
    LiuliEffectStyle.nebula => const _LiuliTuning(
      poolCount: 18,
      poolRadiusMin: 0.028,
      poolRadiusMax: 0.060,
      poolElongation: 0.50,
      poolAlphaScale: 0.95,
      poolDriftScale: 0.50,
      poolBreathScale: 0.60,
      glintCount: 5,
      sparkCount: 18,
      twinkleSpeed: 0.75,
      lumpCount: 10,
      lumpDrift: 0.18,
      lumpAlphaScale: 0.9,
      lobeCount: 12,
      lobeRadiusScale: 1.10,
      bloomScale: 1.20,
      tendrilCount: 5,
      cometSpan: 0.70,
      cometOffset2: 0.55,
      cometAlphaScale: 0.7,
      flareScale: 1.0,
    ),
    // 暖阳金辉: broad, slow amber pools with big soft lobes.
    LiuliEffectStyle.solar => const _LiuliTuning(
      poolCount: 11,
      poolRadiusMin: 0.070,
      poolRadiusMax: 0.120,
      poolElongation: 0.40,
      poolAlphaScale: 1.10,
      poolDriftScale: 0.68,
      poolBreathScale: 0.80,
      glintCount: 4,
      sparkCount: 6,
      twinkleSpeed: 0.70,
      lumpCount: 6,
      lumpDrift: 0.20,
      lumpAlphaScale: 1.05,
      lobeCount: 10,
      lobeRadiusScale: 1.25,
      bloomScale: 1.25,
      tendrilCount: 6,
      cometSpan: 0.70,
      cometOffset2: 0.60,
      cometAlphaScale: 1.1,
      flareScale: 1.35,
    ),
    // 霓虹脉冲: fast, thin streaks with high twinkle and quick comets.
    LiuliEffectStyle.neon => const _LiuliTuning(
      poolCount: 12,
      poolRadiusMin: 0.038,
      poolRadiusMax: 0.066,
      poolElongation: 0.22,
      poolAlphaScale: 1.10,
      poolDriftScale: 1.55,
      poolBreathScale: 1.30,
      glintCount: 8,
      sparkCount: 8,
      twinkleSpeed: 1.80,
      lumpCount: 8,
      lumpDrift: 0.55,
      lumpAlphaScale: 1.15,
      lobeCount: 10,
      lobeRadiusScale: 0.95,
      bloomScale: 0.95,
      tendrilCount: 8,
      cometSpan: 0.42,
      cometOffset2: 0.52,
      cometAlphaScale: 1.35,
      flareScale: 1.0,
    ),
    LiuliEffectStyle.off => const _LiuliTuning(
      poolCount: 0,
      poolRadiusMin: 0.0,
      poolRadiusMax: 0.0,
      poolElongation: 0.3,
      poolAlphaScale: 0.0,
      poolDriftScale: 0.0,
      poolBreathScale: 0.0,
      glintCount: 0,
      sparkCount: 0,
      twinkleSpeed: 0.0,
      lumpCount: 0,
      lumpDrift: 0.0,
      lumpAlphaScale: 0.0,
      lobeCount: 0,
      lobeRadiusScale: 0.0,
      bloomScale: 0.0,
      tendrilCount: 0,
      cometSpan: 0.0,
      cometOffset2: 0.0,
      cometAlphaScale: 0.0,
      flareScale: 0.0,
    ),
  };
}

// ---------------------------------------------------------------------------
// Shared organic light helpers. All of them paint soft radial gradients only,
// so no hard edges or continuous frame lines are ever drawn.
// ---------------------------------------------------------------------------

double _hash(int n) {
  final double x = math.sin(n * 12.9898 + 78.233) * 43758.5453;
  return x - x.floorToDouble();
}

double _envelope(double t, {required double inEnd, required double outStart}) {
  if (t < inEnd) return Curves.easeOutCubic.transform(t / inEnd);
  if (t > outStart) {
    return 1.0 -
        Curves.easeInOut.transform(
          ((t - outStart) / (1 - outStart)).clamp(0.0, 1.0),
        );
  }
  return 1.0;
}

/// A soft radial gradient circle.
void _radialBloom(
  Canvas canvas,
  Offset center,
  double radius,
  List<Color> colors,
  List<double> stops,
) {
  if (radius <= 0) return;
  final Rect rect = Rect.fromCircle(center: center, radius: radius);
  final Paint paint = Paint()
    ..shader = RadialGradient(colors: colors, stops: stops).createShader(rect);
  canvas.drawCircle(center, radius, paint);
}

/// A soft filled glow lobe: brightest at its centre and fading smoothly to
/// transparent, so overlapping lobes melt into one continuous liquid mass
/// instead of reading as separate rings or bubbles.
void _glowLobe(
  Canvas canvas,
  Offset center,
  double radius,
  Color color,
  double alpha, {
  bool whiteCore = false,
}) {
  if (radius <= 0 || alpha <= 0) return;
  final List<Color> colors = whiteCore
      ? <Color>[
          Colors.white.withValues(alpha: alpha * 0.55),
          color.withValues(alpha: alpha * 0.68),
          color.withValues(alpha: alpha * 0.36),
          color.withValues(alpha: alpha * 0.12),
          color.withValues(alpha: 0.0),
        ]
      : <Color>[
          color.withValues(alpha: alpha * 0.62),
          color.withValues(alpha: alpha * 0.48),
          color.withValues(alpha: alpha * 0.24),
          color.withValues(alpha: alpha * 0.08),
          color.withValues(alpha: 0.0),
        ];
  _radialBloom(canvas, center, radius, colors, const <double>[
    0.0,
    0.25,
    0.50,
    0.75,
    1.0,
  ]);
}

/// An elongated soft light streak centred at [center], rotated by [angle].
void _softBlob(
  Canvas canvas,
  Offset center,
  double angle,
  double rx,
  double ry,
  Color inner,
  Color mid,
) {
  if (rx <= 0.5 || ry <= 0.5) return;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(angle);
  canvas.scale(1.0, ry / rx);
  final Rect rect = Rect.fromCircle(center: Offset.zero, radius: rx);
  final Paint paint = Paint()
    ..shader = RadialGradient(
      colors: <Color>[inner, mid, mid.withValues(alpha: 0.0)],
      stops: const <double>[0.0, 0.42, 1.0],
    ).createShader(rect);
  canvas.drawCircle(Offset.zero, rx, paint);
  canvas.restore();
}

/// A light stream starting at [start] and extending [length] along [angle].
void _tendril(
  Canvas canvas,
  Offset start,
  double angle,
  double length,
  double width,
  Color color,
  double alpha,
) {
  if (length <= 2 || width <= 0.5 || alpha <= 0.005) return;
  final Offset center =
      start + Offset(math.cos(angle), math.sin(angle)) * (length / 2);
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(angle);
  canvas.scale(length / (2 * width), 1.0);
  final Rect rect = Rect.fromCircle(center: Offset.zero, radius: width);
  final Paint paint = Paint()
    ..shader = RadialGradient(
      colors: <Color>[
        color.withValues(alpha: alpha),
        color.withValues(alpha: alpha * 0.38),
        color.withValues(alpha: 0.0),
      ],
      stops: const <double>[0.0, 0.45, 1.0],
    ).createShader(rect);
  canvas.drawCircle(Offset.zero, width, paint);
  canvas.restore();
}

void _cornerFlare(
  Canvas canvas,
  Offset corner,
  double radius,
  Color first,
  Color second,
  double alpha,
) {
  if (alpha <= 0.005 || radius <= 0) return;
  _radialBloom(
    canvas,
    corner,
    radius,
    <Color>[
      first.withValues(alpha: alpha),
      second.withValues(alpha: alpha * 0.45),
      Colors.transparent,
    ],
    const <double>[0.0, 0.42, 1.0],
  );
}

/// Uneven pools of light hugging the perimeter, drifting and breathing.
void _paintEdgePools(
  Canvas canvas,
  PathMetric metric,
  double total,
  double t,
  double env,
  List<Color> palette,
  _LiuliTuning tune, {
  required int count,
  required double baseAlpha,
  required int seed,
}) {
  if (count <= 0) return;
  final double driftTime = t * tune.poolDriftScale;
  final double breathTime = t * tune.poolBreathScale;
  for (int i = 0; i < count; i++) {
    final double baseFrac = (i + 0.15 + 0.7 * _hash(seed + i * 17)) / count;
    final double drift =
        math.sin(driftTime * math.pi * 2.0 + i * 1.7) *
        (0.012 + 0.012 * _hash(seed + i * 5));
    final double s = ((baseFrac + drift) % 1.0) * total;
    final Tangent? tangent = metric.getTangentForOffset(s);
    if (tangent == null) continue;
    final double radius =
        total *
        (tune.poolRadiusMin +
            (tune.poolRadiusMax - tune.poolRadiusMin) * _hash(seed + i * 31));
    final double breath =
        0.84 + 0.16 * math.sin(breathTime * math.pi * 3.0 + i * 2.1);
    final double alpha =
        baseAlpha * env * (0.55 + 0.45 * _hash(seed + i * 7)) * breath;
    final Color color = palette[i % palette.length];
    _softBlob(
      canvas,
      tangent.position,
      tangent.angle,
      radius,
      radius * tune.poolElongation,
      color.withValues(alpha: alpha),
      color.withValues(alpha: alpha * 0.42),
    );
  }
}

/// Bright uneven rim lights that drift along the perimeter and breathe.
void _paintEdgeLumps(
  Canvas canvas,
  PathMetric metric,
  double total,
  double t,
  double env,
  List<Color> palette,
  _LiuliTuning tune, {
  required int count,
  required double baseAlpha,
}) {
  if (count <= 0) return;
  for (int i = 0; i < count; i++) {
    final double direction = i.isEven ? 1.0 : -1.0;
    final double phase =
        ((i / count) +
            t * tune.lumpDrift * direction +
            0.02 * math.sin(t * 5.0 + i)) %
        1.0;
    final Tangent? tangent = metric.getTangentForOffset(phase * total);
    if (tangent == null) continue;
    final double depth = 0.55 + 0.45 * math.sin(i * 1.7 + 0.4).abs();
    final double pulse =
        0.55 + 0.45 * math.sin(t * math.pi * 4.6 + i * 1.9).abs();
    final double alpha = (baseAlpha * env * pulse).clamp(0.0, 1.0);
    if (alpha < 0.02) continue;
    final Color tone = palette[(i + 1) % palette.length];
    final double rx = total * (0.026 + 0.024 * depth);
    final double ry = rx * (0.26 + 0.14 * depth);
    _softBlob(
      canvas,
      tangent.position,
      tangent.angle,
      rx,
      ry,
      tone.withValues(alpha: alpha * 0.55),
      tone.withValues(alpha: alpha * 0.28),
    );
    _softBlob(
      canvas,
      tangent.position,
      tangent.angle,
      rx * 0.62,
      ry * 0.55,
      Color.lerp(tone, Colors.white, 0.7)!.withValues(alpha: alpha * 0.85),
      Colors.white.withValues(alpha: alpha * 0.35),
    );
  }
}

/// Tiny specular glints and sparks sliding over the glass edge.
void _paintEdgeGlints(
  Canvas canvas,
  PathMetric metric,
  double total,
  double t,
  double env, {
  required bool isDark,
  required int seed,
  required _LiuliTuning tune,
}) {
  final int glints = tune.glintCount;
  final double visibility = isDark ? 1.0 : 0.65;
  for (int i = 0; i < glints; i++) {
    final double baseFrac = (i + 0.25 + 0.5 * _hash(seed + i * 13)) / glints;
    final double drift = math.sin(t * math.pi * 2.0 + i * 2.3) * 0.018;
    final double s = ((baseFrac + drift) % 1.0) * total;
    final Tangent? tangent = metric.getTangentForOffset(s);
    if (tangent == null) continue;
    final double rx = total * (0.016 + 0.012 * _hash(seed + i * 29));
    final double ry = rx * 0.20;
    final double twinkle =
        0.45 +
        0.55 * math.sin(t * math.pi * 3.4 * tune.twinkleSpeed + i * 1.6).abs();
    final double alpha = env * twinkle * 0.85 * visibility;
    _softBlob(
      canvas,
      tangent.position,
      tangent.angle,
      rx,
      ry,
      Colors.white.withValues(alpha: alpha),
      Colors.white.withValues(alpha: alpha * 0.35),
    );
  }
  // A handful of tiny twinkling sparkles just inside the edge.
  final int sparks = tune.sparkCount;
  for (int i = 0; i < sparks; i++) {
    final double s = _hash(seed * 3 + i * 41) * total;
    final Tangent? tangent = metric.getTangentForOffset(s);
    if (tangent == null) continue;
    final double inset = 4 + 26 * _hash(seed * 7 + i * 19);
    final Offset normal = Offset(
      math.cos(tangent.angle + math.pi / 2),
      math.sin(tangent.angle + math.pi / 2),
    );
    final Offset pos = tangent.position + normal * inset;
    final double twinkle = math
        .sin(t * math.pi * 5.0 * tune.twinkleSpeed + i * 2.2)
        .clamp(0.0, 1.0);
    final double alpha = env * twinkle * 0.55 * visibility;
    if (alpha < 0.02) continue;
    final double r = 5 + 7 * _hash(seed + i * 11);
    _softBlob(
      canvas,
      pos,
      tangent.angle,
      r * 2.4,
      r,
      Colors.white.withValues(alpha: alpha),
      Colors.white.withValues(alpha: alpha * 0.3),
    );
  }
}

/// A bright head with a long soft tail gliding along the perimeter.
void _paintComet(
  Canvas canvas,
  PathMetric metric,
  double total,
  double t,
  double env, {
  required double start,
  required double span,
  required double offset,
  required double direction,
  required Color head,
  required Color tail,
  required bool isDark,
  required double alphaScale,
}) {
  final double u = ((t - start) / span).clamp(0.0, 1.0);
  if (u <= 0.0 || u >= 1.0) return;
  final double travel = Curves.easeInOutCubic.transform(u);
  final double headS =
      (((offset + direction * travel * 0.9) % 1.0) + 1.0) % 1.0 * total;
  final double tailLength = total * 0.17;
  final double fade = math.sin(math.pi * u);
  const int steps = 10;
  for (int k = 0; k < steps; k++) {
    final double f = k / (steps - 1);
    final double s = (headS - direction * tailLength * f) % total;
    final Tangent? tangent = metric.getTangentForOffset(s < 0 ? s + total : s);
    if (tangent == null) continue;
    final double radius = total * (0.034 - 0.026 * f);
    final double alpha =
        (1 - f) * (1 - f) * fade * env * alphaScale * (isDark ? 0.50 : 0.36);
    final Color color = Color.lerp(head, tail, f) ?? head;
    _softBlob(
      canvas,
      tangent.position,
      tangent.angle,
      radius,
      radius * 0.52,
      color.withValues(alpha: alpha),
      color.withValues(alpha: alpha * 0.4),
    );
  }
  final Tangent? hot = metric.getTangentForOffset(headS);
  if (hot != null) {
    final double r = total * 0.011;
    final double headAlpha = (fade * env * alphaScale * (isDark ? 0.95 : 0.78))
        .clamp(0.0, 1.0);
    _softBlob(
      canvas,
      hot.position,
      hot.angle,
      r * 2.4,
      r * 1.15,
      head.withValues(alpha: headAlpha),
      head.withValues(alpha: headAlpha * 0.35),
    );
  }
}
