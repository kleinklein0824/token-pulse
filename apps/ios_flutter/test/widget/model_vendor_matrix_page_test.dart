import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/model_vendors.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/models/model_vendor_matrix_page.dart';
import 'package:token_pulse/providers/data_providers.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('ModelVendorMatrixPage compares vendors with chart, share, cache and effective cost', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(
      tester,
      child: const ModelVendorMatrixPage(canonicalModel: 'claude-sonnet-4'),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );

    expect(repo.modelVendorModels, ['claude-sonnet-4']);
    expect(repo.modelVendorRanges, ['today']);

    // Header + overall card
    expect(find.text('claude-sonnet-4'), findsOneWidget);
    expect(find.text('跨厂商对比矩阵 · 今日'), findsOneWidget);
    expect(find.text('claude'), findsOneWidget);
    expect(find.text('3 家厂商'), findsOneWidget);
    expect(find.text('30 次调用'), findsOneWidget);
    expect(find.text('90K'), findsOneWidget);
    expect(find.text('90,000 tokens'), findsOneWidget);
    expect(find.text('\$1.10'), findsOneWidget);
    expect(find.text('62.0%'), findsOneWidget);

    // Stacked vendor chart
    await scrollTo(tester, find.byKey(const ValueKey<String>('vendor-matrix-chart')));
    expect(find.text('按厂商 Token 构成'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vendor-matrix-chart')), findsOneWidget);
    final barChart = tester.widget<BarChart>(find.byType(BarChart));
    expect(barChart.data.barGroups.length, 3);
    for (final group in barChart.data.barGroups) {
      expect(group.barRods.length, 1);
      final stack = group.barRods.single.rodStackItems;
      expect(stack.length, 4, reason: 'each vendor stacks input / output / cache_read / cache_write');
      var cursor = 0.0;
      for (final item in stack) {
        expect(item.fromY, cursor);
        expect(item.toY, greaterThanOrEqualTo(cursor));
        cursor = item.toY;
      }
      expect(group.barRods.single.toY, cursor);
    }
    // Sorted by total tokens: anthropic 49.5K, openrouter 27K, deepseek-relay 13.5K
    expect(find.text('输入'), findsOneWidget);
    expect(find.text('输出'), findsOneWidget);
    expect(find.text('Cache 读'), findsOneWidget);
    expect(find.text('Cache 写'), findsOneWidget);

    // Vendor comparison cards
    await scrollTo(tester, find.byKey(const ValueKey<String>('vendor-card-anthropic')));
    expect(find.text('厂商对比'), findsOneWidget);
    expect(find.text('3 家厂商 · Token 占比 / Cache 命中率 / 等效每百万 Token 成本'), findsOneWidget);

    final anthropic = find.byKey(const ValueKey<String>('vendor-card-anthropic'));
    expect(anthropic, findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('anthropic')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('官方')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('55.0%')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('49.5K')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('49,500')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('\$0.60')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('64.0%')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('16 次')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('来源 Harness')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('Claude Code')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('Codex CLI')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey<String>('vendor-effective-cost-anthropic')), matching: find.text('\$3.20/M')),
      findsOneWidget,
    );

    await scrollTo(tester, find.byKey(const ValueKey<String>('vendor-card-openrouter')));
    final openrouter = find.byKey(const ValueKey<String>('vendor-card-openrouter'));
    expect(find.descendant(of: openrouter, matching: find.text('聚合平台')), findsOneWidget);
    expect(find.descendant(of: openrouter, matching: find.text('30.0%')), findsOneWidget);
    expect(find.descendant(of: openrouter, matching: find.text('27K')), findsOneWidget);
    expect(find.descendant(of: openrouter, matching: find.text('\$0.35')), findsOneWidget);
    // effective_cost_per_mtok == null must render as an em dash, never 0 or NaN
    expect(
      find.descendant(of: find.byKey(const ValueKey<String>('vendor-effective-cost-openrouter')), matching: find.text('—')),
      findsOneWidget,
    );

    await scrollTo(tester, find.byKey(const ValueKey<String>('vendor-card-deepseek-relay')));
    final relay = find.byKey(const ValueKey<String>('vendor-card-deepseek-relay'));
    expect(find.descendant(of: relay, matching: find.text('中转站')), findsOneWidget);
    expect(find.descendant(of: relay, matching: find.text('15.0%')), findsOneWidget);
    expect(find.descendant(of: relay, matching: find.text('13.5K')), findsOneWidget);
    expect(find.descendant(of: relay, matching: find.text('\$0.15')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey<String>('vendor-effective-cost-deepseek-relay')), matching: find.text('\$1.05/M')),
      findsOneWidget,
    );
    expect(find.textContaining('等效每百万 Token 成本 = 估算花费 / 总 Token × 1,000,000'), findsOneWidget);
  });

  testWidgets('ModelVendorMatrixPage range selector refetches with the new range', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(
      tester,
      child: const ModelVendorMatrixPage(canonicalModel: 'claude-sonnet-4'),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );

    await tester.tap(find.byKey(const ValueKey<String>('range-7d')));
    await tester.pumpAndSettle();
    expect(repo.modelVendorRanges, ['today', '7d']);
    expect(repo.modelVendorModels, ['claude-sonnet-4', 'claude-sonnet-4']);
    expect(find.text('跨厂商对比矩阵 · 近 7 天'), findsOneWidget);
  });

  testWidgets('ModelVendorMatrixPage shows empty state when no vendors exist', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final json = modelVendorsJson();
    final empty = ModelVendorsResponse.fromJson(<String, dynamic>{...json, 'vendors': <Map<String, dynamic>>[]});
    final repo = FakeRepository(
      modelVendors: RepositoryResult(data: empty, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    await pumpPage(
      tester,
      child: const ModelVendorMatrixPage(canonicalModel: 'claude-sonnet-4'),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );

    expect(find.text('暂无厂商数据'), findsOneWidget);
    expect(find.text('该模型在所选时间范围内没有可对比的厂商记录'), findsOneWidget);
    expect(find.byType(BarChart), findsNothing);
  });

  testWidgets('ModelVendorMatrixPage shows offline banner for stale cache', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      modelVendors: RepositoryResult(data: results.modelVendors(), stale: true, fetchedAt: DateTime(2026, 3, 15, 9, 30)),
    );
    await pumpPage(
      tester,
      child: const ModelVendorMatrixPage(canonicalModel: 'claude-sonnet-4'),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );

    expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
    expect(find.textContaining('03-15 09:30'), findsOneWidget);
  });

  testWidgets('ModelVendorMatrixPage shows error state and retries', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository()..modelVendorsError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(
      tester,
      child: const ModelVendorMatrixPage(canonicalModel: 'claude-sonnet-4'),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('服务器内部错误'), findsOneWidget);
    expect(find.byType(BarChart), findsNothing);

    repo.modelVendorsError = null;
    final before = repo.modelVendorModels.length;
    await tester.tap(find.text('重试'));
    // Avoid pumpAndSettle here: the page-frame glaze sweep is a finite 2.6s
    // animation, and settling it would also advance Riverpod's automatic
    // error-retry backoff, making the call count nondeterministic.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey<String>('vendor-matrix-chart')), findsOneWidget);
    expect(repo.modelVendorModels.length, greaterThan(before));
  });

  testWidgets('ModelVendorsQuery family keys distinguish range and harness', (tester) async {
    const a = ModelVendorsQuery(canonicalModel: 'm', range: 'today');
    const b = ModelVendorsQuery(canonicalModel: 'm', range: '7d');
    const c = ModelVendorsQuery(canonicalModel: 'm', range: 'today', harness: 'codex');
    expect(a, isNot(b));
    expect(a, isNot(c));
    expect(a, const ModelVendorsQuery(canonicalModel: 'm', range: 'today'));
    expect(a.hashCode, const ModelVendorsQuery(canonicalModel: 'm', range: 'today').hashCode);
  });
}