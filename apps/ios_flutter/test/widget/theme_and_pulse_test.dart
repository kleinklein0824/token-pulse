import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:token_pulse/core/theme/app_theme.dart';
import 'package:token_pulse/features/overview/overview_page.dart';
import 'package:token_pulse/widgets/gauge_ring.dart';
import 'package:token_pulse/widgets/pulse_trace.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  group('AppPalette design tokens', () {
    test('light Porcelain Frost palette matches the agreed tokens', () {
      const p = AppPalette.light;
      expect(p.backgroundGradient, const <Color>[Color(0xFFEEF3F7), Color(0xFFE4EEF4), Color(0xFFF4F7F2)]);
      expect(p.ink, const Color(0xFF0C1B26));
      expect(p.inkSecondary, const Color(0xFF4A5D6B));
      expect(p.accent, const Color(0xFF0A7F8C));
      expect(p.accentBright, const Color(0xFF12B5C4));
      expect(p.accentSecondary, const Color(0xFFE8492F));
      expect(p.success, const Color(0xFF1E8E6A));
      expect(p.warning, const Color(0xFFB87500));
      expect(p.danger, const Color(0xFFD93A2B));
      expect(p.glassFill, const Color(0xB8FFFFFF));
      expect(p.glassBorder, const Color(0xD9FFFFFF));
      expect(p.glassShadow, const Color(0x140E2A33));
      expect(p.chartSeries, const <Color>[Color(0xFF0E86A8), Color(0xFFF26A4B), Color(0xFF2FA37C), Color(0xFFE3A22B)]);
      expect(p.heatmapLevels.first, const Color(0xFFE3EBEE));
      expect(p.heatmapLevels.last, const Color(0xFF0A7F8C));
      expect(p.heatmapLevels, hasLength(5));
    });

    test('dark Obsidian Glass palette matches the agreed tokens', () {
      const p = AppPalette.dark;
      expect(p.backgroundGradient, const <Color>[Color(0xFF071016), Color(0xFF0A1A20), Color(0xFF081218)]);
      expect(p.ink, const Color(0xFFEAF6F8));
      expect(p.inkSecondary, const Color(0xFFA8BEC6));
      expect(p.accent, const Color(0xFF3FE0D0));
      expect(p.accentBright, const Color(0xFF56E8D6));
      expect(p.accentSecondary, const Color(0xFFFF7A63));
      expect(p.success, const Color(0xFF4ED6A6));
      expect(p.warning, const Color(0xFFFFC15A));
      expect(p.danger, const Color(0xFFFF6B5E));
      expect(p.glassFill, const Color(0x8F0F1E26));
      expect(p.glassBorder, const Color(0x24FFFFFF));
      expect(p.glassShadow, const Color(0x66000000));
      expect(p.chartSeries, const <Color>[Color(0xFF4FC3E8), Color(0xFFFF8A70), Color(0xFF4ED6A6), Color(0xFFFFC15A)]);
      expect(p.heatmapLevels.first, const Color(0xFF12242B));
      expect(p.heatmapLevels.last, const Color(0xFF56E8D6));
      expect(p.heatmapLevels, hasLength(5));
      // Vendor category colours stay distinct from the four series colours.
      expect(p.vendorColors.toSet().intersection(p.chartSeries.toSet()), isEmpty);
    });
  });

  group('AppTheme', () {
    test('light and dark themes carry the palette and solid-button contrast tokens', () {
      for (final entry in <(ThemeData, AppPalette)>[(AppTheme.light(), AppPalette.light), (AppTheme.dark(), AppPalette.dark)]) {
        final theme = entry.$1;
        final palette = entry.$2;
        expect(theme.extension<AppPalette>(), palette);
        expect(theme.colorScheme.primary, palette.accent);
        expect(theme.colorScheme.onPrimary, palette.onAccent);
        expect(theme.colorScheme.secondary, palette.accentSecondary);
        expect(theme.colorScheme.onSecondary, palette.onSecondary);
        expect(theme.colorScheme.surface, palette.surface);
        expect(theme.colorScheme.onSurface, palette.ink);
        expect(theme.filledButtonTheme.style?.backgroundColor?.resolve(<WidgetState>{}), palette.accent);
        expect(theme.filledButtonTheme.style?.foregroundColor?.resolve(<WidgetState>{}), palette.onAccent);
        expect(theme.filledButtonTheme.style?.minimumSize?.resolve(<WidgetState>{}), const Size(44, 46));
        // System font only — the text theme keeps the framework default family
        // for the current platform (no bundled font assets are introduced).
        final defaultTheme = ThemeData(brightness: theme.brightness, useMaterial3: true);
        expect(theme.textTheme.bodyMedium?.fontFamily, defaultTheme.textTheme.bodyMedium?.fontFamily);
        expect(theme.textTheme.bodyMedium?.fontFamily, isNot('Menlo'));
        expect(theme.textTheme.headlineSmall?.fontWeight, FontWeight.w700);
      }
    });
  });

  group('PulseTrace', () {
    testWidgets('describes its data points in semantics and draws a CustomPaint', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPage(
        tester,
        child: const Center(child: SizedBox(width: 300, child: PulseTrace(values: <double>[10, 40, 20, 80]))),
        overrides: <Override>[],
      );
      expect(find.byType(PulseTrace), findsOneWidget);
      expect(find.descendant(of: find.byType(PulseTrace), matching: find.byType(CustomPaint)), findsWidgets);
      expect(tester.getSemantics(find.byType(PulseTrace)).label, '脉冲趋势图：4 个数据点，峰值 80');
      handle.dispose();
    });

    testWidgets('empty data is announced and still paints without throwing', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPage(
        tester,
        child: const Center(child: SizedBox(width: 300, child: PulseTrace(values: <double>[]))),
        overrides: <Override>[],
      );
      expect(tester.getSemantics(find.byType(PulseTrace)).label, '脉冲趋势图：暂无数据');
      expect(tester.takeException(), isNull);
      handle.dispose();
    });

    testWidgets('honours reduced motion: one-shot draw and live breathing settle immediately', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(body: Center(child: SizedBox(width: 300, child: PulseTrace(values: <double>[1, 2, 3], animate: true, live: true)))),
          ),
        ),
      );
      // With disableAnimations the draw is at its final value and the live dot
      // does not repeat, so a bounded settle completes.
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      final paint = tester.widget<CustomPaint>(find.descendant(of: find.byType(PulseTrace), matching: find.byType(CustomPaint)).first);
      expect(paint.painter, isNotNull);
    });
  });

  group('GaugeRing', () {
    testWidgets('shows the tick-ring reading, caption and semantics', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPage(tester, child: const Center(child: GaugeRing(value: 0.64)), overrides: <Override>[]);
      expect(find.byType(GaugeRing), findsOneWidget);
      expect(find.text('64%'), findsOneWidget);
      expect(find.text('命中率'), findsOneWidget);
      expect(find.descendant(of: find.byType(GaugeRing), matching: find.byType(CustomPaint)), findsWidgets);
      expect(tester.getSemantics(find.byType(GaugeRing)).label, '命中率 64%');
      handle.dispose();
    });

    testWidgets('renders a dash when the rate is unavailable', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpPage(tester, child: const Center(child: GaugeRing(value: null)), overrides: <Override>[]);
      expect(find.text('—'), findsOneWidget);
      expect(tester.getSemantics(find.byType(GaugeRing)).label, '命中率 —');
      handle.dispose();
    });
  });

  group('Overview under both themes and larger text', () {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('renders hero, pulse trace and gauge in ${mode.name} mode', (tester) async {
        setPhoneViewport(tester);
        final prefs = await mockPrefs();
        await pumpPage(
          tester,
          child: const OverviewPage(),
          overrides: testOverrides(prefs: prefs, repository: FakeRepository()),
          themeMode: mode,
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        final context = tester.element(find.byKey(const ValueKey<String>('overview-list')));
        expect(Theme.of(context).brightness, mode == ThemeMode.dark ? Brightness.dark : Brightness.light);
        expect(context.palette.accent, mode == ThemeMode.dark ? AppPalette.dark.accent : AppPalette.light.accent);
        expect(find.byKey(const ValueKey<String>('overview-pulse-trace')), findsOneWidget);
        expect(textOf(tester, find.byKey(const ValueKey<String>('overview-today-tokens'))), '128K');
        final gauge = find.byType(GaugeRing);
        await scrollTo(tester, gauge);
        expect(gauge, findsOneWidget);
        expect(find.text('64%'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Overview lays out without overflow at 1.3x text scale', (tester) async {
      setPhoneViewport(tester);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final prefs = await mockPrefs();
      await pumpPage(
        tester,
        child: const OverviewPage(),
        overrides: testOverrides(prefs: prefs, repository: FakeRepository()),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      // Scroll through every lazy section so each one is laid out at 1.3x.
      final list = find.byKey(const ValueKey<String>('overview-list'));
      for (var i = 0; i < 8; i++) {
        await tester.drag(list, const Offset(0, -320));
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull, reason: 'no overflow after scroll step $i');
      }
      expect(find.byKey(const ValueKey<String>('overview-heatmap')), findsOneWidget);
    });
  });
}
