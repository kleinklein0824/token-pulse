import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/harnesses/harnesses_page.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('HarnessesPage ranks harnesses with share, cost, cache and model/vendor summaries', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('Harnesses'), findsOneWidget);
    expect(find.text('各 Harness 消耗排行 · 今日'), findsOneWidget);
    expect(repo.overviewRanges, ['today']);

    // Overall card
    expect(find.byKey(const ValueKey<String>('harnesses-overall')), findsOneWidget);
    final overall = find.byKey(const ValueKey<String>('harnesses-overall'));
    expect(find.descendant(of: overall, matching: find.text('总 Token')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('128K')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('128,000 tokens')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('\$1.23')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('活跃 Harness')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('3')), findsOneWidget);

    // Ranking cards ordered by total tokens: claude-code (76.8K) > codex (38.4K) > gemini-cli (12.8K)
    final claudeCard = find.byKey(const ValueKey<String>('harness-rank-claude-code'));
    final codexCard = find.byKey(const ValueKey<String>('harness-rank-codex'));
    final geminiCard = find.byKey(const ValueKey<String>('harness-rank-gemini-cli'));
    expect(claudeCard, findsOneWidget);
    expect(codexCard, findsOneWidget);
    expect(geminiCard, findsOneWidget);
    expect(tester.getTopLeft(claudeCard).dy, lessThan(tester.getTopLeft(codexCard).dy));
    expect(tester.getTopLeft(codexCard).dy, lessThan(tester.getTopLeft(geminiCard).dy));

    // claude-code card contents
    expect(find.descendant(of: claudeCard, matching: find.text('1')), findsOneWidget);
    expect(find.descendant(of: claudeCard, matching: find.text('Claude Code')), findsOneWidget);
    expect(find.descendant(of: claudeCard, matching: find.text('76,800 tokens · 20 次调用')), findsOneWidget);
    expect(find.descendant(of: claudeCard, matching: find.text('\$0.90')), findsOneWidget);
    expect(find.descendant(of: claudeCard, matching: find.text('60.0%')), findsOneWidget);
    expect(find.descendant(of: claudeCard, matching: find.text('Cache 命中 64.0%')), findsOneWidget);
    expect(find.descendant(of: claudeCard, matching: find.text('claude-sonnet-4 50K')), findsOneWidget);
    expect(find.descendant(of: claudeCard, matching: find.text('anthropic 100.0%')), findsOneWidget);

    // codex card: vendor summary picks top vendor by token_share (openrouter 62.5%)
    expect(find.descendant(of: codexCard, matching: find.text('Codex CLI')), findsOneWidget);
    expect(find.descendant(of: codexCard, matching: find.text('38,400 tokens · 14 次调用')), findsOneWidget);
    expect(find.descendant(of: codexCard, matching: find.text('\$0.25')), findsOneWidget);
    expect(find.descendant(of: codexCard, matching: find.text('30.0%')), findsOneWidget);
    expect(find.descendant(of: codexCard, matching: find.text('Cache 命中 66.7%')), findsOneWidget);
    expect(find.descendant(of: codexCard, matching: find.text('claude-sonnet-4 24K')), findsOneWidget);
    expect(find.descendant(of: codexCard, matching: find.text('openrouter 62.5%')), findsOneWidget);

    // gemini card
    expect(find.descendant(of: geminiCard, matching: find.text('Gemini CLI')), findsOneWidget);
    expect(find.descendant(of: geminiCard, matching: find.text('12,800 tokens · 8 次调用')), findsOneWidget);
    expect(find.descendant(of: geminiCard, matching: find.text('\$0.08')), findsOneWidget);
    expect(find.descendant(of: geminiCard, matching: find.text('10.0%')), findsOneWidget);
    expect(find.descendant(of: geminiCard, matching: find.text('Cache 命中 50.0%')), findsOneWidget);
    expect(find.descendant(of: geminiCard, matching: find.text('gemini-2.5-pro 12.8K')), findsOneWidget);
    expect(find.descendant(of: geminiCard, matching: find.text('google 100.0%')), findsOneWidget);

    expect(find.text('Token 占比 = 该 Harness 总量 / 所选范围整体总量'), findsOneWidget);
  });

  testWidgets('HarnessesPage range selector refetches overview for the chosen range', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(repo.overviewRanges, ['today']);
    await tester.tap(find.byKey(const ValueKey<String>('range-7d')));
    await tester.pumpAndSettle();
    expect(repo.overviewRanges, ['today', '7d']);
    expect(find.text('各 Harness 消耗排行 · 近 7 天'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('range-30d')));
    await tester.pumpAndSettle();
    expect(repo.overviewRanges, ['today', '7d', '30d']);
    expect(find.text('各 Harness 消耗排行 · 近 30 天'), findsOneWidget);
  });

  testWidgets('HarnessesPage shows offline banner for stale snapshot', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      overview: RepositoryResult(
        data: results.overview(),
        stale: true,
        fetchedAt: DateTime(2026, 3, 15, 9, 30),
      ),
    );
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
    expect(find.textContaining('最后同步：'), findsOneWidget);
    expect(find.textContaining('03-15 09:30'), findsOneWidget);
  });

  testWidgets('HarnessesPage shows empty state when no harnesses are reported', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      overview: RepositoryResult(
        data: HarnessOverviewResponse.fromJson(<String, dynamic>{...harnessOverviewJson(), 'harnesses': <Map<String, dynamic>>[]}),
        stale: false,
        fetchedAt: DateTime(2026, 3, 15, 10),
      ),
    );
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('暂无 Harness 数据'), findsOneWidget);
    expect(find.text('当前时间范围内还没有采集到任何调用记录'), findsOneWidget);
  });

  testWidgets('HarnessesPage shows error state and retries', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository()..overviewError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('服务器内部错误'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('harness-rank-claude-code')), findsNothing);

    repo.overviewError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('harness-rank-claude-code')), findsOneWidget);
    expect(repo.overviewRanges.length, greaterThanOrEqualTo(2));
    expect(repo.overviewRanges.last, 'today');
  });

  testWidgets('HarnessesPage pull-to-refresh refetches overview and devices', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(repo.overviewRanges.length, 1);
    await tester.fling(find.byKey(const ValueKey<String>('harnesses-list')), const Offset(0, 360), 1200);
    await tester.pumpAndSettle();
    expect(repo.overviewRanges.length, 2);
  });
}