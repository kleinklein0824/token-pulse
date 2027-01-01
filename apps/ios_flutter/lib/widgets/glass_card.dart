import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'rim_wave.dart';

/// Visual weight of a [GlassCard].
///
/// Only [hero] cards blur what is behind them (BackdropFilter). Standard and
/// inset surfaces use a translucent fill with a hairline border and a soft
/// shadow so long scrolling lists stay cheap to composite.
enum GlassTier { hero, standard, inset }

/// Surface used across every screen.
///
/// * [GlassTier.hero] — frosted glass with backdrop blur, inner highlight and
///   a wide soft shadow. Reserved for the one focal card per screen and the
///   floating tab bar.
/// * [GlassTier.standard] — translucent fill, 1px hairline border and a light
///   shadow. No blur.
/// * [GlassTier.inset] — quiet grouped surface without shadow, used for list
///   groups and secondary panels.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius = 22,
    this.blur = 20,
    this.tint,
    this.gradient,
    this.borderColor,
    this.onTap,
    this.tier = GlassTier.standard,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double blur;
  final Color? tint;
  final Gradient? gradient;
  final Color? borderColor;
  final VoidCallback? onTap;
  final GlassTier tier;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final radius = BorderRadius.circular(borderRadius);
    Widget inner = Padding(padding: padding, child: child);
    if (onTap != null) {
      inner = Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: palette.ink.withValues(alpha: 0.03),
          child: inner,
        ),
      );
    }

    switch (tier) {
      case GlassTier.hero:
        final card = Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: palette.glassShadow,
                blurRadius: 32,
                offset: const Offset(0, 14),
              ),
              BoxShadow(
                color: palette.accent.withValues(
                  alpha: context.isDark ? 0.10 : 0.06,
                ),
                blurRadius: 42,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: gradient == null ? (tint ?? palette.heroFill) : null,
                  gradient: gradient,
                  borderRadius: radius,
                  border: borderColor == null
                      ? Border.all(color: Colors.transparent, width: 0)
                      : Border.all(color: borderColor!, width: 1),
                ),
                child: DecoratedBox(
                  // Inner top highlight — the thin bright edge of real glass.
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.center,
                      colors: <Color>[
                        Colors.white.withValues(
                          alpha: context.isDark ? 0.07 : 0.24,
                        ),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  child: inner,
                ),
              ),
            ),
          ),
        );
        final rimmed = RimBorder(
          borderRadius: radius,
          strokeWidth: 1.1,
          accent: palette.accentBright,
          glow: true,
          solidColor: borderColor,
          child: card,
        );
        return margin == null
            ? rimmed
            : Padding(padding: margin!, child: rimmed);
      case GlassTier.standard:
        final card = Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: palette.glassShadow,
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: gradient == null ? (tint ?? palette.glassFill) : null,
                gradient: gradient,
                borderRadius: radius,
                border: borderColor == null
                    ? Border.all(color: Colors.transparent, width: 0)
                    : Border.all(color: borderColor!, width: 1),
              ),
              child: inner,
            ),
          ),
        );
        final rimmed = RimBorder(
          borderRadius: radius,
          strokeWidth: 1,
          accent: palette.accentBright,
          solidColor: borderColor,
          child: card,
        );
        return margin == null
            ? rimmed
            : Padding(padding: margin!, child: rimmed);
      case GlassTier.inset:
        final card = DecoratedBox(
          decoration: BoxDecoration(
            color: gradient == null ? (tint ?? palette.insetFill) : null,
            gradient: gradient,
            borderRadius: radius,
            border: borderColor == null
                ? Border.all(color: Colors.transparent, width: 0)
                : Border.all(color: borderColor!, width: 0.8),
          ),
          child: ClipRRect(borderRadius: radius, child: inner),
        );
        final rimmed = RimBorder(
          borderRadius: radius,
          strokeWidth: 0.8,
          accent: palette.accent,
          subtle: true,
          solidColor: borderColor,
          child: card,
        );
        return margin == null
            ? rimmed
            : Padding(padding: margin!, child: rimmed);
    }
  }
}

/// Cold frosted background with two restrained teal / sky glows. Used by the
/// shell and every page so light and dark share the same calm canvas.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final tealGlow = palette.accent.withValues(alpha: isDark ? 0.20 : 0.13);
    final skyGlow = palette.ambientGlow.withValues(alpha: isDark ? 0.12 : 0.18);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette.backgroundGradient,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned(
            top: -140,
            right: -100,
            child: IgnorePointer(child: _Glow(color: tealGlow, size: 360)),
          ),
          Positioned(
            bottom: -160,
            left: -120,
            child: IgnorePointer(child: _Glow(color: skyGlow, size: 380)),
          ),
          child,
          const Positioned.fill(child: AppScreenRim()),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: <Color>[color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}
