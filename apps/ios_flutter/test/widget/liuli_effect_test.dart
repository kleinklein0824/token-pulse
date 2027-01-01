import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/app.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/theme/liuli_style.dart';
import 'package:token_pulse/features/settings/settings_page.dart';
import 'package:token_pulse/widgets/rim_wave.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  test(
    'liuli styles resolve distinct palettes and parse stored ids safely',
    () {
      const Color base = Color(0xFF2DD4BF);
      const Color secondary = Color(0xFF60A5FA);
      final LiuliPalette liquid = resolveLiuliPalette(
        LiuliEffectStyle.liquid,
        base: base,
        secondary: secondary,
        isDark: true,
      );
      expect(liquid.primary, base);
      expect(liquid.secondary, secondary);

      final Set<int> primaries = <int>{};
      for (final LiuliEffectStyle style in LiuliEffectStyle.values.where(
        (LiuliEffectStyle s) => s.isEnabled,
      )) {
        final LiuliPalette palette = resolveLiuliPalette(
          style,
          base: base,
          secondary: secondary,
          isDark: true,
        );
        primaries.add(palette.primary.toARGB32());
        final List<Color> swatch = liuliSwatchColors(
          style,
          base: base,
          secondary: secondary,
          isDark: true,
        );
        expect(swatch.length, 3);
        expect(style.label, isNotEmpty);
        expect(style.description, isNotEmpty);
        expect(style.storageId, style.name);
        // Light mode stays legible: every swatch colour keeps visible alpha.
        for (final Color color in liuliSwatchColors(
          style,
          base: base,
          secondary: secondary,
          isDark: false,
        )) {
          expect(color.a, 1.0);
        }
      }
      expect(primaries.length, 5);
      expect(
        liuliSwatchColors(
          LiuliEffectStyle.off,
          base: base,
          secondary: secondary,
          isDark: true,
        ).length,
        2,
      );
      expect(LiuliEffectStyleX.fromId('aurora'), LiuliEffectStyle.aurora);
      expect(LiuliEffectStyleX.fromId('off'), LiuliEffectStyle.off);
      expect(LiuliEffectStyleX.fromId('unknown'), LiuliEffectStyle.liquid);
      expect(LiuliEffectStyleX.fromId(null), LiuliEffectStyle.liquid);
      expect(LiuliEffectStyle.off.isEnabled, isFalse);
    },
  );

  Future<SharedPreferences> pumpApp(
    WidgetTester tester, {
    Map<String, Object> values = const <String, Object>{},
  }) async {
    setPhoneViewport(tester);
    final SharedPreferences prefs = await mockPrefs(values);
    final FakeRepository repo = FakeRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(prefs: prefs, repository: repo),
        child: const TokenPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    return prefs;
  }

  testWidgets('settings 琉璃光效 card selects, persists, previews and turns off', (
    WidgetTester tester,
  ) async {
    final SharedPreferences prefs = await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey<String>('tab-3')));
    await tester.pumpAndSettle();
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('settings-liuli-card')),
    );
    expect(find.text('琉璃光效'), findsOneWidget);
    expect(find.text('当前：流光溢彩'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('settings-liuli-preview')),
      findsOneWidget,
    );

    final Finder auroraTile = find.byKey(
      const ValueKey<String>('settings-liuli-aurora'),
    );
    await scrollTo(tester, auroraTile);
    await tester.tap(auroraTile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(prefs.getString(AppConstants.uiLiuliKey), 'aurora');
    expect(find.text('当前：极光幻彩'), findsOneWidget);
    expect(find.byType(LiuliPreview), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The automatic preview dismisses itself after its one-shot lifetime.
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(LiuliPreview), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));

    // The explicit preview button replays the selected style.
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('settings-liuli-preview')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('settings-liuli-preview')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(LiuliPreview), findsOneWidget);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(LiuliPreview), findsNothing);
    await tester.pump(const Duration(milliseconds: 200));

    // Turning the effect off hides the preview button and stores 'off'.
    final Finder offTile = find.byKey(
      const ValueKey<String>('settings-liuli-off'),
    );
    await scrollTo(tester, offTile);
    await tester.tap(offTile);
    await tester.pumpAndSettle();
    expect(prefs.getString(AppConstants.uiLiuliKey), 'off');
    expect(find.text('当前：关闭光效'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('settings-liuli-preview')),
      findsNothing,
    );
    expect(find.byType(LiuliPreview), findsNothing);
  });

  testWidgets(
    'usage island overlay plays the stored liuli style and honours off',
    (WidgetTester tester) async {
      final SharedPreferences prefs = await pumpApp(
        tester,
        values: <String, Object>{AppConstants.uiLiuliKey: 'nebula'},
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const ValueKey<String>('screen-liuli-rim')),
        findsOneWidget,
      );
      expect(find.byType(CenterRimWave), findsOneWidget);
      final AppScreenRim rim = tester.widget<AppScreenRim>(
        find.byType(AppScreenRim),
      );
      expect(rim.style, LiuliEffectStyle.nebula);
      final CenterRimWave wave = tester.widget<CenterRimWave>(
        find.byType(CenterRimWave),
      );
      expect(wave.style, LiuliEffectStyle.nebula);

      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.byKey(const ValueKey<String>('screen-liuli-rim')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-collapse')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('tab-3')));
      await tester.pumpAndSettle();
      final Finder offTile = find.byKey(
        const ValueKey<String>('settings-liuli-off'),
      );
      await scrollTo(tester, offTile);
      await tester.tap(offTile);
      await tester.pumpAndSettle();
      expect(prefs.getString(AppConstants.uiLiuliKey), 'off');

      await tester.tap(find.byKey(const ValueKey<String>('tab-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('usage-island-overlay')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('screen-liuli-rim')),
        findsNothing,
      );
      expect(find.byType(CenterRimWave), findsNothing);
    },
  );

  testWidgets('settings liuli picker fits a 320px phone at 1.3x text scale', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320 * 2.0, 568 * 2.0);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final SharedPreferences prefs = await mockPrefs();
    final FakeRepository repo = FakeRepository();
    await pumpPage(
      tester,
      child: Builder(
        builder: (BuildContext context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.3)),
          child: const SettingsPage(),
        ),
      ),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('settings-liuli-card')),
    );
    expect(tester.takeException(), isNull);
    for (final LiuliEffectStyle style in LiuliEffectStyle.values) {
      await scrollTo(
        tester,
        find.byKey(ValueKey<String>('settings-liuli-${style.storageId}')),
      );
      expect(
        find.byKey(ValueKey<String>('settings-liuli-${style.storageId}')),
        findsOneWidget,
      );
    }
    final Finder solarTile = find.byKey(
      const ValueKey<String>('settings-liuli-solar'),
    );
    await scrollTo(tester, solarTile);
    await tester.tap(solarTile);
    await tester.pumpAndSettle();
    expect(prefs.getString(AppConstants.uiLiuliKey), 'solar');
    expect(tester.takeException(), isNull);
  });
}
