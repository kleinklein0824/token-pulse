import 'package:fl_chart/fl_chart.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/models/summary.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/features/harnesses/harness_detail_page.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

RepositoryResult<SummaryResponse> harnessSummary({bool stale = false, DateTime? fetchedAt}) => RepositoryResult<SummaryResponse>(
      data: SummaryResponse.fromJson(summaryJson(totalTokens: 76800, estimatedCostUsd: 0.90, cacheReadTokens: 48000, inputTokens: 18000, outputTokens: 4800, eventCount: 20)),
      stale: stale,
      fetchedAt: fetchedAt ?? DateTime(2026, 3, 15, 10),
    );

void main() {
  Future<FakeRepository> pumpDetail(
    WidgetTester tester, {
    String harnessId = 'claude-code',
    FakeRepository? repository,
  }) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = repository ?? FakeRepository(harnessSummary: harnessSummary());
    await pumpPage(
      tester,
      child: HarnessDetailPage(harnessId: harnessId),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );
    return repo;
  }

  testWidgets('renders harness summary, model/vendor distribution and cross-vendor matrix', (tester) async {
    final repo = await pumpDetail(tester);

    expect(find.text('Claude Code'), findsOneWidget);
    // Online device for claude-code comes from /devices.
    expect(find.text('在线设备：MacBook Pro 16'), findsOneWidget);
    expect(textOf(tester, find.byKey(const ValueKey<String>('harness-detail-tokens'))), '76.8K');
    expect(find.text('76,800 tokens · 20 次调用'), findsOneWidget);
    // Shown in the hero and again in the metric strip.
    expect(find.text('\$0.90'), findsWidgets);
    expect(repo.summaryHarnesses, contains('claude-code'));
    expect(repo.summaryRanges.last, 'today');

    // Model distribution (from /matrix/harness-overview).
    await scrollTo(tester, find.text('模型分布'));
    expect(find.text('claude-sonnet-4'), findsOneWidget);
    expect(find.text('claude-opus-4'), findsOneWidget);
    expect(find.text('50,000 tokens · \$0.60'), findsOneWidget);
    expect(find.text('26,800 tokens · \$0.30'), findsOneWidget);

    // Vendor distribution.
    await scrollTo(tester, find.text('厂商分布'));
    expect(find.text('anthropic'), findsWidgets);
    expect(find.text('76,800 tokens · \$0.90 · 20 次'), findsOneWidget);
    expect(find.text('官方'), findsWidgets);

    // Cross-vendor comparison defaults to the first model, scoped to this harness.
    await scrollTo(tester, find.text('跨厂商对比'));
    expect(find.text('claude-sonnet-4 · 仅统计本 Harness 内调用'), findsOneWidget);
    expect(repo.modelVendorModels, ['claude-sonnet-4']);
    expect(repo.modelVendorHarnesses, ['claude-code']);
    await scrollTo(tester, find.byType(BarChart));
    expect(find.byType(BarChart), findsOneWidget);
    expect(find.text('anthropic'), findsWidgets);
    expect(find.text('openrouter'), findsWidgets);
    expect(find.text('聚合平台'), findsOneWidget);
    expect(find.text('中转站'), findsOneWidget);
    // 49,500 tokens · Cache 64.0% · $3.20/M and the null effective cost renders as an em dash.
    expect(find.text('49,500 tokens · Cache 64.0% · \$3.20/M'), findsOneWidget);
    expect(find.text('27,000 tokens · Cache 64.0% · —'), findsOneWidget);
    expect(find.text('13,500 tokens · Cache 64.0% · \$1.05/M'), findsOneWidget);
    expect(find.text('55.0%'), findsOneWidget);
    expect(find.text('30.0%'), findsOneWidget);
    expect(find.text('15.0%'), findsOneWidget);
  });

  testWidgets('selecting another model refetches the cross-vendor matrix for it', (tester) async {
    final repo = await pumpDetail(tester);
    expect(repo.modelVendorModels, ['claude-sonnet-4']);

    await scrollTo(tester, find.text('claude-opus-4'));
    await tester.tap(find.text('claude-opus-4'));
    await tester.pumpAndSettle();

    expect(repo.modelVendorModels, ['claude-sonnet-4', 'claude-opus-4']);
    expect(repo.modelVendorHarnesses, ['claude-code', 'claude-code']);
    await scrollTo(tester, find.text('claude-opus-4 · 仅统计本 Harness 内调用'));
    expect(find.text('claude-opus-4 · 仅统计本 Harness 内调用'), findsOneWidget);
  });

  testWidgets('switching range refetches summary, overview and vendors with the new range', (tester) async {
    final repo = await pumpDetail(tester);
    expect(repo.summaryRanges, ['today']);
    expect(repo.overviewRanges, ['today']);
    expect(repo.modelVendorRanges, ['today']);

    await tester.tap(find.byKey(const ValueKey<String>('range-7d')));
    await tester.pumpAndSettle();

    expect(repo.summaryRanges, ['today', '7d']);
    expect(repo.overviewRanges, ['today', '7d']);
    expect(repo.modelVendorRanges, ['today', '7d']);
    expect(find.text('每日趋势'), findsOneWidget);
    expect(find.text('近 7 天'), findsWidgets);
  });

  testWidgets('offline harness summary shows the stale banner and cached tokens', (tester) async {
    final base = FakeRepository();
    final stale = FakeRepository(
      summary: RepositoryResult<SummaryResponse>(data: base.summary.data, stale: true, fetchedAt: DateTime(2026, 3, 15, 9, 30)),
      harnessSummary: harnessSummary(stale: true, fetchedAt: DateTime(2026, 3, 15, 9, 30)),
    );
    await pumpDetail(tester, repository: stale);

    expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
    expect(find.textContaining('最后同步：'), findsOneWidget);
    expect(textOf(tester, find.byKey(const ValueKey<String>('harness-detail-tokens'))), '76.8K');
  });

  testWidgets('missing harness data shows empty distribution hints instead of crashing', (tester) async {
    final base = FakeRepository();
    final empty = FakeRepository(
      harnessSummary: harnessSummary(),
      overview: RepositoryResult<HarnessOverviewResponse>(
        data: HarnessOverviewResponse(
          range: base.overview.data.range,
          overall: base.overview.data.overall,
          harnesses: const <HarnessOverviewItem>[],
        ),
        stale: false,
        fetchedAt: DateTime(2026, 3, 15, 10),
      ),
    );
    await pumpDetail(tester, harnessId: 'claude-code', repository: empty);

    await scrollTo(tester, find.text('模型分布'));
    expect(find.text('该 Harness 在所选范围内没有模型分布数据'), findsOneWidget);
    await scrollTo(tester, find.text('厂商分布'));
    expect(find.text('该 Harness 在所选范围内没有厂商分布数据'), findsOneWidget);
    await scrollTo(tester, find.text('暂无可对比的模型'));
    expect(find.text('暂无可对比的模型'), findsOneWidget);
    expect(empty.modelVendorModels, isEmpty);
  });

  testWidgets('summary error offers retry and pull-to-refresh reloads every query', (tester) async {
    final repo = FakeRepository(harnessSummary: harnessSummary());
    repo.summaryError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpDetail(tester, repository: repo);
    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('服务器内部错误'), findsOneWidget);

    repo.summaryError = null;
    await scrollTo(tester, find.text('重试'));
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(textOf(tester, find.byKey(const ValueKey<String>('harness-detail-tokens'))), '76.8K');

    // Scroll back to the top so the RefreshIndicator can be pulled.
    await tester.drag(find.byKey(const ValueKey<String>('harness-detail-list')), const Offset(0, 900));
    await tester.pumpAndSettle();
    final summaryCalls = repo.summaryRanges.length;
    final overviewCalls = repo.overviewRanges.length;
    await tester.fling(find.byKey(const ValueKey<String>('harness-detail-list')), const Offset(0, 360), 1200);
    await tester.pumpAndSettle();
    expect(repo.summaryRanges.length, summaryCalls + 1);
    expect(repo.overviewRanges.length, overviewCalls + 1);
    expect(repo.summaryHarnesses.last, 'claude-code');
  });
}
