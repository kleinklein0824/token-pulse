import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/theme/app_theme.dart';
import 'package:token_pulse/core/theme/theme_presets.dart';
import 'package:token_pulse/features/theme/theme_workbench.dart' show themeStateLabel;

void main() {
  group('colour helpers', () {
    test('hex formatting and parsing round-trip', () {
      expect(colorToHex(const Color(0xFFFF2E93)), '#FF2E93');
      expect(colorToArgbHex(const Color(0x80FF2E93)), '80FF2E93');
      expect(parseHexColor('#FF2E93'), const Color(0xFFFF2E93));
      expect(parseHexColor('ff2e93'), const Color(0xFFFF2E93));
      expect(parseHexColor('#80FF2E93'), const Color(0x80FF2E93));
      expect(parseHexColor('  #0C0812 '), const Color(0xFF0C0812));
      expect(parseHexColor(''), isNull);
      expect(parseHexColor('#12345'), isNull);
      expect(parseHexColor('#GGGGGG'), isNull);
      expect(parseHexColor('rgb(1,2,3)'), isNull);
    });

    test('contrast ratio and readable foreground pick the higher contrast ink', () {
      expect(contrastRatio(Colors.black, Colors.white), closeTo(21, 0.01));
      expect(readableOn(Colors.white), const Color(0xFF07070A));
      expect(readableOn(const Color(0xFF050509)), Colors.white);
      expect(readableOn(const Color(0xFFFF2E93)), const Color(0xFF07070A));
      const mid = Color(0xFF767676);
      expect(contrastRatio(readableOn(mid), mid), greaterThanOrEqualTo(4.5));
    });
  });

  group('Obsidian Neon preset', () {
    test('is a near-black glass palette with fluorescent pink accents', () {
      const p = AppPalette.obsidianNeon;
      expect(p.accent, const Color(0xFFFF2E93));
      expect(p.accentSecondary, const Color(0xFFFF7A59));
      expect(p.backgroundGradient, const <Color>[Color(0xFF050509), Color(0xFF0C0812), Color(0xFF050408)]);
      expect(p.ink, const Color(0xFFF8F1F5));
      expect(p.heatmapLevels, hasLength(5));
      expect(p.heatmapLevels.last, const Color(0xFFFF6EB8));
      expect(p.chartSeries, hasLength(4));
      expect(p.vendorColors, hasLength(6));
      expect(p.vendorColors.toSet().intersection(p.chartSeries.toSet()), isEmpty);
      expect(p.backgroundGradient.every((c) => c.computeLuminance() < 0.02), isTrue);
      expect(contrastRatio(p.accent, p.backgroundGradient.first), greaterThan(3.0));
      expect(contrastRatio(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
    });

    test('AppTheme.fromPalette exposes the custom palette tokens', () {
      final theme = AppTheme.fromPalette(AppPalette.obsidianNeon, brightness: Brightness.dark);
      expect(theme.brightness, Brightness.dark);
      expect(theme.extension<AppPalette>(), AppPalette.obsidianNeon);
      expect(theme.colorScheme.primary, AppPalette.obsidianNeon.accent);
      expect(theme.colorScheme.onPrimary, AppPalette.obsidianNeon.onAccent);
      expect(theme.colorScheme.secondary, AppPalette.obsidianNeon.accentSecondary);
      expect(theme.colorScheme.surface, AppPalette.obsidianNeon.surface);
      expect(theme.filledButtonTheme.style?.backgroundColor?.resolve(<WidgetState>{}), AppPalette.obsidianNeon.accent);
    });

    test('preset metadata and default spec match the hand-tuned palette', () {
      expect(obsidianNeonPreset.id, ThemePresetId.obsidianNeon);
      expect(obsidianNeonPreset.name, '霓虹黑曜');
      expect(obsidianNeonPreset.subtitle, 'Obsidian Neon');
      expect(obsidianNeonPreset.palette, AppPalette.obsidianNeon);
      expect(obsidianNeonPreset.isDark, isTrue);
      expect(obsidianNeonPreset.swatches, hasLength(4));
      final spec = obsidianNeonPreset.defaultSpec;
      expect(spec.basePreset, ThemePresetId.obsidianNeon);
      expect(spec.isDark, isTrue);
      expect(spec.background, const Color(0xFF050509));
      expect(spec.surface, const Color(0xFF0B0810));
      expect(spec.accent, const Color(0xFFFF2E93));
      expect(spec.chartSeries, AppPalette.obsidianNeon.chartSeries);
      expect(porcelainPreset.isDark, isFalse);
      expect(porcelainPreset.name, '冰瓷浅色');
      expect(obsidianGlassPreset.name, '黑曜玻璃');
      expect(builtInPresets.map((p) => p.id), <ThemePresetId>[ThemePresetId.porcelainFrost, ThemePresetId.obsidianGlass, ThemePresetId.obsidianNeon]);
      expect(builtInPresetById(ThemePresetId.obsidianNeon), obsidianNeonPreset);
      expect(builtInPresetById(ThemePresetId.system), isNull);
      expect(builtInPresetById(ThemePresetId.custom), isNull);
    });
  });

  group('ThemeSpec', () {
    ThemeSpec sampleSpec() => ThemeSpec.fromPalette(basePreset: ThemePresetId.obsidianNeon, dark: true, palette: AppPalette.obsidianNeon);

    test('JSON round-trips and rejects malformed payloads', () {
      final spec = sampleSpec();
      final json = jsonEncode(spec.toJson());
      expect(ThemeSpec.fromJson(jsonDecode(json)), spec);
      expect(ThemeSpec.fromJson(null), isNull);
      expect(ThemeSpec.fromJson('nope'), isNull);
      expect(ThemeSpec.fromJson(<String, Object?>{'basePreset': 'obsidianNeon'}), isNull);

      final map = jsonDecode(json) as Map<String, dynamic>;
      // Unknown or non-preset base ids fall back to Obsidian Neon.
      final unknownBase = Map<String, dynamic>.from(map)..['basePreset'] = 'system';
      expect(ThemeSpec.fromJson(unknownBase)?.basePreset, ThemePresetId.obsidianNeon);
      final unknownBase2 = Map<String, dynamic>.from(map)..['basePreset'] = 'removed-preset';
      expect(ThemeSpec.fromJson(unknownBase2)?.basePreset, ThemePresetId.obsidianNeon);
      final badBrightness = Map<String, dynamic>.from(map)..['brightness'] = 'dusk';
      expect(ThemeSpec.fromJson(badBrightness), isNull);
      final badColor = Map<String, dynamic>.from(map)..['accent'] = 'pink';
      expect(ThemeSpec.fromJson(badColor), isNull);
      final shortSeries = Map<String, dynamic>.from(map)..['chartSeries'] = <String>['#FF2E93', '#FF6EB8', '#FF7A59'];
      expect(ThemeSpec.fromJson(shortSeries), isNull);
      final nonListSeries = Map<String, dynamic>.from(map)..['chartSeries'] = 'x';
      expect(ThemeSpec.fromJson(nonListSeries), isNull);
    });

    test('withToken recolours single roles and chart slots immutably', () {
      final spec = sampleSpec();
      final recoloured = spec
          .withToken(ThemeToken.accent, const Color(0xFF22D3EE))
          .withToken(ThemeToken.chartCacheWrite, const Color(0xFFABCDEF))
          .withToken(ThemeToken.background, const Color(0xFF101418));
      expect(recoloured.accent, const Color(0xFF22D3EE));
      expect(recoloured.chartSeries[3], const Color(0xFFABCDEF));
      expect(recoloured.chartSeries[0], spec.chartSeries[0]);
      expect(recoloured.background, const Color(0xFF101418));
      expect(recoloured.surface, spec.surface);
      expect(spec.accent, const Color(0xFFFF2E93));
      expect(() => recoloured.chartSeries.add(Colors.red), throwsUnsupportedError);
      for (final token in ThemeToken.values) {
        expect(recoloured.colorOf(token), isNotNull);
        expect(recoloured.withToken(token, const Color(0xFF336699)).colorOf(token), const Color(0xFF336699));
      }
      // Alpha is always normalised to opaque for custom colours.
      expect(spec.withToken(ThemeToken.ink, const Color(0x80123456)).ink, const Color(0xFF123456));
    });

    test('paletteFromSpec derives readable, consistent palette tokens', () {
      final spec = sampleSpec().withToken(ThemeToken.accent, const Color(0xFF22D3EE));
      final p = paletteFromSpec(spec);
      expect(p.accent, const Color(0xFF22D3EE));
      expect(p.ink, spec.ink);
      expect(p.surface, spec.surface);
      expect(p.accentSecondary, spec.accentSecondary);
      expect(p.chartSeries, spec.chartSeries);
      expect(p.backgroundGradient, hasLength(3));
      expect(p.backgroundGradient[1], spec.background);
      expect(p.heatmapLevels, hasLength(5));
      expect(p.heatmapLevels.last, spec.accent);
      expect(p.vendorColors, hasLength(6));
      expect(p.vendorColors.first, spec.accent);
      expect(p.tooltipBackground.a, closeTo(0.96, 0.001));
      expect(p.onAccent, readableOn(spec.accent));
      expect(contrastRatio(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(p.onSecondary, p.accentSecondary), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(p.inkSecondary, spec.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(p.onMuted, spec.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(p.muted, spec.background), greaterThanOrEqualTo(3.0));
      // Both dark and light specs derive a usable palette.
      final lightSpec = ThemeSpec.fromPalette(basePreset: ThemePresetId.porcelainFrost, dark: false, palette: AppPalette.light);
      final lp = paletteFromSpec(lightSpec);
      expect(lp.accent, lightSpec.accent);
      expect(lp.backgroundGradient[1], lightSpec.background);
      expect(contrastRatio(lp.inkSecondary, lightSpec.background), greaterThanOrEqualTo(4.5));
      expect(contrastRatio(lp.onAccent, lp.accent), greaterThanOrEqualTo(4.5));
    });
  });

  group('ThemeState', () {
    ThemeSpec customSpec() => ThemeSpec.fromPalette(basePreset: ThemePresetId.obsidianNeon, dark: true, palette: AppPalette.obsidianNeon).withToken(ThemeToken.accent, const Color(0xFF22D3EE));

    test('defaults to follow-system and decodes damaged storage safely', () {
      expect(const ThemeState().preset, ThemePresetId.system);
      expect(ThemeState.decode(null).preset, ThemePresetId.system);
      expect(ThemeState.decode('').preset, ThemePresetId.system);
      expect(ThemeState.decode('not-json').preset, ThemePresetId.system);
      expect(ThemeState.decode('[1,2,3]').preset, ThemePresetId.system);
      expect(ThemeState.decode('{"preset":"removed"}').preset, ThemePresetId.system);
      final customWithoutSpec = ThemeState.decode('{"v":1,"preset":"custom"}');
      expect(customWithoutSpec.preset, ThemePresetId.system);
      expect(customWithoutSpec.custom, isNull);
      final badCustom = ThemeState.decode('{"v":1,"preset":"obsidianNeon","custom":{"accent":"oops"}}');
      expect(badCustom.preset, ThemePresetId.obsidianNeon);
      expect(badCustom.custom, isNull);
    });

    test('encode and decode preserve preset and custom spec', () {
      const neon = ThemeState(preset: ThemePresetId.obsidianNeon);
      expect(ThemeState.decode(neon.encode()).preset, ThemePresetId.obsidianNeon);
      expect(ThemeState.decode(neon.encode()).custom, isNull);
      final spec = customSpec();
      final custom = ThemeState(preset: ThemePresetId.custom, custom: spec);
      final decoded = ThemeState.decode(custom.encode());
      expect(decoded.preset, ThemePresetId.custom);
      expect(decoded.custom, spec);
      expect(decoded.isCustomActive, isTrue);
      expect(neon.isCustomActive, isFalse);
      // Switching to a preset keeps the saved custom palette for later.
      final switched = custom.withPreset(ThemePresetId.porcelainFrost);
      expect(switched.preset, ThemePresetId.porcelainFrost);
      expect(switched.custom, spec);
      expect(switched.isCustomActive, isFalse);
      final back = switched.withPreset(ThemePresetId.custom);
      expect(back.preset, ThemePresetId.custom);
      expect(back.custom, spec);
      // Custom cannot be activated without a saved spec.
      expect(neon.withPreset(ThemePresetId.custom).preset, ThemePresetId.system);
      final withCustom = neon.withCustom(spec);
      expect(withCustom.preset, ThemePresetId.custom);
      expect(withCustom.custom, spec);
    });

    test('resolvePalette follows the preset and platform brightness', () {
      expect(const ThemeState().resolvePalette(Brightness.light), AppPalette.light);
      expect(const ThemeState().resolvePalette(Brightness.dark), AppPalette.dark);
      expect(const ThemeState(preset: ThemePresetId.porcelainFrost).resolvePalette(Brightness.dark), AppPalette.light);
      expect(const ThemeState(preset: ThemePresetId.obsidianGlass).resolvePalette(Brightness.light), AppPalette.dark);
      expect(const ThemeState(preset: ThemePresetId.obsidianNeon).resolvePalette(Brightness.light), AppPalette.obsidianNeon);
      final custom = ThemeState(preset: ThemePresetId.custom, custom: customSpec());
      expect(custom.resolvePalette(Brightness.light).accent, const Color(0xFF22D3EE));
      expect(custom.resolvePalette(Brightness.light).ink, AppPalette.obsidianNeon.ink);
      expect(const ThemeState(preset: ThemePresetId.custom).resolvePalette(Brightness.dark), AppPalette.dark);
    });

    test('seedSpecForState picks the right starting point', () {
      expect(seedSpecForState(const ThemeState(), Brightness.light).basePreset, ThemePresetId.porcelainFrost);
      expect(seedSpecForState(const ThemeState(), Brightness.dark).basePreset, ThemePresetId.obsidianGlass);
      expect(seedSpecForState(const ThemeState(preset: ThemePresetId.obsidianNeon), Brightness.light).accent, const Color(0xFFFF2E93));
      expect(seedSpecForState(const ThemeState(preset: ThemePresetId.porcelainFrost), Brightness.dark).basePreset, ThemePresetId.porcelainFrost);
      final spec = customSpec();
      expect(seedSpecForState(ThemeState(preset: ThemePresetId.custom, custom: spec), Brightness.light), spec);
      expect(seedSpecForState(const ThemeState(preset: ThemePresetId.custom), Brightness.light).basePreset, ThemePresetId.obsidianNeon);
    });

    test('resolveThemeBundle maps every preset to light/dark themes and a mode', () {
      final sys = resolveThemeBundle(const ThemeState());
      expect(sys.mode, ThemeMode.system);
      expect(sys.brightness, isNull);
      expect(sys.light.extension<AppPalette>(), AppPalette.light);
      expect(sys.dark.extension<AppPalette>(), AppPalette.dark);
      expect(sys.light.brightness, Brightness.light);
      expect(sys.dark.brightness, Brightness.dark);

      final porcelain = resolveThemeBundle(const ThemeState(preset: ThemePresetId.porcelainFrost));
      expect(porcelain.mode, ThemeMode.light);
      expect(porcelain.brightness, Brightness.light);
      expect(porcelain.light.brightness, Brightness.light);
      expect(porcelain.dark.brightness, Brightness.light);
      expect(porcelain.light.extension<AppPalette>(), AppPalette.light);

      final glass = resolveThemeBundle(const ThemeState(preset: ThemePresetId.obsidianGlass));
      expect(glass.mode, ThemeMode.dark);
      expect(glass.brightness, Brightness.dark);
      expect(glass.light.brightness, Brightness.dark);
      expect(glass.light.extension<AppPalette>(), AppPalette.dark);

      final neon = resolveThemeBundle(const ThemeState(preset: ThemePresetId.obsidianNeon));
      expect(neon.mode, ThemeMode.dark);
      expect(neon.brightness, Brightness.dark);
      expect(neon.light.brightness, Brightness.dark);
      expect(neon.dark.brightness, Brightness.dark);
      expect(neon.light.extension<AppPalette>(), AppPalette.obsidianNeon);
      expect(neon.dark.extension<AppPalette>()!.accent, const Color(0xFFFF2E93));

      final spec = customSpec();
      final custom = resolveThemeBundle(ThemeState(preset: ThemePresetId.custom, custom: spec));
      expect(custom.mode, ThemeMode.dark);
      expect(custom.brightness, Brightness.dark);
      expect(custom.light.extension<AppPalette>()!.accent, const Color(0xFF22D3EE));
      expect(custom.dark.extension<AppPalette>()!.accent, const Color(0xFF22D3EE));
      expect(custom.dark.brightness, Brightness.dark);

      final lightSpec = ThemeSpec.fromPalette(basePreset: ThemePresetId.porcelainFrost, dark: false, palette: AppPalette.light).withToken(ThemeToken.accent, const Color(0xFF1D4ED8));
      final lightCustom = resolveThemeBundle(ThemeState(preset: ThemePresetId.custom, custom: lightSpec));
      expect(lightCustom.mode, ThemeMode.light);
      expect(lightCustom.brightness, Brightness.light);
      expect(lightCustom.light.brightness, Brightness.light);
      expect(lightCustom.dark.brightness, Brightness.light);
      expect(lightCustom.light.extension<AppPalette>()!.accent, const Color(0xFF1D4ED8));

      final brokenCustom = resolveThemeBundle(const ThemeState(preset: ThemePresetId.custom));
      expect(brokenCustom.mode, ThemeMode.system);
      expect(brokenCustom.brightness, isNull);
    });

    test('themeStateLabel reports the resolved theme in Chinese', () {
      expect(themeStateLabel(const ThemeState(), Brightness.light), '跟随系统 · 浅色');
      expect(themeStateLabel(const ThemeState(), Brightness.dark), '跟随系统 · 深色');
      expect(themeStateLabel(const ThemeState(preset: ThemePresetId.porcelainFrost), Brightness.dark), '冰瓷浅色');
      expect(themeStateLabel(const ThemeState(preset: ThemePresetId.obsidianGlass), Brightness.light), '黑曜玻璃');
      expect(themeStateLabel(const ThemeState(preset: ThemePresetId.obsidianNeon), Brightness.light), '霓虹黑曜');
      expect(themeStateLabel(ThemeState(preset: ThemePresetId.custom, custom: customSpec()), Brightness.dark), '自定义调色盘');
    });
  });
}
