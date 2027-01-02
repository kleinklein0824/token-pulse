import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/app.dart';
import 'package:token_pulse/data/models/budget.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/overview/overview_page.dart';
import 'package:token_pulse/features/settings/settings_page.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

BudgetStatusResponse _status({BudgetLevel dayLevel = BudgetLevel.ok}) => BudgetStatusResponse(
      configured: true,
      hasLimits: true,
      tzOffsetMinutes: -420,
      day: BudgetPeriodStatus(
        period: 'day',
        spentTokens: 320000,
        spentUsd: 3.2,
        tokenLimit: 1000000,
        costLimitUsd: 10,
        tokenUsedPct: 32,
        costUsedPct: 32,
        usedPct: 32,
        level: dayLevel,
        projectedTokens: 500000,
        projectedUsd: 5,
      ),
      month: const BudgetPeriodStatus(
        period: 'month',
        spentTokens: 640000,
        spentUsd: 6.4,
        tokenLimit: 1000000,
        costLimitUsd: 10,
        tokenUsedPct: 64,
        costUsedPct: 64,
        usedPct: 64,
        level: BudgetLevel.ok,
        projectedTokens: 900000,
        projectedUsd: 9,
      ),
      burnRate: const BurnRateStatus(
        window15mTokens: 18000,
        window15mTokensPerMin: 1200,
        window15mUsdPerHour: 2.4,
        window60mTokens: 54000,
        window60mTokensPerMin: 900,
        window60mUsdPerHour: 1.8,
      ),
      spike: const BudgetSpikeStatus(
        enabled: true,
        multiplier: 3,
        active: false,
        currentTokensPerMin: 1200,
        baselineTokensPerMin: 400,
        ratio: 3,
      ),
    );

RepositoryResult<BudgetStatusResponse> _result(BudgetStatusResponse status) =>
    RepositoryResult<BudgetStatusResponse>(data: status, stale: false, fetchedAt: DateTime(2026, 3, 15, 10));

void main() {
  group('Overview hero budget strip', () {
    testWidgets('shows day/month progress and burn rate only when a budget limit is configured', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repo = FakeRepository(budgetStatus: _result(_status()));

      await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repo));

      expect(find.byKey(const ValueKey<String>('overview-hero')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('overview-budget-strip')), findsOneWidget);
      expect(textOf(tester, find.byKey(const ValueKey<String>('budget-hero-day-badge'))), '32%');
      expect(textOf(tester, find.byKey(const ValueKey<String>('budget-hero-month-badge'))), '64%');
      expect(find.byKey(const ValueKey<String>('budget-hero-day-bar')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('budget-hero-month-bar')), findsOneWidget);
      expect(find.text('预算守护'), findsOneWidget);
      expect(find.textContaining('1.2K tok/min'), findsOneWidget);
      expect(find.textContaining(r'$2.40/h'), findsOneWidget);
      // Existing hero content stays intact.
      expect(textOf(tester, find.byKey(const ValueKey<String>('overview-today-tokens'))), '128K');
      expect(textOf(tester, find.byKey(const ValueKey<String>('overview-today-cost'))), r'$1.23');
    });

    testWidgets('adds no budget UI when nothing is configured', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repo = FakeRepository();

      await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repo));

      expect(find.byKey(const ValueKey<String>('overview-hero')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('overview-budget-strip')), findsNothing);
      expect(find.text('预算守护'), findsNothing);
      expect(find.textContaining('tok/min'), findsNothing);
      expect(repo.budgetStatusCalls, 1);
    });
  });

  group('Settings budget entry', () {
    testWidgets('shows unconfigured summary and opens the budget editor route', (tester) async {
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

      await tester.tap(find.byKey(const ValueKey<String>('tab-3')));
      await tester.pumpAndSettle();

      final open = find.byKey(const ValueKey<String>('settings-open-budget'));
      await scrollTo(tester, open);
      expect(find.byKey(const ValueKey<String>('settings-budget-card')), findsOneWidget);
      expect(find.text('预算与预警设置'), findsOneWidget);
      expect(find.text('尚未配置预算限额与 Webhook 预警通知'), findsOneWidget);

      await tester.tap(open);
      await tester.pumpAndSettle();

      // Cloud mode: read-only status + admin key card, full-screen route.
      expect(find.byKey(const ValueKey<String>('budget-editor-loading')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('budget-access-card')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('settings-list')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('detail-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('settings-list')), findsOneWidget);
    });

    testWidgets('shows configured day/month percentages and burn rate summary', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repo = FakeRepository(budgetStatus: _result(_status()));

      await pumpPage(tester, child: const SettingsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

      final card = find.byKey(const ValueKey<String>('settings-budget-card'));
      await scrollTo(tester, card);
      expect(card, findsOneWidget);
      expect(find.text('今日预算 32% · 本月 64% · 烧钱 1.2K tok/min'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('settings-open-budget')), findsOneWidget);
    });
  });

  group('Usage island budget display', () {
    testWidgets('shows a compact progress line and an expanded budget section with day/month and burn rate', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repo = FakeRepository(budgetStatus: _result(_status(dayLevel: BudgetLevel.warning)));

      await tester.pumpWidget(
        ProviderScope(
          overrides: testOverrides(prefs: prefs, repository: repo),
          child: const TokenPulseApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('usage-island-compact')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('usage-island-compact-budget')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('usage-island-budget')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('usage-island-compact')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('usage-island-card')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('usage-island-budget')), findsOneWidget);
      expect(textOf(tester, find.byKey(const ValueKey<String>('usage-island-budget-day-badge'))), '32%');
      expect(textOf(tester, find.byKey(const ValueKey<String>('usage-island-budget-month-badge'))), '64%');
      expect(find.byKey(const ValueKey<String>('usage-island-burn')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('usage-island-card')),
          matching: find.textContaining('1.2K tok/min'),
        ),
        findsOneWidget,
      );
      // Existing island content is preserved.
      expect(find.byKey(const ValueKey<String>('usage-island-tokens')), findsOneWidget);
      expect(find.text('调用次数'), findsOneWidget);
    });

    testWidgets('keeps the island free of budget widgets when nothing is configured', (tester) async {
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

      expect(find.byKey(const ValueKey<String>('usage-island-compact')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('usage-island-compact-budget')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('usage-island-compact')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('usage-island-card')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('usage-island-budget')), findsNothing);
      expect(find.text('预算守护'), findsNothing);
    });
  });
}
