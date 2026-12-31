import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/app.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/theme/app_theme.dart';
import 'package:token_pulse/core/theme/theme_presets.dart';
import 'package:token_pulse/features/settings/settings_page.dart';
import 'package:token_pulse/widgets/detail_header.dart';
import 'package:token_pulse/widgets/range_selector.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

Future<SharedPreferences> _pumpTokenPulse(WidgetTester tester, {Map<String, Object> prefsValues = const <String, Object>{}}) async {
  setPhoneViewport(tester);
  final prefs = await mockPrefs(prefsValues);
  await tester.pumpWidget(
    ProviderScope(
      overrides: testOverrides(prefs: prefs, repository: FakeRepository()),
      child: const TokenPulseApp(),
    ),
  );
  await tester.pumpAndSettle();
  return prefs;
}

Finder _workbenchScrollable() => find.descendant(
  of: find.byKey(const ValueKey<String>('theme-workbench')),
  matching: find.byType(Scrollable),
);

AppPalette _activePalette(WidgetTester tester) {
  final context = tester.element(find.byKey(const ValueKey<String>('theme-workbench')));
  return Theme.of(context).extension<AppPalette>()!;
}

Future<void> _tapInWorkbench(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey<String>(key));
  await tester.scrollUntilVisible(finder, 140, scrollable: _workbenchScrollable());
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('theme workbench', () {
    testWidgets('presets apply immediately, persist and close cleanly', (tester) async {
      final prefs = await _pumpTokenPulse(tester);
      expect(prefs.getString(AppConstants.uiThemeKey), isNull);
      expect(find.byKey(const ValueKey<String>('theme-button-overview')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('theme-button-overview')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsOneWidget);
      expect(find.text('主题与调色盘'), findsOneWidget);
      for (final key in <String>[
        'theme-preset-system',
        'theme-preset-porcelainFrost',
        'theme-preset-obsidianGlass',
        'theme-preset-obsidianNeon',
        'theme-preset-custom',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
      }
      // Widget tests run under a light platform brightness; default follows it.
      expect(_activePalette(tester).accent, AppPalette.light.accent);
      expect(find.text('跟随系统 · 浅色'), findsOneWidget);

      await _tapInWorkbench(tester, 'theme-preset-obsidianNeon');
      expect(_activePalette(tester).accent, const Color(0xFFFF2E93));
      expect(ThemeState.decode(prefs.getString(AppConstants.uiThemeKey)).preset, ThemePresetId.obsidianNeon);
      final neonApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(neonApp.themeMode, ThemeMode.dark);
      expect(neonApp.darkTheme?.extension<AppPalette>()?.accent, const Color(0xFFFF2E93));
      expect(find.text('霓虹黑曜'), findsWidgets);

      await _tapInWorkbench(tester, 'theme-preset-porcelainFrost');
      expect(_activePalette(tester).accent, AppPalette.light.accent);
      expect(ThemeState.decode(prefs.getString(AppConstants.uiThemeKey)).preset, ThemePresetId.porcelainFrost);
      final porcelainApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(porcelainApp.themeMode, ThemeMode.light);
      expect(Theme.of(tester.element(find.byKey(const ValueKey<String>('theme-preview')))).brightness, Brightness.light);

      await _tapInWorkbench(tester, 'theme-preset-obsidianGlass');
      expect(_activePalette(tester).accent, AppPalette.dark.accent);
      expect(ThemeState.decode(prefs.getString(AppConstants.uiThemeKey)).preset, ThemePresetId.obsidianGlass);
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);

      await _tapInWorkbench(tester, 'theme-preset-system');
      expect(ThemeState.decode(prefs.getString(AppConstants.uiThemeKey)).preset, ThemePresetId.system);
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.system);
      expect(_activePalette(tester).accent, AppPalette.light.accent);

      await tester.tap(find.byKey(const ValueKey<String>('theme-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsNothing);
      // The chosen preset is still persisted after closing the sheet.
      expect(ThemeState.decode(prefs.getString(AppConstants.uiThemeKey)).preset, ThemePresetId.system);
    });

    testWidgets('custom palette seeds from presets, edits accent with picker and restores after relaunch', (tester) async {
      final prefs = await _pumpTokenPulse(tester);
      await tester.tap(find.byKey(const ValueKey<String>('theme-button-overview')));
      await tester.pumpAndSettle();

      // Activating custom from follow-system seeds from the active light preset.
      await _tapInWorkbench(tester, 'theme-preset-custom');
      var stored = ThemeState.decode(prefs.getString(AppConstants.uiThemeKey));
      expect(stored.preset, ThemePresetId.custom);
      expect(stored.custom, isNotNull);
      expect(stored.custom!.basePreset, ThemePresetId.porcelainFrost);
      expect(stored.custom!.isDark, isFalse);
      expect(find.byKey(const ValueKey<String>('theme-enter-custom')), findsNothing);
      expect(_activePalette(tester).accent, AppPalette.light.accent);

      // Rebuild the custom palette from the Obsidian Neon preset.
      await _tapInWorkbench(tester, 'theme-seed-obsidianNeon');
      stored = ThemeState.decode(prefs.getString(AppConstants.uiThemeKey));
      expect(stored.preset, ThemePresetId.custom);
      expect(stored.custom!.basePreset, ThemePresetId.obsidianNeon);
      expect(stored.custom!.accent, const Color(0xFFFF2E93));
      expect(stored.custom!.isDark, isTrue);
      expect(_activePalette(tester).accent, const Color(0xFFFF2E93));
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);

      // Open the picker for the accent role.
      final accentRow = find.byKey(const ValueKey<String>('theme-token-accent'));
      await tester.scrollUntilVisible(accentRow, 140, scrollable: _workbenchScrollable());
      await tester.pumpAndSettle();
      await tester.tap(accentRow);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('color-picker')), findsOneWidget);
      expect(find.text('调整颜色'), findsOneWidget);

      // Dragging the saturation/value pad edits the hex field live.
      final hexField = find.byKey(const ValueKey<String>('color-hex-field'));
      String hexText() => tester.widget<TextField>(hexField).controller!.text;
      expect(hexText(), '#FF2E93');
      await tester.drag(find.byKey(const ValueKey<String>('color-sv-pad')), const Offset(-40, 30));
      await tester.pump();
      expect(hexText(), isNot('#FF2E93'));

      // An invalid hex value shows an inline error and keeps the dialog open.
      await tester.enterText(hexField, 'not-a-colour');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('color-apply')));
      await tester.pump();
      expect(find.text('请输入 6 位 HEX 颜色，例如 #FF2E93'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('color-picker')), findsOneWidget);

      // A preset swatch sets the value; then type a custom hex and apply.
      await tester.tap(find.byKey(const ValueKey<String>('color-swatch-38D6F5')));
      await tester.pump();
      expect(hexText(), '#38D6F5');
      expect(find.text('请输入 6 位 HEX 颜色，例如 #FF2E93'), findsNothing);
      await tester.enterText(hexField, '#22D3EE');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('color-apply')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('color-picker')), findsNothing);

      expect(_activePalette(tester).accent, const Color(0xFF22D3EE));
      stored = ThemeState.decode(prefs.getString(AppConstants.uiThemeKey));
      expect(stored.preset, ThemePresetId.custom);
      expect(stored.custom!.accent, const Color(0xFF22D3EE));
      expect(stored.custom!.chartSeries[0], const Color(0xFF5CE1FF));
      expect(stored.custom!.background, const Color(0xFF050509));

      await tester.tap(find.byKey(const ValueKey<String>('theme-close')));
      await tester.pumpAndSettle();
      final saved = prefs.getString(AppConstants.uiThemeKey)!;
      expect(saved, contains('custom'));

      // Relaunch the app with the persisted theme and verify it is restored.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _pumpTokenPulse(tester, prefsValues: <String, Object>{AppConstants.uiThemeKey: saved});
      final context = tester.element(find.byKey(const ValueKey<String>('overview-list')));
      expect(Theme.of(context).extension<AppPalette>()!.accent, const Color(0xFF22D3EE));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);
    });

    testWidgets('cancelling the colour picker leaves the custom accent untouched', (tester) async {
      final prefs = await _pumpTokenPulse(tester);
      await tester.tap(find.byKey(const ValueKey<String>('theme-button-overview')));
      await tester.pumpAndSettle();
      await _tapInWorkbench(tester, 'theme-preset-obsidianNeon');
      await _tapInWorkbench(tester, 'theme-preset-custom');
      final accentRow = find.byKey(const ValueKey<String>('theme-token-accent'));
      await tester.scrollUntilVisible(accentRow, 140, scrollable: _workbenchScrollable());
      await tester.pumpAndSettle();
      await tester.tap(accentRow);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey<String>('color-hex-field')), '#00FF00');
      await tester.tap(find.byKey(const ValueKey<String>('color-cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('color-picker')), findsNothing);
      expect(_activePalette(tester).accent, const Color(0xFFFF2E93));
      expect(ThemeState.decode(prefs.getString(AppConstants.uiThemeKey)).custom!.accent, const Color(0xFFFF2E93));
    });
  });

  group('entry points', () {
    testWidgets('settings appearance card reflects and changes the active theme', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      await pumpPage(
        tester,
        child: const SettingsPage(),
        overrides: testOverrides(prefs: prefs, repository: FakeRepository()),
      );
      expect(find.byKey(const ValueKey<String>('theme-button-settings')), findsOneWidget);
      final card = find.byKey(const ValueKey<String>('settings-theme-card'));
      await scrollTo(tester, card);
      expect(card, findsOneWidget);
      expect(find.text('外观与主题'), findsOneWidget);
      // pumpPage pins ThemeMode.dark, so the resolved system label is dark.
      expect(find.textContaining('当前：跟随系统 · 深色'), findsOneWidget);
      final openButton = find.byKey(const ValueKey<String>('settings-open-theme'));
      await scrollTo(tester, openButton);
      await tester.tap(openButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsOneWidget);
      await _tapInWorkbench(tester, 'theme-preset-obsidianNeon');
      expect(ThemeState.decode(prefs.getString(AppConstants.uiThemeKey)).preset, ThemePresetId.obsidianNeon);
      expect(find.textContaining('当前：霓虹黑曜'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('theme-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsNothing);
      // The settings entries that follow the appearance card are still reachable.
      await scrollTo(tester, find.byKey(const ValueKey<String>('settings-open-catalog')));
      expect(find.byKey(const ValueKey<String>('settings-open-catalog')), findsOneWidget);
    });

    testWidgets('detail header shows a theme button and keeps the trailing actions', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      await pumpPage(
        tester,
        child: const DetailHeader(
          title: '归一化模型详情 · 较长标题测试',
          subtitle: '模型 × 厂商矩阵 · 近 30 天对比',
          trailing: Icon(Icons.refresh_rounded, key: ValueKey<String>('custom-trailing')),
          below: RangeSelector(),
        ),
        overrides: testOverrides(prefs: prefs, repository: FakeRepository()),
      );
      expect(find.byKey(const ValueKey<String>('detail-back')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('custom-trailing')), findsOneWidget);
      final themeButton = find.byKey(const ValueKey<String>('theme-button-detail'));
      expect(themeButton, findsOneWidget);
      expect(find.byKey(const ValueKey<String>('range-today')), findsOneWidget);
      await tester.tap(themeButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsOneWidget);
    });

    testWidgets('theme buttons appear on Harnesses and Models pages without overflow', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpTokenPulse(tester);
      await tester.tap(find.byKey(const ValueKey<String>('tab-1')));
      await tester.pumpAndSettle();
      final harnessesButton = find.byKey(const ValueKey<String>('theme-button-harnesses'));
      expect(harnessesButton, findsOneWidget);
      await tester.tap(harnessesButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('theme-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('tab-2')));
      await tester.pumpAndSettle();
      final modelsButton = find.byKey(const ValueKey<String>('theme-button-models'));
      expect(modelsButton, findsOneWidget);
      await tester.tap(modelsButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('theme-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('theme-workbench')), findsNothing);
    });
  });
}
