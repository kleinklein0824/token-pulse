import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/models/model_overview.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/harnesses/harnesses_page.dart';
import 'package:token_pulse/features/models/models_page.dart';
import 'package:token_pulse/features/overview/overview_page.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('Overview adds the four-metric token panel with reconciliation and definitions', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    final quartet = find.byKey(const ValueKey<String>('overview-metrics-quartet'));
    await scrollTo(tester, quartet);
    expect(quartet, findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('用量四指标')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('总输入 Tokens')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('总输出 Tokens')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('Cache 读取 Tokens')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('Cache 写入 Tokens')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('overview-metric-input')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('overview-metric-output')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('overview-metric-cacheRead')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('overview-metric-cacheWrite')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('30,000 tokens')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('8,000 tokens')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('60,000 tokens')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('4,000 tokens')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('四项合计')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('102,000')), findsWidgets);
    expect(find.descendant(of: quartet, matching: find.text('128,000')), findsWidgets);
    expect(find.descendant(of: quartet, matching: find.text('差额 26,000 tokens（未分类 / 未细分部分）')), findsOneWidget);
    expect(find.descendant(of: quartet, matching: find.text('提示侧（输入含缓存读写）94,000 tokens')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('overview-metric-info-input')));
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey<String>('overview-metric-dialog-input'));
    expect(dialog, findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.textContaining('不包含 Cache 读取与 Cache 写入')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('overview-metric-info-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('overview-metric-dialog-input')), findsNothing);
  });

  testWidgets('Overview shows per-hour cache hit-rate bars with tappable detail', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    final card = find.byKey(const ValueKey<String>('overview-cache-rate-card'));
    await scrollTo(tester, card);
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('每小时 Cache 命中率')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('平均 66.7%')), findsOneWidget);
    final savings = find.byKey(const ValueKey<String>('overview-cache-savings'));
    expect(savings, findsOneWidget);
    expect(find.descendant(of: savings, matching: find.text('缓存已节省')), findsOneWidget);
    expect(find.descendant(of: savings, matching: find.text(r'$0.75')), findsOneWidget);
    expect(find.descendant(of: savings, matching: find.text('按输入价差估算')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cache-rate-bar-2026-03-15T00')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('cache-rate-bar-2026-03-15T03')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('cache-rate-bar-2026-03-15T00')));
    await tester.pumpAndSettle();
    final selected = find.byKey(const ValueKey<String>('cache-rate-selected'));
    expect(find.descendant(of: selected, matching: find.text('2026-03-15 00:00')), findsOneWidget);
    expect(find.descendant(of: selected, matching: find.text('命中率 66.7%')), findsOneWidget);
    expect(find.descendant(of: selected, matching: find.text('读取 1.9K / 提示侧 2.9K')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('cache-rate-bar-2026-03-15T03')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: selected, matching: find.text('2026-03-15 03:00')), findsOneWidget);
    expect(find.descendant(of: selected, matching: find.text('读取 2.9K / 提示侧 4.3K')), findsOneWidget);
  });

  testWidgets('Overview adds a top-models ranking panel without touching existing cards', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    final card = find.byKey(const ValueKey<String>('overview-top-models-card'));
    await scrollTo(tester, card);
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('模型用量排行')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('4 个模型')), findsOneWidget);
    const sonnet = 'claude-sonnet-4';
    final first = find.byKey(const ValueKey<String>('overview-top-model-$sonnet'));
    final second = find.byKey(const ValueKey<String>('overview-top-model-claude-opus-4'));
    expect(first, findsOneWidget);
    expect(second, findsOneWidget);
    expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(second).dy));
    expect(find.descendant(of: first, matching: find.text(sonnet)), findsOneWidget);
    expect(find.descendant(of: first, matching: find.text('74K tokens')), findsOneWidget);
    expect(find.descendant(of: first, matching: find.text(r'57.8% · $0.75')), findsOneWidget);
    expect(find.descendant(of: second, matching: find.text('26.8K tokens')), findsOneWidget);
  });

  testWidgets('Harnesses adds a share composition panel and keeps the ranking intact', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    final card = find.byKey(const ValueKey<String>('harnesses-share-card'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Harness 用量构成')), findsOneWidget);
    final first = find.byKey(const ValueKey<String>('harnesses-share-card-item-0'));
    final second = find.byKey(const ValueKey<String>('harnesses-share-card-item-1'));
    final third = find.byKey(const ValueKey<String>('harnesses-share-card-item-2'));
    expect(find.descendant(of: first, matching: find.text('Claude Code')), findsOneWidget);
    expect(find.descendant(of: first, matching: find.text('60.0%')), findsOneWidget);
    expect(find.descendant(of: second, matching: find.text('Codex CLI')), findsOneWidget);
    expect(find.descendant(of: second, matching: find.text('30.0%')), findsOneWidget);
    expect(find.descendant(of: third, matching: find.text('Gemini CLI')), findsOneWidget);
    expect(find.descendant(of: third, matching: find.text('10.0%')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('harness-rank-claude-code')), findsOneWidget);
  });

  testWidgets('Models adds share composition panels for both model and vendor perspectives', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    const sonnet = 'claude-sonnet-4';
    final modelCard = find.byKey(const ValueKey<String>('models-share-card'));
    expect(modelCard, findsOneWidget);
    expect(find.descendant(of: modelCard, matching: find.text('模型用量构成')), findsOneWidget);
    final first = find.byKey(const ValueKey<String>('models-share-card-item-0'));
    expect(find.descendant(of: first, matching: find.text(sonnet)), findsOneWidget);
    expect(find.descendant(of: first, matching: find.text('57.8%')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('model-card-$sonnet')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('models-view-vendor')));
    await tester.pumpAndSettle();
    final vendorCard = find.byKey(const ValueKey<String>('vendors-share-card'));
    expect(vendorCard, findsOneWidget);
    expect(find.descendant(of: vendorCard, matching: find.text('厂商用量构成')), findsOneWidget);
    final vendorFirst = find.byKey(const ValueKey<String>('vendors-share-card-item-0'));
    expect(find.descendant(of: vendorFirst, matching: find.text('anthropic')), findsOneWidget);
    expect(find.descendant(of: vendorFirst, matching: find.text('60.0%')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('models-share-card')), findsNothing);
  });

  testWidgets('Share panels are hidden for empty responses', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final harnessJson = harnessOverviewJson();
    final harnessStripped = HarnessOverviewResponse.fromJson(<String, dynamic>{...harnessJson, 'harnesses': <Map<String, dynamic>>[]});
    final modelJson = modelOverviewJson();
    final modelStripped = ModelOverviewResponse.fromJson(<String, dynamic>{...modelJson, 'models': <Map<String, dynamic>>[]});
    final vendorJson = vendorOverviewJson();
    final vendorStripped = VendorOverviewResponse.fromJson(<String, dynamic>{...vendorJson, 'vendors': <Map<String, dynamic>>[]});
    final repo = FakeRepository(
      overview: RepositoryResult(data: harnessStripped, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
      modelOverview: RepositoryResult<ModelOverviewResponse>(data: modelStripped, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
      vendorOverview: RepositoryResult<VendorOverviewResponse>(data: vendorStripped, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    expect(find.byKey(const ValueKey<String>('harnesses-share-card')), findsNothing);
    expect(find.text('暂无 Harness 数据'), findsOneWidget);

    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    expect(find.byKey(const ValueKey<String>('models-share-card')), findsNothing);
    expect(find.text('暂无模型数据'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('models-view-vendor')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('vendors-share-card')), findsNothing);
    expect(find.text('暂无厂商数据'), findsOneWidget);
  });
}
