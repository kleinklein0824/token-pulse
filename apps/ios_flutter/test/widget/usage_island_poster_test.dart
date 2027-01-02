import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/app.dart';
import 'package:token_pulse/core/formatters/formatters.dart';
import 'package:token_pulse/data/models/common.dart';
import 'package:token_pulse/data/models/summary.dart';
import 'package:token_pulse/data/repository.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

/// Returns a distinct weekly summary for `range == '7d'` so the weekly poster
/// can be told apart from the day and month cards.
class _WeekAwareRepository extends FakeRepository {
  @override
  Future<RepositoryResult<SummaryResponse>> fetchSummary({
    String range = 'today',
    String? from,
    String? to,
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) async {
    if (range == '7d') {
      calls.add('summary');
      summaryRanges.add('7d');
      final base = results.summary();
      return RepositoryResult<SummaryResponse>(
        data: SummaryResponse(
          range: base.range,
          totals: const Aggregates(
            totalTokens: 6543210,
            inputTokens: 2000000,
            outputTokens: 543210,
            cacheReadTokens: 4000000,
            cacheWriteTokens: 200000,
            eventCount: 432,
            estimatedCostUsd: 8.66,
            cacheHitRate: 0.72,
            cacheSavingsUsd: 3.21,
          ),
          trend: base.trend,
          generatedAt: base.generatedAt,
        ),
        stale: false,
        fetchedAt: DateTime(2026, 3, 15, 10),
      );
    }
    return super.fetchSummary(
      range: range,
      from: from,
      to: to,
      harness: harness,
      model: model,
      vendor: vendor,
      device: device,
    );
  }
}

Future<FakeRepository> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) async {
  setPhoneViewport(tester, logicalSize: size);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final prefs = await mockPrefs();
  final repo = _WeekAwareRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: testOverrides(prefs: prefs, repository: repo),
      child: const TokenPulseApp(),
    ),
  );
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets(
    'summary poster template switches period, renders rankings and keeps receipt default',
    (tester) async {
      final repo = await _pump(tester);
      final baseOverviewCalls = repo.overviewRanges.length;
      final baseModelCalls = repo.modelOverviewRanges.length;
      final daySummary = results.summary();

      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();
      expect(find.text('用量日卡 · 今日'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('usage-island-template-receipt')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-template-summary')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-tab-week')),
        findsNothing,
      );
      // Opening the default receipt must not request poster rankings.
      expect(repo.overviewRanges.length, baseOverviewCalls);
      expect(repo.modelOverviewRanges.length, baseModelCalls);

      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-template-summary')),
      );
      await tester.pumpAndSettle();
      expect(find.text('用量周报 · 近 7 天'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('usage-island-tab-week')),
        findsOneWidget,
      );
      expect(repo.summaryRanges, contains('7d'));
      expect(repo.overviewRanges, contains('7d'));
      expect(repo.modelOverviewRanges, contains('7d'));
      expect(
        find.byKey(const ValueKey<String>('usage-island-poster-trend')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-top-harness')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-top-model')),
        findsOneWidget,
      );
      expect(find.text('TOP HARNESS'), findsOneWidget);
      expect(find.text('TOP MODEL'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('usage-island-tokens')),
          matching: find.text(formatCompact(6543210)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('usage-island-cost')),
          matching: find.text(formatUsd(8.66)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('usage-island-cache-hit')),
          matching: find.text(formatPercent(0.72)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('usage-island-cache-savings')),
          matching: find.text(formatUsd(3.21)),
        ),
        findsOneWidget,
      );
      // Top-3 lists expose harness display names and canonical models.
      expect(find.text('Claude Code'), findsWidgets);
      expect(find.text('claude-sonnet-4'), findsWidgets);

      // Month report queries the month-to-date window explicitly.
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-tab-month')),
      );
      await tester.pumpAndSettle();
      expect(find.text('用量月报 · 本月'), findsOneWidget);
      final now = DateTime.now();
      final monthStart = formatDate(DateTime(now.year, now.month, 1));
      expect(repo.modelOverviewRanges.last, 'custom');
      expect(repo.modelOverviewFroms.last, monthStart);
      expect(repo.modelOverviewTos.last, formatDate(now));
      expect(repo.overviewFroms.last, monthStart);
      expect(repo.overviewTos.last, formatDate(now));

      // Returning to the receipt template keeps the current month period and
      // restores the original day/month tabs (no week button in receipt mode).
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-template-receipt')),
      );
      await tester.pumpAndSettle();
      expect(find.text('用量月卡 · 本月'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('usage-island-tab-day')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-tab-week')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-tab-day')),
      );
      await tester.pumpAndSettle();
      expect(find.text('用量日卡 · 今日'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('usage-island-tokens')),
            )
            .data,
        formatCompact(daySummary.totals.totalTokens),
      );
    },
  );

  testWidgets(
    'summary poster renders on a 320px phone at 1.3x text without overflow',
    (tester) async {
      await _pump(tester, size: const Size(320, 568), textScale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-template-summary')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('usage-island-top-model')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-tab-month')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-collapse')),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
