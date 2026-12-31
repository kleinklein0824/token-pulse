import 'package:flutter/material.dart';

/// Design tokens for the "precision pulse instrument × iOS glass" look.
///
/// Built-in palettes share the same token names: *Porcelain Frost* (light),
/// *Obsidian Glass* (dark) and *Obsidian Neon* (black-dominant obsidian with
/// fluorescent pink). User-defined palettes are derived by `ThemeSpec`.
/// Chart series order is fixed across the app: input, output, cache read,
/// cache write.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.backgroundGradient,
    required this.ink,
    required this.inkSecondary,
    required this.hairline,
    required this.glassFill,
    required this.heroFill,
    required this.insetFill,
    required this.glassBorder,
    required this.glassShadow,
    required this.accent,
    required this.accentBright,
    required this.accentSecondary,
    required this.onAccent,
    required this.onSecondary,
    required this.accentGradient,
    required this.success,
    required this.warning,
    required this.danger,
    required this.muted,
    required this.onMuted,
    required this.chartSeries,
    required this.heatmapLevels,
    required this.vendorColors,
    required this.skeleton,
    required this.tooltipBackground,
    required this.surface,
    required this.ambientGlow,
  });

  final List<Color> backgroundGradient;

  /// Primary text colour (Porcelain ink / Obsidian ink).
  final Color ink;

  /// Secondary text colour (meets 4.5:1 on both backgrounds).
  final Color inkSecondary;

  /// 1px divider / hairline stroke colour.
  final Color hairline;

  /// Translucent fill for standard cards and rows.
  final Color glassFill;

  /// Brighter translucent fill used by the hero card and the tab bar.
  final Color heroFill;

  /// Quiet fill for inset grouped rows (no shadow, no blur).
  final Color insetFill;
  final Color glassBorder;
  final Color glassShadow;

  /// Primary brand colour (Pulse Teal).
  final Color accent;

  /// Brighter companion of [accent] for gradients and glow endpoints.
  final Color accentBright;

  /// Signal Coral — reserved for warnings, output tokens and unclassified data.
  final Color accentSecondary;

  /// Text / icon colour placed on a solid [accent] fill (meets 4.5:1).
  final Color onAccent;

  /// Text colour placed on a solid [accentSecondary] fill.
  final Color onSecondary;
  final List<Color> accentGradient;
  final Color success;
  final Color warning;
  final Color danger;
  final Color muted;
  final Color onMuted;

  /// Fixed series order: input, output, cache read, cache write.
  final List<Color> chartSeries;

  /// Five intensity steps for the activity heatmap (level 0 = empty day).
  final List<Color> heatmapLevels;

  /// Category colours for vendor segments (distinct from [chartSeries]).
  final List<Color> vendorColors;
  final Color skeleton;
  final Color tooltipBackground;

  /// Opaque Material surface that matches the canvas (dialogs, sheets).
  final Color surface;

  /// Low-saturation sky glow used by [AppBackground] behind the glass.
  final Color ambientGlow;

  /// Porcelain Frost — light palette.
  static const AppPalette light = AppPalette(
    backgroundGradient: <Color>[Color(0xFFEEF3F7), Color(0xFFE4EEF4), Color(0xFFF4F7F2)],
    ink: Color(0xFF0C1B26),
    inkSecondary: Color(0xFF4A5D6B),
    hairline: Color(0x140C1B26),
    glassFill: Color(0xB8FFFFFF),
    heroFill: Color(0xD9FFFFFF),
    insetFill: Color(0x8CFFFFFF),
    glassBorder: Color(0xD9FFFFFF),
    glassShadow: Color(0x140E2A33),
    accent: Color(0xFF0A7F8C),
    accentBright: Color(0xFF12B5C4),
    accentSecondary: Color(0xFFE8492F),
    onAccent: Color(0xFFFFFFFF),
    onSecondary: Color(0xFFFFFFFF),
    accentGradient: <Color>[Color(0xFF0A7F8C), Color(0xFF12B5C4)],
    success: Color(0xFF1E8E6A),
    warning: Color(0xFFB87500),
    danger: Color(0xFFD93A2B),
    muted: Color(0xFF7B8B98),
    onMuted: Color(0xFF4A5D6B),
    chartSeries: <Color>[Color(0xFF0E86A8), Color(0xFFF26A4B), Color(0xFF2FA37C), Color(0xFFE3A22B)],
    heatmapLevels: <Color>[Color(0xFFE3EBEE), Color(0xFFC2DDE1), Color(0xFF8FC4CB), Color(0xFF4FA3AE), Color(0xFF0A7F8C)],
    vendorColors: <Color>[Color(0xFF2F6F8F), Color(0xFF8CA82E), Color(0xFFD24A7E), Color(0xFF44546A), Color(0xFFC98A2B), Color(0xFF4E9A8F)],
    skeleton: Color(0xFFDDE7EC),
    tooltipBackground: Color(0xF00C1B26),
    surface: Color(0xFFF4F7FA),
    ambientGlow: Color(0xFF6FB7CC),
  );

  /// Obsidian Glass — dark palette.
  static const AppPalette dark = AppPalette(
    backgroundGradient: <Color>[Color(0xFF071016), Color(0xFF0A1A20), Color(0xFF081218)],
    ink: Color(0xFFEAF6F8),
    inkSecondary: Color(0xFFA8BEC6),
    hairline: Color(0x1FEAF6F8),
    glassFill: Color(0x8F0F1E26),
    heroFill: Color(0xCC0F1E26),
    insetFill: Color(0x660A161C),
    glassBorder: Color(0x24FFFFFF),
    glassShadow: Color(0x66000000),
    accent: Color(0xFF3FE0D0),
    accentBright: Color(0xFF56E8D6),
    accentSecondary: Color(0xFFFF7A63),
    onAccent: Color(0xFF04262B),
    onSecondary: Color(0xFF2A0E08),
    accentGradient: <Color>[Color(0xFF22B8AC), Color(0xFF56E8D6)],
    success: Color(0xFF4ED6A6),
    warning: Color(0xFFFFC15A),
    danger: Color(0xFFFF6B5E),
    muted: Color(0xFF6F8791),
    onMuted: Color(0xFFA8BEC6),
    chartSeries: <Color>[Color(0xFF4FC3E8), Color(0xFFFF8A70), Color(0xFF4ED6A6), Color(0xFFFFC15A)],
    heatmapLevels: <Color>[Color(0xFF12242B), Color(0xFF173B42), Color(0xFF1E5A62), Color(0xFF2A8C92), Color(0xFF56E8D6)],
    vendorColors: <Color>[Color(0xFF5B9EC0), Color(0xFFB7D45A), Color(0xFFF06A9A), Color(0xFF8C9BB3), Color(0xFFE0A94A), Color(0xFF6FBFB4)],
    skeleton: Color(0xFF162A33),
    tooltipBackground: Color(0xF00C1B26),
    surface: Color(0xFF0A171D),
    ambientGlow: Color(0xFF6FB7CC),
  );

  /// Obsidian Neon — black-dominant obsidian with fluorescent pink.
  /// The canvas stays near-black with a plum undertone; pink is reserved for
  /// the pulse, selection and primary actions, with small cool/warm accents
  /// for charts so the palette never becomes a pink wash.
  static const AppPalette obsidianNeon = AppPalette(
    backgroundGradient: <Color>[Color(0xFF050509), Color(0xFF0C0812), Color(0xFF050408)],
    ink: Color(0xFFF8F1F5),
    inkSecondary: Color(0xFFB9ACB5),
    hairline: Color(0x1FF8F1F5),
    glassFill: Color(0x9E0D0A15),
    heroFill: Color(0xCC0E0A15),
    insetFill: Color(0x7308060C),
    glassBorder: Color(0x2EFFFFFF),
    glassShadow: Color(0x80000000),
    accent: Color(0xFFFF2E93),
    accentBright: Color(0xFFFF6EB8),
    accentSecondary: Color(0xFFFF7A59),
    onAccent: Color(0xFF1A0410),
    onSecondary: Color(0xFF1A0803),
    accentGradient: <Color>[Color(0xFFE11D74), Color(0xFFFF6EB8)],
    success: Color(0xFF45E6B0),
    warning: Color(0xFFFFC15A),
    danger: Color(0xFFFF4D6D),
    muted: Color(0xFF8A7684),
    onMuted: Color(0xFFB9ACB5),
    chartSeries: <Color>[Color(0xFF5CE1FF), Color(0xFFFF8A70), Color(0xFFC084FC), Color(0xFFFFD166)],
    heatmapLevels: <Color>[Color(0xFF150B12), Color(0xFF3A1028), Color(0xFF6D1644), Color(0xFFAE1E68), Color(0xFFFF6EB8)],
    vendorColors: <Color>[Color(0xFFFF4FA3), Color(0xFF7C8FFF), Color(0xFF4ADEDE), Color(0xFFC6E86B), Color(0xFFFFA45C), Color(0xFFA798B8)],
    skeleton: Color(0xFF201620),
    tooltipBackground: Color(0xF00B070C),
    surface: Color(0xFF0B0810),
    ambientGlow: Color(0xFF7B3FA0),
  );

  @override
  AppPalette copyWith({
    List<Color>? backgroundGradient,
    Color? ink,
    Color? inkSecondary,
    Color? hairline,
    Color? glassFill,
    Color? heroFill,
    Color? insetFill,
    Color? glassBorder,
    Color? glassShadow,
    Color? accent,
    Color? accentBright,
    Color? accentSecondary,
    Color? onAccent,
    Color? onSecondary,
    List<Color>? accentGradient,
    Color? success,
    Color? warning,
    Color? danger,
    Color? muted,
    Color? onMuted,
    List<Color>? chartSeries,
    List<Color>? heatmapLevels,
    List<Color>? vendorColors,
    Color? skeleton,
    Color? tooltipBackground,
    Color? surface,
    Color? ambientGlow,
  }) {
    return AppPalette(
      backgroundGradient: backgroundGradient ?? this.backgroundGradient,
      ink: ink ?? this.ink,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      hairline: hairline ?? this.hairline,
      glassFill: glassFill ?? this.glassFill,
      heroFill: heroFill ?? this.heroFill,
      insetFill: insetFill ?? this.insetFill,
      glassBorder: glassBorder ?? this.glassBorder,
      glassShadow: glassShadow ?? this.glassShadow,
      accent: accent ?? this.accent,
      accentBright: accentBright ?? this.accentBright,
      accentSecondary: accentSecondary ?? this.accentSecondary,
      onAccent: onAccent ?? this.onAccent,
      onSecondary: onSecondary ?? this.onSecondary,
      accentGradient: accentGradient ?? this.accentGradient,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      muted: muted ?? this.muted,
      onMuted: onMuted ?? this.onMuted,
      chartSeries: chartSeries ?? this.chartSeries,
      heatmapLevels: heatmapLevels ?? this.heatmapLevels,
      vendorColors: vendorColors ?? this.vendorColors,
      skeleton: skeleton ?? this.skeleton,
      tooltipBackground: tooltipBackground ?? this.tooltipBackground,
      surface: surface ?? this.surface,
      ambientGlow: ambientGlow ?? this.ambientGlow,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      backgroundGradient: _lerpList(backgroundGradient, other.backgroundGradient, t),
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t) ?? inkSecondary,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      glassFill: Color.lerp(glassFill, other.glassFill, t) ?? glassFill,
      heroFill: Color.lerp(heroFill, other.heroFill, t) ?? heroFill,
      insetFill: Color.lerp(insetFill, other.insetFill, t) ?? insetFill,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t) ?? glassBorder,
      glassShadow: Color.lerp(glassShadow, other.glassShadow, t) ?? glassShadow,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentBright: Color.lerp(accentBright, other.accentBright, t) ?? accentBright,
      accentSecondary: Color.lerp(accentSecondary, other.accentSecondary, t) ?? accentSecondary,
      onAccent: Color.lerp(onAccent, other.onAccent, t) ?? onAccent,
      onSecondary: Color.lerp(onSecondary, other.onSecondary, t) ?? onSecondary,
      accentGradient: _lerpList(accentGradient, other.accentGradient, t),
      success: Color.lerp(success, other.success, t) ?? success,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
      muted: Color.lerp(muted, other.muted, t) ?? muted,
      onMuted: Color.lerp(onMuted, other.onMuted, t) ?? onMuted,
      chartSeries: _lerpList(chartSeries, other.chartSeries, t),
      heatmapLevels: _lerpList(heatmapLevels, other.heatmapLevels, t),
      vendorColors: _lerpList(vendorColors, other.vendorColors, t),
      skeleton: Color.lerp(skeleton, other.skeleton, t) ?? skeleton,
      tooltipBackground: Color.lerp(tooltipBackground, other.tooltipBackground, t) ?? tooltipBackground,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      ambientGlow: Color.lerp(ambientGlow, other.ambientGlow, t) ?? ambientGlow,
    );
  }

  static List<Color> _lerpList(List<Color> a, List<Color> b, double t) {
    if (a.length != b.length) return t < 0.5 ? a : b;
    return <Color>[for (var i = 0; i < a.length; i++) Color.lerp(a[i], b[i], t) ?? a[i]];
  }
}

/// Convenience accessors: `context.palette`, `context.colors`, `context.texts`.
extension AppThemeContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
  ColorScheme get colors => Theme.of(this).colorScheme;
  TextTheme get texts => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Monospace style reserved for technical strings (token masks, versions, URLs).
  TextStyle get mono => TextStyle(fontFamily: 'Menlo', fontFamilyFallback: const <String>['Courier', 'monospace'], fontSize: 12.5, fontWeight: FontWeight.w500, color: palette.inkSecondary, letterSpacing: 0);
}

class AppTheme {
  AppTheme._();

  static ThemeData light() => _build(Brightness.light, AppPalette.light);
  static ThemeData dark() => _build(Brightness.dark, AppPalette.dark);

  /// Builds a complete [ThemeData] for a user-derived or preset palette.
  static ThemeData fromPalette(AppPalette palette, {required Brightness brightness}) => _build(brightness, palette);

  static ThemeData _build(Brightness brightness, AppPalette palette) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: palette.accent, brightness: brightness).copyWith(
      primary: palette.accent,
      onPrimary: palette.onAccent,
      secondary: palette.accentSecondary,
      onSecondary: palette.onSecondary,
      error: palette.danger,
      surface: palette.surface,
      onSurface: palette.ink,
      onSurfaceVariant: palette.inkSecondary,
      outline: palette.muted,
      outlineVariant: palette.hairline,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[palette],
      splashFactory: InkSparkle.splashFactory,
    );
    final textTheme = base.textTheme.apply(bodyColor: palette.ink, displayColor: palette.ink).copyWith(
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.5),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w400),
      bodySmall: base.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w400),
      labelSmall: base.textTheme.labelSmall?.copyWith(letterSpacing: 0.1),
    );
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: palette.hairline),
    );
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    final dialogColor = Color.lerp(palette.surface, palette.ink, isDark ? 0.05 : 0.02) ?? palette.surface;
    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: Colors.transparent,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: palette.ink,
        centerTitle: false,
      ),
      dividerTheme: DividerThemeData(color: palette.hairline, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.accent,
          foregroundColor: palette.onAccent,
          minimumSize: const Size(44, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: buttonShape,
          textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, letterSpacing: 0.1),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.ink,
          minimumSize: const Size(44, 46),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          side: BorderSide(color: palette.hairline),
          shape: buttonShape,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: palette.accent, minimumSize: const Size(44, 40), textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: palette.inkSecondary)),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.ink.withValues(alpha: isDark ? 0.07 : 0.04),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        labelStyle: TextStyle(color: palette.inkSecondary, fontSize: 13.5),
        floatingLabelStyle: TextStyle(color: palette.accent, fontSize: 12.5, fontWeight: FontWeight.w600),
        border: outline,
        enabledBorder: outline,
        focusedBorder: outline.copyWith(borderSide: BorderSide(color: palette.accent, width: 1.4)),
        errorBorder: outline.copyWith(borderSide: BorderSide(color: palette.danger, width: 1.2)),
        focusedErrorBorder: outline.copyWith(borderSide: BorderSide(color: palette.danger, width: 1.4)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: palette.tooltipBackground,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: palette.glassBorder, width: 0.6)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dialogColor,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: palette.ink),
        contentTextStyle: TextStyle(fontSize: 13.5, height: 1.45, color: palette.inkSecondary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: palette.hairline)),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: palette.accent, selectionColor: palette.accent.withValues(alpha: 0.25), selectionHandleColor: palette.accent),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: palette.accent),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: palette.tooltipBackground, borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(color: Colors.white, fontSize: 11.5),
      ),
    );
  }
}
