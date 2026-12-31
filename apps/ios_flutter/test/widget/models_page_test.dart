import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/model_overview.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/models/models_page.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('ModelsPage shows exact model totals with real vendor splits', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('Models × Vendors'), findsOneWidget);
    expect(find.text('按模型统一统计 · 按厂商拆分 · 今日'), findsOneWidget);
    expect(find.text('归一化模型'), findsOneWidget);
    expect(find.text('4 个 canonical_model · 汇总 128K tokens'), findsOneWidget);
    expect(repo.modelOverviewRanges, ['today']);
    expect(repo.modelVendorModels, isEmpty, reason: 'list page must not call the per-model endpoint');

    // Order by exact total tokens: sonnet (74K) > claude-opus-4 (26.8K) > gpt-5.2 (14.4K) > gemini-2.5-pro (12.8K)
    final sonnet = find.byKey(const ValueKey<String>('model-card-claude-sonnet-4'));
    final opus = find.byKey(const ValueKey<String>('model-card-claude-opus-4'));
    final gpt = find.byKey(const ValueKey<String>('model-card-gpt-5.2'));
    final gemini = find.byKey(const ValueKey<String>('model-card-gemini-2.5-pro'));
    expect(sonnet, findsOneWidget);
    expect(opus, findsOneWidget);
    expect(gpt, findsOneWidget);
    expect(gemini, findsOneWidget);
    expect(tester.getTopLeft(sonnet).dy, lessThan(tester.getTopLeft(opus).dy));
    expect(tester.getTopLeft(opus).dy, lessThan(tester.getTopLeft(gpt).dy));
    expect(tester.getTopLeft(gpt).dy, lessThan(tester.getTopLeft(gemini).dy));

    // Claude Sonnet 4: claude-code (50K, $0.60) + codex (24K, $0.15) => 74K, $0.75.
    // Exact vendors: anthropic (50K, 68%) + openrouter (24K, 32%) — NOT codex's openai/openrouter union.
    expect(find.descendant(of: sonnet, matching: find.text('74K')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text(r'$0.75')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('2 家厂商')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('2 个 Harness')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('claude')), findsOneWidget);

    final anthropicChip = find.byKey(const ValueKey<String>('model-vendor-claude-sonnet-4-anthropic'));
    expect(anthropicChip, findsOneWidget);
    expect(find.descendant(of: anthropicChip, matching: find.text('anthropic')), findsOneWidget);
    expect(find.descendant(of: anthropicChip, matching: find.text('50K')), findsOneWidget);
    expect(find.descendant(of: anthropicChip, matching: find.text('68%')), findsOneWidget);
    final openrouterChip = find.byKey(const ValueKey<String>('model-vendor-claude-sonnet-4-openrouter'));
    expect(openrouterChip, findsOneWidget);
    expect(find.descendant(of: openrouterChip, matching: find.text('openrouter')), findsOneWidget);
    expect(find.descendant(of: openrouterChip, matching: find.text('24K')), findsOneWidget);
    expect(find.descendant(of: openrouterChip, matching: find.text('32%')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('model-vendor-claude-sonnet-4-openai')), findsNothing);

    // claude-opus-4: only anthropic via claude-code (26.8K, $0.30)
    // The total appears twice: the model headline and its single vendor chip.
    expect(find.descendant(of: opus, matching: find.text('26.8K')), findsWidgets);
    expect(find.descendant(of: opus, matching: find.text(r'$0.30')), findsOneWidget);
    expect(find.descendant(of: opus, matching: find.text('1 家厂商')), findsOneWidget);
    expect(find.descendant(of: opus, matching: find.text('1 个 Harness')), findsOneWidget);

    // gpt-5.2: only openai via codex (14.4K, $0.10) — the old upper bound wrongly said 2 vendors.
    expect(find.descendant(of: gpt, matching: find.text('gpt-5.2')), findsOneWidget);
    expect(find.descendant(of: gpt, matching: find.text('14.4K')), findsWidgets);
    expect(find.descendant(of: gpt, matching: find.text(r'$0.10')), findsOneWidget);
    expect(find.descendant(of: gpt, matching: find.text('1 家厂商')), findsOneWidget);
    expect(find.descendant(of: gpt, matching: find.text('gpt')), findsOneWidget);

    // gemini-2.5-pro: only google via gemini-cli (12.8K, $0.08)
    await scrollTo(tester, gemini);
    expect(find.descendant(of: gemini, matching: find.text('gemini-2.5-pro')), findsOneWidget);
    expect(find.descendant(of: gemini, matching: find.text('12.8K')), findsWidgets);
    expect(find.descendant(of: gemini, matching: find.text(r'$0.08')), findsOneWidget);
    expect(find.descendant(of: gemini, matching: find.text('gemini')), findsOneWidget);
  });

  testWidgets('ModelsPage switches to vendor perspective with exact model splits', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.byKey(const ValueKey<String>('models-perspective-toggle')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('models-view-model')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('models-view-vendor')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('models-view-vendor')));
    await tester.pumpAndSettle();

    expect(find.text('厂商分布'), findsOneWidget);
    expect(find.text('4 家厂商 · 汇总 128K tokens'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('model-index-card')), findsNothing);
    expect(repo.vendorOverviewRanges, ['today']);

    final anthropic = find.byKey(const ValueKey<String>('vendor-overview-card-anthropic'));
    expect(anthropic, findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('anthropic')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('官方')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('60.0% 占比')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('2 个模型')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('1 个 Harness')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text('76.8K')), findsOneWidget);
    expect(find.descendant(of: anthropic, matching: find.text(r'$0.90')), findsOneWidget);

    final anthropicSonnet = find.byKey(const ValueKey<String>('vendor-model-anthropic-claude-sonnet-4'));
    expect(anthropicSonnet, findsOneWidget);
    expect(find.descendant(of: anthropicSonnet, matching: find.text('claude-sonnet-4')), findsOneWidget);
    expect(find.descendant(of: anthropicSonnet, matching: find.text('50K')), findsOneWidget);
    expect(find.descendant(of: anthropicSonnet, matching: find.text('65.1%')), findsOneWidget);
    final anthropicOpus = find.byKey(const ValueKey<String>('vendor-model-anthropic-claude-opus-4'));
    expect(anthropicOpus, findsOneWidget);
    expect(find.descendant(of: anthropicOpus, matching: find.text('26.8K')), findsOneWidget);
    expect(find.descendant(of: anthropicOpus, matching: find.text('34.9%')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vendor-model-anthropic-gpt-5.2')), findsNothing);

    final openrouter = find.byKey(const ValueKey<String>('vendor-overview-card-openrouter'));
    await scrollTo(tester, openrouter);
    expect(find.descendant(of: openrouter, matching: find.text('聚合平台')), findsOneWidget);
    expect(find.descendant(of: openrouter, matching: find.text('24K')), findsWidgets);
    expect(find.descendant(of: openrouter, matching: find.text('18.8% 占比')), findsOneWidget);
    final openrouterSonnet = find.byKey(const ValueKey<String>('vendor-model-openrouter-claude-sonnet-4'));
    expect(openrouterSonnet, findsOneWidget);
    expect(find.descendant(of: openrouterSonnet, matching: find.text('100.0%')), findsOneWidget);

    final google = find.byKey(const ValueKey<String>('vendor-overview-card-google'));
    await scrollTo(tester, google);
    expect(find.descendant(of: google, matching: find.text('google')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vendor-model-google-gemini-2.5-pro')), findsOneWidget);
    expect(find.text('按厂商逐项展示模型 Token；点击模型可查看该模型的跨厂商对比矩阵'), findsOneWidget);

    // Back to the unified model view without losing the exact splits.
    await scrollTo(tester, find.byKey(const ValueKey<String>('models-perspective-toggle')), delta: -220);
    await tester.tap(find.byKey(const ValueKey<String>('models-view-model')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('model-index-card')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vendor-overview-card-anthropic')), findsNothing);
  });

  testWidgets('ModelsPage range selector refetches both overviews', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    await tester.tap(find.byKey(const ValueKey<String>('range-30d')));
    await tester.pumpAndSettle();
    expect(repo.modelOverviewRanges, ['today', '30d']);
    expect(repo.vendorOverviewRanges, ['today', '30d']);
    expect(find.text('按模型统一统计 · 按厂商拆分 · 近 30 天'), findsOneWidget);
  });

  testWidgets('ModelsPage shows empty state when overview has no models', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final json = modelOverviewJson();
    final stripped = ModelOverviewResponse.fromJson(<String, dynamic>{...json, 'models': <Map<String, dynamic>>[]});
    final repo = FakeRepository(
      modelOverview: RepositoryResult<ModelOverviewResponse>(data: stripped, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('暂无模型数据'), findsOneWidget);
    expect(find.text('当前时间范围内没有可聚合的模型调用记录'), findsOneWidget);
  });

  testWidgets('ModelsPage vendor perspective shows its own empty state', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final json = vendorOverviewJson();
    final stripped = VendorOverviewResponse.fromJson(<String, dynamic>{...json, 'vendors': <Map<String, dynamic>>[]});
    final repo = FakeRepository(
      vendorOverview: RepositoryResult<VendorOverviewResponse>(data: stripped, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    await tester.tap(find.byKey(const ValueKey<String>('models-view-vendor')));
    await tester.pumpAndSettle();

    expect(find.text('暂无厂商数据'), findsOneWidget);
    expect(find.text('当前时间范围内没有可聚合的厂商调用记录'), findsOneWidget);
  });

  testWidgets('ModelsPage shows offline banner for stale snapshot', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      modelOverview: RepositoryResult<ModelOverviewResponse>(data: results.modelOverview(), stale: true, fetchedAt: DateTime(2026, 3, 15, 9, 30)),
    );
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
    expect(find.textContaining('03-15 09:30'), findsOneWidget);
  });

  testWidgets('ModelsPage shows error state and retries', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository()..modelOverviewError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('服务器内部错误'), findsOneWidget);
    repo.modelOverviewError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('model-card-claude-sonnet-4')), findsOneWidget);
  });
}
