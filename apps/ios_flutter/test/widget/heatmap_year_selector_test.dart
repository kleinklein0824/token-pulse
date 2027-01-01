import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:token_pulse/data/models/heatmap.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/overview/overview_page.dart';
import 'package:token_pulse/providers/core_providers.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

class _YearAwareRepository extends FakeRepository {
  @override
  Future<RepositoryResult<HeatmapResponse>> fetchHeatmap({
    required int year,
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) async {
    heatmapCalls++;
    heatmapRequestedYears.add(year);
    return RepositoryResult<HeatmapResponse>(
      data: results.heatmap(year: year),
      stale: false,
      fetchedAt: DateTime(2026, 3, 15, 10),
    );
  }
}

void main() {
  testWidgets('heatmap year selector loads and shows a historical year', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repository = _YearAwareRepository();
    await pumpPage(
      tester,
      child: const OverviewPage(),
      overrides: <Override>[
        ...testOverrides(prefs: prefs, repository: repository),
        nowProvider.overrideWithValue(() => DateTime(2026, 3, 15, 10)),
      ],
    );
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const ValueKey<String>('overview-heatmap')));
    expect(find.byKey(const ValueKey<String>('heatmap-year-2026')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('heatmap-year-2025')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('heatmap-year-2024')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('heatmap-cell-2026-01-01')), findsOneWidget);
    expect(find.text('2026 年 · 累计 125K tokens · 活跃 4 天'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('heatmap-year-2025')));
    await tester.pumpAndSettle();

    expect(repository.heatmapRequestedYears, contains(2025));
    expect(find.byKey(const ValueKey<String>('heatmap-cell-2025-01-01')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('heatmap-cell-2026-01-01')), findsNothing);
    expect(find.text('2025 年 · 累计 125K tokens · 活跃 4 天'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('heatmap-year-2024')));
    await tester.pumpAndSettle();
    expect(repository.heatmapRequestedYears, contains(2024));
    expect(find.byKey(const ValueKey<String>('heatmap-cell-2024-01-01')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
