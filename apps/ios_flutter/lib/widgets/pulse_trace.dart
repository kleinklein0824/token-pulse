import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// Continuous pulse line driven by real trend data — the signature motif of
/// the app. It draws a smooth gradient stroke with a soft glow and an endpoint
/// dot. When [animate] is true the stroke is revealed once (left to right);
/// when [live] is true the endpoint breathes like a connected oscilloscope.
class PulseTrace extends StatefulWidget {
  const PulseTrace({
    super.key,
    required this.values,
    this.height = 84,
    this.animate = false,
    this.live = false,
    this.strokeWidth = 1.8,
    this.semanticsLabel,
    this.color,
    this.colorEnd,
    this.showGrid = true,
  });

  final List<double> values;
  final double height;
  final bool animate;
  final bool live;
  final double strokeWidth;
  final String? semanticsLabel;
  final Color? color;
  final Color? colorEnd;
  final bool showGrid;

  @override
  State<PulseTrace> createState() => _PulseTraceState();
}

class _PulseTraceState extends State<PulseTrace> with TickerProviderStateMixin {
  // Created in initState (never late) so every read below is null-safe.
  AnimationController? _draw;
  AnimationController? _breath;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _draw = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncDraw();
    _syncBreath();
  }

  @override
  void didUpdateWidget(covariant PulseTrace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animate != widget.animate) _syncDraw();
    if (oldWidget.live != widget.live) _syncBreath();
  }

  void _syncDraw() {
    if (widget.animate && !_reduceMotion) {
      _draw?.forward(from: 0);
    } else {
      _draw?.value = 1;
    }
  }

  void _syncBreath() {
    if (widget.live && !_reduceMotion) {
      if (!(_breath?.isAnimating ?? false)) _breath?.repeat(reverse: true);
    } else {
      _breath?.stop();
      _breath?.value = 0;
    }
  }

  @override
  void dispose() {
    _draw?.dispose();
    _breath?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final start = widget.color ?? palette.accent;
    final end = widget.colorEnd ?? palette.accentBright;
    final label = widget.semanticsLabel ?? _describe();
    return Semantics(
      label: label,
      image: true,
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            height: widget.height,
            width: double.infinity,
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[_draw!, _breath!]),
              builder: (context, child) => CustomPaint(
                painter: _PulsePainter(
                  values: widget.values,
                  progress: Curves.easeOutCubic.transform(_draw!.value.clamp(0.0, 1.0)),
                  breath: _breath!.value,
                  live: widget.live,
                  start: start,
                  end: end,
                  strokeWidth: widget.strokeWidth,
                  gridColor: palette.hairline,
                  showGrid: widget.showGrid,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _describe() {
    final values = widget.values;
    if (values.isEmpty) return '脉冲趋势图：暂无数据';
    final peak = values.reduce(math.max);
    return '脉冲趋势图：${values.length} 个数据点，峰值 ${peak.round()}';
  }
}

class _PulsePainter extends CustomPainter {
  const _PulsePainter({
    required this.values,
    required this.progress,
    required this.breath,
    required this.live,
    required this.start,
    required this.end,
    required this.strokeWidth,
    required this.gridColor,
    required this.showGrid,
  });

  final List<double> values;
  final double progress;
  final double breath;
  final bool live;
  final Color start;
  final Color end;
  final double strokeWidth;
  final Color gridColor;
  final bool showGrid;

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 6.0;
    const padTop = 10.0;
    const padBottom = 8.0;
    final plotWidth = math.max(1.0, size.width - padX * 2);
    final plotHeight = math.max(1.0, size.height - padTop - padBottom);
    final bottom = padTop + plotHeight;

    if (showGrid) {
      final gridPaint = Paint()
        ..color = gridColor
        ..strokeWidth = 1;
      for (final fraction in <double>[0.33, 0.66]) {
        final y = padTop + plotHeight * fraction;
        _drawDashedLine(canvas, Offset(padX, y), Offset(size.width - padX, y), gridPaint);
      }
    }

    final values = this.values;
    final points = <Offset>[];
    if (values.isNotEmpty) {
      final peak = values.fold<double>(0, math.max);
      final safePeak = peak <= 0 ? 1.0 : peak;
      final n = values.length;
      for (var i = 0; i < n; i++) {
        final x = n == 1 ? padX + plotWidth : padX + plotWidth * (i / (n - 1));
        final normalized = (values[i] / safePeak).clamp(0.0, 1.0);
        final y = bottom - normalized * plotHeight;
        points.add(Offset(x, y));
      }
    }
    if (points.isEmpty || values.every((value) => value <= 0)) {
      // Quiet flat baseline: the instrument is on, just no signal yet.
      final baseline = Paint()
        ..color = start.withValues(alpha: 0.45)
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final y = bottom - plotHeight * 0.28;
      canvas.drawLine(Offset(padX, y), Offset(size.width - padX, y), baseline);
      if (live) _drawEndpoint(canvas, Offset(size.width - padX, y));
      return;
    }

    final path = _smoothPath(points);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress + 0.01, size.height));

    // Area wash under the line.
    final area = Path.from(path)
      ..lineTo(points.last.dx, bottom)
      ..lineTo(points.first.dx, bottom)
      ..close();
    final areaPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, padTop),
        Offset(0, bottom),
        <Color>[start.withValues(alpha: 0.16), start.withValues(alpha: 0.0)],
      );
    canvas.drawPath(area, areaPaint);

    // Soft glow stroke.
    final glow = Paint()
      ..color = start.withValues(alpha: 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
    canvas.drawPath(path, glow);

    // Crisp gradient stroke.
    final stroke = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(padX, 0),
        Offset(size.width - padX, 0),
        <Color>[start, end],
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke);
    canvas.restore();

    if (progress >= 0.995) _drawEndpoint(canvas, points.last);
  }

  void _drawEndpoint(Canvas canvas, Offset point) {
    final pulse = live ? breath : 0.0;
    final haloRadius = 6.5 + pulse * 6.5;
    canvas.drawCircle(point, haloRadius, Paint()..color = end.withValues(alpha: live ? 0.26 - pulse * 0.16 : 0.18));
    canvas.drawCircle(point, 4.4, Paint()..color = Colors.white.withValues(alpha: 0.85));
    canvas.drawCircle(point, 3.0, Paint()..color = end);
  }

  Path _smoothPath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    if (points.length == 1) {
      path.lineTo(points.first.dx + 1, points.first.dy);
      return path;
    }
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i == 0 ? 0 : i - 1];
      final p1 = points[i];
      final p2 = points[i + 1];
      final p3 = points[i + 2 >= points.length ? points.length - 1 : i + 2];
      final cp1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, p1.dy + (p2.dy - p0.dy) / 6);
      final cp2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, p2.dy - (p3.dy - p1.dy) / 6);
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 3.0;
    const gap = 4.0;
    var x = a.dx;
    while (x < b.dx) {
      final endX = math.min(x + dash, b.dx);
      canvas.drawLine(Offset(x, a.dy), Offset(endX, a.dy), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _PulsePainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.progress != progress ||
      oldDelegate.breath != breath ||
      oldDelegate.live != live ||
      oldDelegate.start != start ||
      oldDelegate.end != end ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.showGrid != showGrid;
}
