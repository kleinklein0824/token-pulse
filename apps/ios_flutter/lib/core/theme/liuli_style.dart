import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Selectable glazed-light (琉璃光) effect styles for the usage island bloom.
///
/// Every style shares the same organic, frame-less bloom machinery and motion
/// quality; they differ only in palette, softness, drift speed and sparkle
/// density, so switching styles never changes how silky the transition feels.
enum LiuliEffectStyle { liquid, aurora, nebula, solar, neon, off }

/// Concrete colours resolved for a [LiuliEffectStyle] on the active palette.
@immutable
class LiuliPalette {
  const LiuliPalette({
    required this.primary,
    required this.secondary,
    required this.cool,
    required this.warm,
  });

  final Color primary;
  final Color secondary;
  final Color cool;
  final Color warm;
}

extension LiuliEffectStyleX on LiuliEffectStyle {
  /// Short human label shown in the settings picker.
  String get label => switch (this) {
    LiuliEffectStyle.liquid => '流光溢彩',
    LiuliEffectStyle.aurora => '极光幻彩',
    LiuliEffectStyle.nebula => '星云星尘',
    LiuliEffectStyle.solar => '暖阳金辉',
    LiuliEffectStyle.neon => '霓虹脉冲',
    LiuliEffectStyle.off => '关闭光效',
  };

  /// One-line description of the mood of this style.
  String get description => switch (this) {
    LiuliEffectStyle.liquid => '随卡片主色流动的液光，冷暖交织',
    LiuliEffectStyle.aurora => '青绿与紫罗兰交叠的极光帘幕',
    LiuliEffectStyle.nebula => '深蓝紫星云里闪烁细碎星尘',
    LiuliEffectStyle.solar => '琥珀金光缓慢晕开，温润通透',
    LiuliEffectStyle.neon => '青与洋红高速脉冲，利落锐亮',
    LiuliEffectStyle.off => '不播放光效，只保留卡片本身',
  };

  /// Whether this style draws any light at all.
  bool get isEnabled => this != LiuliEffectStyle.off;

  /// Stable identifier persisted in SharedPreferences.
  String get storageId => name;

  static LiuliEffectStyle fromId(String? id) {
    for (final style in LiuliEffectStyle.values) {
      if (style.name == id) return style;
    }
    return LiuliEffectStyle.liquid;
  }
}

/// Resolves the concrete palette for [style].
///
/// For [LiuliEffectStyle.liquid] the colours follow the active card accent
/// ([base]) with prismatic cool/warm neighbours. The other styles use their own
/// signature hues so users can pick a distinctly different mood.
LiuliPalette resolveLiuliPalette(
  LiuliEffectStyle style, {
  required Color base,
  required Color secondary,
  Color? cool,
  Color? warm,
  required bool isDark,
}) {
  if (style == LiuliEffectStyle.liquid) {
    final HSLColor hsl = HSLColor.fromColor(base);
    final Color resolvedCool =
        cool ??
        hsl
            .withHue((hsl.hue + 52) % 360)
            .withSaturation(math.max(hsl.saturation, 0.62))
            .withLightness(isDark ? 0.72 : 0.58)
            .toColor();
    final Color resolvedWarm =
        warm ??
        hsl
            .withHue((hsl.hue - 44 + 360) % 360)
            .withSaturation(math.max(hsl.saturation, 0.6))
            .withLightness(isDark ? 0.78 : 0.62)
            .toColor();
    return LiuliPalette(
      primary: base,
      secondary: secondary,
      cool: resolvedCool,
      warm: resolvedWarm,
    );
  }

  Color tone(double hue, double saturation, double lightness) {
    return HSLColor.fromColor(Colors.white)
        .withHue(hue % 360)
        .withSaturation(saturation)
        .withLightness(isDark ? lightness : math.max(0.40, lightness - 0.14))
        .toColor();
  }

  return switch (style) {
    LiuliEffectStyle.aurora => LiuliPalette(
      primary: tone(152, 0.78, 0.58),
      secondary: tone(196, 0.72, 0.58),
      cool: tone(188, 0.84, 0.68),
      warm: tone(282, 0.74, 0.72),
    ),
    LiuliEffectStyle.nebula => LiuliPalette(
      primary: tone(262, 0.76, 0.64),
      secondary: tone(224, 0.72, 0.58),
      cool: tone(212, 0.84, 0.68),
      warm: tone(318, 0.74, 0.72),
    ),
    LiuliEffectStyle.solar => LiuliPalette(
      primary: tone(36, 0.92, 0.60),
      secondary: tone(22, 0.82, 0.52),
      cool: tone(50, 0.96, 0.70),
      warm: tone(14, 0.88, 0.58),
    ),
    LiuliEffectStyle.neon => LiuliPalette(
      primary: tone(186, 0.95, 0.58),
      secondary: tone(304, 0.86, 0.58),
      cool: tone(196, 0.96, 0.66),
      warm: tone(326, 0.94, 0.66),
    ),
    _ => LiuliPalette(
      primary: base,
      secondary: secondary,
      cool: cool ?? base,
      warm: warm ?? base,
    ),
  };
}

/// Swatch colours for the settings picker preview.
List<Color> liuliSwatchColors(
  LiuliEffectStyle style, {
  required Color base,
  required Color secondary,
  required bool isDark,
}) {
  if (style == LiuliEffectStyle.off) {
    return <Color>[Colors.grey.shade600, Colors.grey.shade700];
  }
  final LiuliPalette palette = resolveLiuliPalette(
    style,
    base: base,
    secondary: secondary,
    isDark: isDark,
  );
  return <Color>[palette.primary, palette.cool, palette.warm];
}
