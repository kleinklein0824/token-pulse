import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

/// Small status dot. When [breathe] is true the halo pulses continuously —
/// used for the live SSE connection. Respects reduced motion.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, required this.color, this.size = 8, this.breathe = false, this.cycles});

  final Color color;
  final double size;
  final bool breathe;

  /// When non-null the halo breathes for this many cycles and then rests.
  /// Null keeps the halo pulsing for as long as [breathe] is true.
  final int? cycles;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  // Created in initState (never late) so every read below is null-safe.
  AnimationController? _controller;
  bool _reduceMotion = false;
  int _halfCycles = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
    _controller!.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (widget.cycles == null) return;
    if (status != AnimationStatus.completed && status != AnimationStatus.dismissed) return;
    if (!widget.breathe || _reduceMotion) return;
    _halfCycles++;
    if (_halfCycles >= widget.cycles! * 2) return;
    if (status == AnimationStatus.completed) {
      _controller?.reverse();
    } else {
      _controller?.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(covariant PulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.breathe != widget.breathe) _sync();
  }

  void _sync() {
    if (widget.breathe && !_reduceMotion) {
      final controller = _controller;
      if (controller == null || controller.isAnimating) return;
      controller.value = 0;
      if (widget.cycles == null) {
        controller.repeat(reverse: true);
      } else {
        _halfCycles = 0;
        controller.forward();
      }
    } else {
      _controller?.stop();
      _controller?.value = 0;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = widget.size;
    final halo = dot * 2.4;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller!,
        builder: (context, child) {
          final t = widget.breathe ? _controller!.value : 0.0;
          return SizedBox(
            width: halo,
            height: halo,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Container(
                  width: dot + (halo - dot) * (0.55 + 0.45 * t),
                  height: dot + (halo - dot) * (0.55 + 0.45 * t),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.24 * (1 - t * 0.7))),
                ),
                Container(width: dot, height: dot, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Pill-shaped status label with an optional breathing dot.
class StatusPill extends StatelessWidget {
  const StatusPill({super.key, required this.label, required this.color, this.breathe = false, this.icon, this.tooltip});

  final String label;
  final Color color;
  final bool breathe;
  final IconData? icon;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final pill = Container(
      padding: const EdgeInsets.fromLTRB(6, 5, 11, 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.11),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.34), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          PulseDot(color: color, size: 7, breathe: breathe),
          const SizedBox(width: 2),
          if (icon != null) ...<Widget>[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color, height: 1.2)),
        ],
      ),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip!, child: pill);
  }
}
