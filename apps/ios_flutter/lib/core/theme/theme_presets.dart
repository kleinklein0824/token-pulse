import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Selectable theme modes. [system] follows the platform appearance using the
/// two curated built-in palettes; the remaining values pin a palette.
enum ThemePresetId { system, porcelainFrost, obsidianGlass, obsidianNeon, custom }

extension ThemePresetIdX on ThemePresetId {
  bool get isBuiltInPalette => this == ThemePresetId.porcelainFrost || this == ThemePresetId.obsidianGlass || this == ThemePresetId.obsidianNeon;
  bool get isFixed => this != ThemePresetId.system;
}

ThemePresetId? themePresetIdFromWire(String? raw) {
  if (raw == null) return null;
  for (final value in ThemePresetId.values) {
    if (value.name == raw) return value;
  }
  return null;
}

/// Formats an opaque colour as `#RRGGBB` for display in the palette editor.
String colorToHex(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Formats any colour as `AARRGGBB` for persistence.
String colorToArgbHex(Color color) => color.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase();

/// Parses `#RRGGBB`, `#AARRGGBB` or the same without `#`. Returns null when
/// the input is not a valid hex colour.
Color? parseHexColor(String raw) {
  var text = raw.trim();
  if (text.startsWith('#')) text = text.substring(1);
  if (text.length == 6) text = 'FF$text';
  if (text.length != 8) return null;
  final value = int.tryParse(text, radix: 16);
  if (value == null) return null;
  return Color(value);
}

/// WCAG 2.x contrast ratio between two opaque colours.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Readable foreground (near-white or near-black) for a solid fill.
Color readableOn(Color background) {
  final white = contrastRatio(Colors.white, background);
  final black = contrastRatio(const Color(0xFF07070A), background);
  return white >= black ? Colors.white : const Color(0xFF07070A);
}

Color _opaque(Color color) => color.withValues(alpha: 1.0);

Color _mix(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0)) ?? a;

/// Blends [foreground] toward [canvas] as far as possible while keeping the
/// requested contrast ratio. Gives secondary / muted text tokens guaranteed
/// legibility for any user-chosen pair of colours.
Color _readableMix(Color foreground, Color canvas, double minContrast) {
  final fg = _opaque(foreground);
  final bg = _opaque(canvas);
  if (contrastRatio(fg, bg) <= minContrast) return fg;
  var lo = 0.0;
  var hi = 1.0;
  for (var i = 0; i < 18; i++) {
    final mid = (lo + hi) / 2;
    if (contrastRatio(_mix(fg, bg, mid), bg) >= minContrast) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return _mix(fg, bg, lo);
}

Color _rotate(Color color, double degrees, {required bool dark}) {
  final hsl = HSLColor.fromColor(color);
  final saturation = (dark ? hsl.saturation.clamp(0.45, 0.92) : hsl.saturation.clamp(0.35, 0.82)).toDouble();
  final lightness = (dark ? hsl.lightness.clamp(0.58, 0.78) : hsl.lightness.clamp(0.32, 0.50)).toDouble();
  return hsl.withHue((hsl.hue + degrees) % 360).withSaturation(saturation).withLightness(lightness).toColor();
}

/// Editable colour roles exposed by the custom palette workbench.
enum ThemeToken { background, surface, ink, accent, accentSecondary, chartInput, chartOutput, chartCacheRead, chartCacheWrite }

extension ThemeTokenInfo on ThemeToken {
  String get label => switch (this) {
        ThemeToken.background => '背景基色',
        ThemeToken.surface => '面板表面',
        ThemeToken.ink => '主文字',
        ThemeToken.accent => '主强调色',
        ThemeToken.accentSecondary => '副强调色',
        ThemeToken.chartInput => '图表 · Input',
        ThemeToken.chartOutput => '图表 · Output',
        ThemeToken.chartCacheRead => '图表 · Cache Read',
        ThemeToken.chartCacheWrite => '图表 · Cache Write',
      };

  String get hint => switch (this) {
        ThemeToken.background => '画布渐变与热力图起点',
        ThemeToken.surface => '弹层、输入框与深色面板',
        ThemeToken.ink => '标题与正文，自动派生次级文字',
        ThemeToken.accent => '按钮、选中态、脉冲描边与主数据',
        ThemeToken.accentSecondary => '输出信号、警示与第二强调',
        ThemeToken.chartInput => 'Input tokens 曲线与图例',
        ThemeToken.chartOutput => 'Output tokens 曲线与图例',
        ThemeToken.chartCacheRead => 'Cache read tokens 曲线与图例',
        ThemeToken.chartCacheWrite => 'Cache write tokens 曲线与图例',
      };
}

/// Serializable palette definition for the custom theme. All tokens are opaque;
/// the remaining [AppPalette] fields are derived by [paletteFromSpec].
@immutable
class ThemeSpec {
  const ThemeSpec({
    required this.basePreset,
    required this.brightness,
    required this.background,
    required this.surface,
    required this.ink,
    required this.accent,
    required this.accentSecondary,
    required this.chartSeries,
  });

  /// The built-in preset this custom palette started from.
  final ThemePresetId basePreset;
  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color ink;
  final Color accent;
  final Color accentSecondary;
  /// Fixed order: input, output, cache read, cache write (exactly 4).
  final List<Color> chartSeries;

  bool get isDark => brightness == Brightness.dark;

  static ThemeSpec fromPalette({required ThemePresetId basePreset, required bool dark, required AppPalette palette}) {
    final gradient = palette.backgroundGradient;
    final background = dark ? gradient.first : gradient[gradient.length ~/ 2];
    final series = <Color>[...palette.chartSeries.take(4)];
    while (series.length < 4) {
      series.add(palette.accentSecondary);
    }
    return ThemeSpec(
      basePreset: basePreset,
      brightness: dark ? Brightness.dark : Brightness.light,
      background: background,
      surface: palette.surface,
      ink: palette.ink,
      accent: palette.accent,
      accentSecondary: palette.accentSecondary,
      chartSeries: List<Color>.unmodifiable(series),
    );
  }

  ThemeSpec copyWith({
    ThemePresetId? basePreset,
    Brightness? brightness,
    Color? background,
    Color? surface,
    Color? ink,
    Color? accent,
    Color? accentSecondary,
    List<Color>? chartSeries,
  }) => ThemeSpec(
        basePreset: basePreset ?? this.basePreset,
        brightness: brightness ?? this.brightness,
        background: background ?? this.background,
        surface: surface ?? this.surface,
        ink: ink ?? this.ink,
        accent: accent ?? this.accent,
        accentSecondary: accentSecondary ?? this.accentSecondary,
        chartSeries: chartSeries ?? this.chartSeries,
      );

  Color colorOf(ThemeToken token) => switch (token) {
        ThemeToken.background => background,
        ThemeToken.surface => surface,
        ThemeToken.ink => ink,
        ThemeToken.accent => accent,
        ThemeToken.accentSecondary => accentSecondary,
        ThemeToken.chartInput => chartSeries[0],
        ThemeToken.chartOutput => chartSeries[1],
        ThemeToken.chartCacheRead => chartSeries[2],
        ThemeToken.chartCacheWrite => chartSeries[3],
      };

  ThemeSpec withToken(ThemeToken token, Color color) {
    final value = _opaque(color);
    switch (token) {
      case ThemeToken.background:
        return copyWith(background: value);
      case ThemeToken.surface:
        return copyWith(surface: value);
      case ThemeToken.ink:
        return copyWith(ink: value);
      case ThemeToken.accent:
        return copyWith(accent: value);
      case ThemeToken.accentSecondary:
        return copyWith(accentSecondary: value);
      case ThemeToken.chartInput:
      case ThemeToken.chartOutput:
      case ThemeToken.chartCacheRead:
      case ThemeToken.chartCacheWrite:
        final index = switch (token) {
          ThemeToken.chartInput => 0,
          ThemeToken.chartOutput => 1,
          ThemeToken.chartCacheRead => 2,
          _ => 3,
        };
        final next = List<Color>.of(chartSeries);
        next[index] = value;
        return copyWith(chartSeries: List<Color>.unmodifiable(next));
    }
  }

  Map<String, Object> toJson() => <String, Object>{
        'basePreset': basePreset.name,
        'brightness': isDark ? 'dark' : 'light',
        'background': colorToArgbHex(background),
        'surface': colorToArgbHex(surface),
        'ink': colorToArgbHex(ink),
        'accent': colorToArgbHex(accent),
        'accentSecondary': colorToArgbHex(accentSecondary),
        'chartSeries': chartSeries.map(colorToArgbHex).toList(growable: false),
      };

  static ThemeSpec? fromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final brightness = switch (raw['brightness']) { 'light' => Brightness.light, 'dark' => Brightness.dark, _ => null };
      if (brightness == null) return null;
      final baseParsed = themePresetIdFromWire(raw['basePreset'] as String?);
      final basePreset = baseParsed != null && baseParsed.isBuiltInPalette ? baseParsed : ThemePresetId.obsidianNeon;
      Color? parse(Object? value) {
        if (value is! String) return null;
        final parsed = parseHexColor(value);
        return parsed == null ? null : _opaque(parsed);
      }
      final background = parse(raw['background']);
      final surface = parse(raw['surface']);
      final ink = parse(raw['ink']);
      final accent = parse(raw['accent']);
      final accentSecondary = parse(raw['accentSecondary']);
      final chartRaw = raw['chartSeries'];
      if (background == null || surface == null || ink == null || accent == null || accentSecondary == null || chartRaw is! List || chartRaw.length != 4) {
        return null;
      }
      final chart = <Color>[];
      for (final item in chartRaw) {
        final parsed = parse(item);
        if (parsed == null) return null;
        chart.add(parsed);
      }
      return ThemeSpec(
        basePreset: basePreset,
        brightness: brightness,
        background: background,
        surface: surface,
        ink: ink,
        accent: accent,
        accentSecondary: accentSecondary,
        chartSeries: List<Color>.unmodifiable(chart),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ThemeSpec &&
      other.basePreset == basePreset &&
      other.brightness == brightness &&
      other.background == background &&
      other.surface == surface &&
      other.ink == ink &&
      other.accent == accent &&
      other.accentSecondary == accentSecondary &&
      _sameColors(other.chartSeries, chartSeries);

  @override
  int get hashCode => Object.hash(basePreset, brightness, background, surface, ink, accent, accentSecondary, Object.hashAll(chartSeries));

  static bool _sameColors(List<Color> a, List<Color> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Derives the complete [AppPalette] token set from nine user-editable tokens.
/// Glass fills, borders, glow, heatmap steps, secondary text and solid-button
/// foregrounds are computed to stay readable on every chosen background.
AppPalette paletteFromSpec(ThemeSpec spec) {
  final dark = spec.isDark;
  final bg = _opaque(spec.background);
  final surface = _opaque(spec.surface);
  final ink = _opaque(spec.ink);
  final accent = _opaque(spec.accent);
  final accent2 = _opaque(spec.accentSecondary);
  final accentBright = _mix(accent, Colors.white, dark ? 0.24 : 0.16);
  final inkSecondary = _readableMix(ink, bg, 4.5);
  final onMuted = _readableMix(ink, bg, 4.5);
  final muted = _readableMix(ink, bg, 3.0);
  final chart = List<Color>.unmodifiable(<Color>[for (final c in spec.chartSeries.take(4)) _opaque(c)]);
  final heatSteps = <double>[0.10, 0.28, 0.50, 0.74, 1.0];
  return AppPalette(
    backgroundGradient: <Color>[_mix(bg, accent, dark ? 0.055 : 0.035), bg, _mix(bg, accent2, dark ? 0.045 : 0.03)],
    ink: ink,
    inkSecondary: inkSecondary,
    hairline: ink.withValues(alpha: dark ? 0.12 : 0.10),
    glassFill: _mix(surface, ink, 0.03).withValues(alpha: dark ? 0.82 : 0.78),
    heroFill: _mix(surface, accent, dark ? 0.05 : 0.02).withValues(alpha: dark ? 0.90 : 0.88),
    insetFill: _mix(surface, bg, 0.35).withValues(alpha: dark ? 0.48 : 0.58),
    glassBorder: dark ? ink.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.72),
    glassShadow: dark ? Colors.black.withValues(alpha: 0.55) : ink.withValues(alpha: 0.10),
    accent: accent,
    accentBright: accentBright,
    accentSecondary: accent2,
    onAccent: readableOn(accent),
    onSecondary: readableOn(accent2),
    accentGradient: <Color>[_mix(accent, surface, 0.18), accentBright],
    success: dark ? const Color(0xFF4ED6A6) : const Color(0xFF1E8E6A),
    warning: dark ? const Color(0xFFFFC15A) : const Color(0xFFB87500),
    danger: dark ? const Color(0xFFFF6B5E) : const Color(0xFFD93A2B),
    muted: muted,
    onMuted: onMuted,
    chartSeries: chart,
    heatmapLevels: List<Color>.unmodifiable(<Color>[for (final t in heatSteps) _mix(bg, accent, t)]),
    vendorColors: List<Color>.unmodifiable(<Color>[
      accent,
      accent2,
      _rotate(accent, 48, dark: dark),
      _rotate(accent2, -36, dark: dark),
      _rotate(accent, -58, dark: dark),
      _mix(ink, accent, 0.45),
    ]),
    skeleton: _mix(surface, ink, dark ? 0.08 : 0.07),
    tooltipBackground: (dark ? _mix(bg, Colors.black, 0.35) : _mix(ink, Colors.black, 0.25)).withValues(alpha: 0.96),
    surface: surface,
    ambientGlow: _mix(accent2, accent, 0.35),
  );
}

/// A curated built-in palette with its metadata.
@immutable
class ThemePreset {
  const ThemePreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.description,
    required this.palette,
    required this.defaultSpec,
    required this.swatches,
  });

  final ThemePresetId id;
  final String name;
  final String subtitle;
  final String description;
  final AppPalette palette;
  final ThemeSpec defaultSpec;
  final List<Color> swatches;
  Brightness get brightness => defaultSpec.brightness;
  bool get isDark => brightness == Brightness.dark;
}

final ThemePreset porcelainPreset = ThemePreset(
  id: ThemePresetId.porcelainFrost,
  name: '冰瓷浅色',
  subtitle: 'Porcelain Frost',
  description: '白瓷冷光 · 青釉强调',
  palette: AppPalette.light,
  defaultSpec: ThemeSpec.fromPalette(basePreset: ThemePresetId.porcelainFrost, dark: false, palette: AppPalette.light),
  swatches: const <Color>[Color(0xFFEEF3F7), Color(0xFFFFFFFF), Color(0xFF0A7F8C), Color(0xFFE8492F)],
);

final ThemePreset obsidianGlassPreset = ThemePreset(
  id: ThemePresetId.obsidianGlass,
  name: '黑曜玻璃',
  subtitle: 'Obsidian Glass',
  description: '深青黑玻璃 · 脉冲青',
  palette: AppPalette.dark,
  defaultSpec: ThemeSpec.fromPalette(basePreset: ThemePresetId.obsidianGlass, dark: true, palette: AppPalette.dark),
  swatches: const <Color>[Color(0xFF071016), Color(0xFF0F1E26), Color(0xFF3FE0D0), Color(0xFFFF7A63)],
);

final ThemePreset obsidianNeonPreset = ThemePreset(
  id: ThemePresetId.obsidianNeon,
  name: '霓虹黑曜',
  subtitle: 'Obsidian Neon',
  description: '黑曜石底 · 荧光粉脉冲',
  palette: AppPalette.obsidianNeon,
  defaultSpec: ThemeSpec.fromPalette(basePreset: ThemePresetId.obsidianNeon, dark: true, palette: AppPalette.obsidianNeon),
  swatches: const <Color>[Color(0xFF050509), Color(0xFF0C0812), Color(0xFFFF2E93), Color(0xFFFF6EB8)],
);

/// The three concrete built-in palettes, in showcase order.
List<ThemePreset> get builtInPresets => <ThemePreset>[porcelainPreset, obsidianGlassPreset, obsidianNeonPreset];

ThemePreset? builtInPresetById(ThemePresetId id) {
  for (final preset in builtInPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

/// The selected theme: a preset id plus the last custom palette (kept even
/// while a preset is active so the user never loses their custom colours).
@immutable
class ThemeState {
  const ThemeState({this.preset = ThemePresetId.system, this.custom});

  final ThemePresetId preset;
  final ThemeSpec? custom;

  bool get isCustomActive => preset == ThemePresetId.custom && custom != null;

  /// Resolves the effective palette for the current platform brightness.
  AppPalette resolvePalette(Brightness platformBrightness) {
    switch (preset) {
      case ThemePresetId.system:
        return platformBrightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
      case ThemePresetId.porcelainFrost:
        return AppPalette.light;
      case ThemePresetId.obsidianGlass:
        return AppPalette.dark;
      case ThemePresetId.obsidianNeon:
        return AppPalette.obsidianNeon;
      case ThemePresetId.custom:
        final spec = custom;
        if (spec != null) return paletteFromSpec(spec);
        return platformBrightness == Brightness.dark ? AppPalette.dark : AppPalette.light;
    }
  }

  ThemeState withPreset(ThemePresetId next) {
    final resolved = next == ThemePresetId.custom && custom == null ? ThemePresetId.system : next;
    return ThemeState(preset: resolved, custom: custom);
  }

  ThemeState withCustom(ThemeSpec spec) => ThemeState(preset: ThemePresetId.custom, custom: spec);

  Map<String, Object> toJson() => <String, Object>{
        'v': 1,
        'preset': preset.name,
        if (custom != null) 'custom': custom!.toJson(),
      };

  String encode() => jsonEncode(toJson());

  /// Decodes persisted JSON; any corrupt or unknown value falls back to
  /// [ThemeState] default (follow system).
  static ThemeState decode(String? raw) {
    if (raw == null || raw.isEmpty) return const ThemeState();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const ThemeState();
      final preset = themePresetIdFromWire(decoded['preset'] as String?) ?? ThemePresetId.system;
      final custom = ThemeSpec.fromJson(decoded['custom']);
      if (preset == ThemePresetId.custom && custom == null) return ThemeState(preset: ThemePresetId.system, custom: custom);
      return ThemeState(preset: preset, custom: custom);
    } catch (_) {
      return const ThemeState();
    }
  }
}

/// Seeds a custom palette from the active selection (used the first time the
/// user opens the custom palette, or when no custom palette exists yet).
ThemeSpec seedSpecForState(ThemeState state, Brightness platformBrightness) {
  if (state.preset == ThemePresetId.custom && state.custom != null) return state.custom!;
  final ThemePresetId base;
  switch (state.preset) {
    case ThemePresetId.porcelainFrost:
      base = ThemePresetId.porcelainFrost;
    case ThemePresetId.obsidianGlass:
      base = ThemePresetId.obsidianGlass;
    case ThemePresetId.obsidianNeon:
      base = ThemePresetId.obsidianNeon;
    case ThemePresetId.system:
      base = platformBrightness == Brightness.dark ? ThemePresetId.obsidianGlass : ThemePresetId.porcelainFrost;
    case ThemePresetId.custom:
      base = ThemePresetId.obsidianNeon;
  }
  return builtInPresetById(base)!.defaultSpec;
}

/// MaterialApp theme inputs derived from a [ThemeState].
@immutable
class AppThemeBundle {
  const AppThemeBundle({required this.light, required this.dark, required this.mode, required this.brightness});
  final ThemeData light;
  final ThemeData dark;
  final ThemeMode mode;
  /// Fixed brightness for pinned palettes; null when following the system.
  final Brightness? brightness;
}

AppThemeBundle resolveThemeBundle(ThemeState state) {
  switch (state.preset) {
    case ThemePresetId.system:
      return AppThemeBundle(light: AppTheme.light(), dark: AppTheme.dark(), mode: ThemeMode.system, brightness: null);
    case ThemePresetId.porcelainFrost:
      final data = AppTheme.light();
      return AppThemeBundle(light: data, dark: data, mode: ThemeMode.light, brightness: Brightness.light);
    case ThemePresetId.obsidianGlass:
      final data = AppTheme.dark();
      return AppThemeBundle(light: data, dark: data, mode: ThemeMode.dark, brightness: Brightness.dark);
    case ThemePresetId.obsidianNeon:
      final data = AppTheme.fromPalette(AppPalette.obsidianNeon, brightness: Brightness.dark);
      return AppThemeBundle(light: data, dark: data, mode: ThemeMode.dark, brightness: Brightness.dark);
    case ThemePresetId.custom:
      final spec = state.custom;
      if (spec == null) {
        return AppThemeBundle(light: AppTheme.light(), dark: AppTheme.dark(), mode: ThemeMode.system, brightness: null);
      }
      final data = AppTheme.fromPalette(paletteFromSpec(spec), brightness: spec.brightness);
      final isDark = spec.isDark;
      return AppThemeBundle(light: data, dark: data, mode: isDark ? ThemeMode.dark : ThemeMode.light, brightness: spec.brightness);
  }
}
