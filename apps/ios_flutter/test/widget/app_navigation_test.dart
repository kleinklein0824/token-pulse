import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/app.dart';
import 'package:token_pulse/core/theme/app_theme.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

const String sonnet = 'claude-sonnet-4';

void main() {
  Future<FakeRepository> pumpApp(WidgetTester tester, {FakeRepository? repository}) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = repository ?? FakeRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(prefs: prefs, repository: repo),
        child: const TokenPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    return repo;
  }

  testWidgets('bottom tab bar switches between the four tabs and keeps the shell alive', (tester) async {
    final repo = await pumpApp(tester);

    // Starts on the Overview tab.
    expect(find.byKey(const ValueKey<String>('overview-list')), findsOneWidget);
    expect(find.text('今日用量总览 · 实时监测'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey<String>('tab-$i')), findsOneWidget);
    }
    // The Overview page header and the first tab both read 概览.
    expect(find.text('概览'), findsWidgets);
    expect(find.text('设置'), findsOneWidget);

    // Tab 2: Harnesses ranking.
    await tester.tap(find.byKey(const ValueKey<String>('tab-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('harnesses-list')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('harness-rank-claude-code')), findsOneWidget);

    // Tab 3: Models × Vendors list.
    await tester.tap(find.byKey(const ValueKey<String>('tab-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('models-list')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('model-card-$sonnet')), findsOneWidget);

    // Tab 4: Settings & Devices.
    await tester.tap(find.byKey(const ValueKey<String>('tab-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('settings-list')), findsOneWidget);
    expect(find.text('设置与设备'), findsOneWidget);

    // Back to the first tab; its state was kept alive.
    await tester.tap(find.byKey(const ValueKey<String>('tab-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('overview-list')), findsOneWidget);
    expect(repo.summaryRanges.where((r) => r == 'today').length, 1);
  });

  testWidgets('tapping a harness pill pushes /harnesses/:id and back returns to the tab', (tester) async {
    final repo = await pumpApp(tester);

    final pill = find.byKey(const ValueKey<String>('overview-harness-pill-claude-code'));
    await scrollTo(tester, pill);
    await tester.tap(pill);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('harness-detail-list')), findsOneWidget);
    expect(find.text('Claude Code'), findsWidgets);
    expect(repo.summaryHarnesses, contains('claude-code'));
    expect(find.byKey(const ValueKey<String>('tab-0')), findsNothing, reason: 'detail route is full-screen');

    await tester.tap(find.byKey(const ValueKey<String>('detail-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('overview-list')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('harness-detail-list')), findsNothing);
  });

  testWidgets('tapping a model card pushes /models/:canonicalModel with encoded names', (tester) async {
    final repo = await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey<String>('tab-2')));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey<String>('model-card-$sonnet'));
    await scrollTo(tester, card);
    await tester.tap(card);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('vendor-matrix-list')), findsOneWidget);
    expect(find.text('跨厂商对比矩阵 · 今日'), findsOneWidget);
    expect(repo.modelVendorModels, [sonnet]);
    expect(find.byKey(const ValueKey<String>('vendor-card-anthropic')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('detail-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('models-list')), findsOneWidget);
  });

  testWidgets('settings opens the catalog editor as a full-screen route and back returns to settings', (tester) async {
    final repo = await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey<String>('tab-3')));
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey<String>('settings-open-catalog'));
    await scrollTo(tester, open);
    await tester.tap(open);
    await tester.pumpAndSettle();

    expect(find.text('Catalog 配置'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('catalog-save')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('settings-list')), findsNothing);
    expect(repo.catalogCalls, greaterThanOrEqualTo(1));

    await tester.tap(find.byKey(const ValueKey<String>('detail-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('settings-list')), findsOneWidget);
  });

  testWidgets('harnesses ranking card opens /projects full-screen and projects-back returns to the tab', (tester) async {
    final repo = await pumpApp(tester);

    await tester.tap(find.byKey(const ValueKey<String>('tab-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('harnesses-list')), findsOneWidget);

    final viewAll = find.byKey(const ValueKey<String>('projects-view-all'));
    await scrollTo(tester, viewAll);
    expect(find.byKey(const ValueKey<String>('project-ranking-card')), findsOneWidget);
    await tester.tap(viewAll);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('projects-list')), findsOneWidget);
    expect(find.text('项目效率排行'), findsOneWidget);
    expect(find.text('项目排行'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('harnesses-list')), findsNothing);
    expect(find.byKey(const ValueKey<String>('tab-0')), findsNothing, reason: 'projects route is full-screen');
    // The projects provider is shared with the ranking card, so opening the page reuses the loaded data.
    expect(repo.projectsCalls, 1);
    expect(repo.projectsRanges, ['today']);

    await tester.tap(find.byKey(const ValueKey<String>('projects-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('harnesses-list')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('projects-list')), findsNothing);
    expect(find.byKey(const ValueKey<String>('tab-1')), findsOneWidget);
    expect(repo.projectsCalls, 1);
  });

  testWidgets('theme follows ThemeMode.system for light and dark', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(prefs: prefs, repository: repo),
        child: const TokenPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);
    expect(app.theme?.brightness, Brightness.light);
    expect(app.darkTheme?.brightness, Brightness.dark);
    expect(AppTheme.light().brightness, Brightness.light);
    expect(AppTheme.dark().brightness, Brightness.dark);
  });
}