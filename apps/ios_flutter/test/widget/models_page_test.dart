import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/models/models_page.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('ModelsPage aggregates canonical models across harnesses', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('Models × Vendors'), findsOneWidget);
    expect(find.text('归一化模型 · 跨厂商对比 · 今日'), findsOneWidget);
    expect(find.text('归一化模型'), findsOneWidget);
    expect(find.text('4 个 canonical_model · 汇总 128K tokens'), findsOneWidget);
    expect(repo.overviewRanges, ['today']);
    expect(repo.modelVendorModels, isEmpty, reason: 'list page must not call the per-model endpoint');

    // Order by aggregated total tokens: claude-sonnet-4 (74K) > claude-opus-4 (26.8K) > gpt-5.2 (14.4K) > gemini-2.5-pro (12.8K)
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

    // claude-sonnet-4: claude-code (50K, $0.60) + codex (24K, $0.15) => 74K, $0.75;
    // vendors are an upper bound from the harnesses that consumed it: anthropic + openai + openrouter.
    expect(find.descendant(of: sonnet, matching: find.text('claude-sonnet-4')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('74K')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('\$0.75')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('3 家厂商')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('2 个 Harness')), findsOneWidget);
    expect(find.descendant(of: sonnet, matching: find.text('claude')), findsOneWidget);

    // claude-opus-4: only claude-code (26.8K, $0.30)
    expect(find.descendant(of: opus, matching: find.text('26.8K')), findsOneWidget);
    expect(find.descendant(of: opus, matching: find.text('\$0.30')), findsOneWidget);
    expect(find.descendant(of: opus, matching: find.text('1 家厂商')), findsOneWidget);
    expect(find.descendant(of: opus, matching: find.text('1 个 Harness')), findsOneWidget);

    // gpt-5.2: only codex (14.4K, $0.10), family gpt, codex vendors openai + openrouter
    expect(find.descendant(of: gpt, matching: find.text('gpt-5.2')), findsOneWidget);
    expect(find.descendant(of: gpt, matching: find.text('14.4K')), findsOneWidget);
    expect(find.descendant(of: gpt, matching: find.text('\$0.10')), findsOneWidget);
    expect(find.descendant(of: gpt, matching: find.text('2 家厂商')), findsOneWidget);
    expect(find.descendant(of: gpt, matching: find.text('gpt')), findsOneWidget);

    // gemini-2.5-pro: only gemini-cli (12.8K, $0.08), family gemini
    await scrollTo(tester, gemini);
    expect(find.descendant(of: gemini, matching: find.text('gemini-2.5-pro')), findsOneWidget);
    expect(find.descendant(of: gemini, matching: find.text('12.8K')), findsOneWidget);
    expect(find.descendant(of: gemini, matching: find.text('\$0.08')), findsOneWidget);
    expect(find.descendant(of: gemini, matching: find.text('gemini')), findsOneWidget);
  });

  testWidgets('ModelsPage range selector refetches overview', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    await tester.tap(find.byKey(const ValueKey<String>('range-30d')));
    await tester.pumpAndSettle();
    expect(repo.overviewRanges, ['today', '30d']);
    expect(find.text('归一化模型 · 跨厂商对比 · 近 30 天'), findsOneWidget);
  });

  testWidgets('ModelsPage shows empty state when overview has no models', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    // Rebuild the overview with empty model lists to exercise the empty branch.
    final json = harnessOverviewJson();
    final harnesses = (json['harnesses'] as List<dynamic>).cast<Map<String, dynamic>>();
    final stripped = HarnessOverviewResponse.fromJson(<String, dynamic>{
      ...json,
      'harnesses': <Map<String, dynamic>>[
        for (final harness in harnesses) <String, dynamic>{...harness, 'models': <Map<String, dynamic>>[]},
      ],
    });
    final repo = FakeRepository(
      overview: RepositoryResult(data: stripped, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('暂无模型数据'), findsOneWidget);
    expect(find.text('当前时间范围内没有可聚合的模型调用记录'), findsOneWidget);
  });

  testWidgets('ModelsPage shows offline banner for stale snapshot', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      overview: RepositoryResult(data: results.overview(), stale: true, fetchedAt: DateTime(2026, 3, 15, 9, 30)),
    );
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
    expect(find.textContaining('03-15 09:30'), findsOneWidget);
  });

  testWidgets('ModelsPage shows error state and retries', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository()..overviewError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('服务器内部错误'), findsOneWidget);
    repo.overviewError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('model-card-claude-sonnet-4')), findsOneWidget);
  });
}