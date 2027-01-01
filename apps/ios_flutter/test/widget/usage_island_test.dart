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

/// Returns a distinct month-to-date summary for `range == 'custom'` so the
/// day and month tabs can be told apart in assertions.
class _MonthAwareRepository extends FakeRepository {
  _MonthAwareRepository({required this.monthSummary});

  final RepositoryResult<SummaryResponse> monthSummary;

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
    if (range == 'custom') {
      calls.add('summary');
      summaryRanges.add(range);
      summaryHarnesses.add(harness);
      summaryFroms.add(from);
      summaryTos.add(to);
      return monthSummary;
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

RepositoryResult<SummaryResponse> _monthResult(int totalTokens, double cost) {
  final base = results.summary();
  return RepositoryResult<SummaryResponse>(
    data: SummaryResponse(
      range: base.range,
      totals: Aggregates(
        totalTokens: totalTokens,
        inputTokens: totalTokens ~/ 2,
        outputTokens: 4200,
        eventCount: 321,
        estimatedCostUsd: cost,
        cacheHitRate: 0.66,
      ),
      trend: base.trend,
      generatedAt: base.generatedAt,
    ),
    stale: false,
    fetchedAt: DateTime(2026, 3, 15, 10),
  );
}

void main() {
  testWidgets(
    'usage island opens as a top overlay, switches day/month and dismisses',
    (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final month = _monthResult(9876543, 12.34);
      final repo = _MonthAwareRepository(monthSummary: month);
      await tester.pumpWidget(
        ProviderScope(
          overrides: testOverrides(prefs: prefs, repository: repo),
          child: const TokenPulseApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Compact capsule sits in the top bar; the expanded card is not inline.
      expect(
        find.byKey(const ValueKey<String>('usage-island-compact')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-card')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-overlay')),
        findsNothing,
      );

      // Tapping the capsule opens the vertical top-layer overlay with blur.
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('usage-island-overlay')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-barrier')),
        findsOneWidget,
      );
      expect(find.text('用量日卡 · 今日'), findsOneWidget);
      final dayTokens = formatCompact(results.summary().totals.totalTokens);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('usage-island-tokens')),
            )
            .data,
        dayTokens,
      );

      // Month-to-date query is issued for the local calendar month.
      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month, 1);
      expect(repo.summaryRanges, contains('custom'));
      expect(repo.summaryFroms.last, formatDate(monthStart));
      expect(repo.summaryTos.last, formatDate(now));

      // Switch to the month card: distinct numbers and cost.
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-tab-month')),
      );
      await tester.pumpAndSettle();
      expect(find.text('用量月卡 · 本月'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('usage-island-tokens')),
            )
            .data,
        formatCompact(9876543),
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('usage-island-cost')),
            )
            .data,
        r'$12.34',
      );
      expect(find.textContaining(formatDate(monthStart)), findsOneWidget);

      // The overlay stays open until the user dismisses it.
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('usage-island-card')),
        findsOneWidget,
      );

      // Close with the collapse button, then reopen from the capsule.
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-collapse')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('usage-island-overlay')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-compact')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('usage-island-card')),
        findsOneWidget,
      );

      // Tapping the blurred barrier dismisses the overlay too.
      await tester.tapAt(const Offset(8, 300));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('usage-island-overlay')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-compact')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'usage island overlay covers the page and blocks navigation taps',
    (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: testOverrides(prefs: prefs, repository: FakeRepository()),
          child: const TokenPulseApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();
      // The overlay is the last child of the root Stack, above the Scaffold.
      final overlay = find.byKey(
        const ValueKey<String>('usage-island-overlay'),
      );
      expect(overlay, findsOneWidget);
      final overlayRect = tester.getRect(overlay);
      final screenSize =
          tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(overlayRect.width, screenSize.width);
      expect(overlayRect.height, screenSize.height);
      // Tapping the bottom tab bar area hits the barrier and dismisses instead.
      await tester.tap(
        find.byKey(const ValueKey<String>('tab-1')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('usage-island-overlay')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('overview-hero')),
        findsOneWidget,
      );
    },
  );

  testWidgets('usage island has no overflow on a 320px phone at 1.3x text', (
    tester,
  ) async {
    setPhoneViewport(tester, logicalSize: const Size(320, 568));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final prefs = await mockPrefs();
    final repo = _MonthAwareRepository(
      monthSummary: _monthResult(9876543, 12.34),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: testOverrides(prefs: prefs, repository: repo),
        child: const TokenPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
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
    expect(
      find.byKey(const ValueKey<String>('usage-island-compact')),
      findsOneWidget,
    );
  });
}
