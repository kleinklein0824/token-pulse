import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/catalog.dart';
import 'package:token_pulse/data/models/summary.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/models/models_page.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

Finder _key(String value) => find.byKey(ValueKey<String>(value));

String _textOfKey(WidgetTester tester, String value) => textOf(tester, _key(value));

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(_key('models-whatif-entry'));
  await tester.pumpAndSettle();
  expect(_key('whatif-sheet'), findsOneWidget);
}

Future<void> _tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('ModelsPage entry opens What-If sheet defaulting to the top model and showing savings', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('费率换算模拟（What-If）'), findsOneWidget);
    await _openSheet(tester);

    expect(find.text('费率换算模拟 · What-If'), findsOneWidget);
    expect(find.text('当前周期分项 Token × Catalog 费率 · 今日'), findsOneWidget);
    expect(_textOfKey(tester, 'whatif-selected-label'), 'claude-sonnet-4');
    expect(find.text('模型默认费率'), findsOneWidget);
    expect(find.text('厂商覆盖费率'), findsNothing);
    expect(find.text('入 3 · 出 15 · 缓存读 0.3 · 缓存写 3.75 /M'), findsWidgets);
    expect(find.text('42 次调用 · 128K tokens'), findsOneWidget);
    expect(find.text('输入 30K · 输出 8K · 缓存读 60K · 缓存写 4K'), findsOneWidget);

    // 1.23 USD original → 0.243 USD at the sonnet default rates.
    final result = _key('whatif-result-card');
    expect(find.descendant(of: result, matching: find.text(r'$1.23')), findsOneWidget);
    expect(find.descendant(of: result, matching: find.text(r'$0.243')), findsOneWidget);
    expect(find.descendant(of: result, matching: find.text('原等效费用')), findsOneWidget);
    expect(find.descendant(of: result, matching: find.text('模拟等效费用')), findsOneWidget);
    expect(_textOfKey(tester, 'whatif-delta'), r'预计节省 $0.987');
    expect(_textOfKey(tester, 'whatif-delta-percent'), '-80.2%');
    expect(find.text('原等效费用为 0，无法计算变化百分比'), findsNothing);

    // Alternatives: same family first (@anthropic, @openrouter), then the cheapest globally (gpt-5.2).
    expect(find.text('最划算替代方案 Top 3'), findsOneWidget);
    expect(find.text('同族优先 · 点击切换'), findsOneWidget);
    expect(find.text('模拟按当前周期全部分项 Token 与所选费率重算，未分类 Token 按输入价计；未包含时间分档、倍率与未定价事件差异，仅供费率对比参考。'), findsOneWidget);
    final alt0 = _key('whatif-alt-0');
    final alt1 = _key('whatif-alt-1');
    final alt2 = _key('whatif-alt-2');
    expect(alt0, findsOneWidget);
    expect(alt1, findsOneWidget);
    expect(alt2, findsOneWidget);
    expect(find.descendant(of: alt0, matching: find.text('claude-sonnet-4 · anthropic')), findsOneWidget);
    expect(find.descendant(of: alt1, matching: find.text('claude-sonnet-4 · openrouter')), findsOneWidget);
    expect(find.descendant(of: alt2, matching: find.text('gpt-5.2')), findsOneWidget);
    expect(find.descendant(of: alt1, matching: find.text(r'$0.2592')), findsOneWidget);
    expect(find.descendant(of: alt1, matching: find.text(r'预计节省 $0.9708 · -78.9%')), findsOneWidget);
    expect(find.descendant(of: alt2, matching: find.text(r'$0.125')), findsOneWidget);
    expect(find.descendant(of: alt2, matching: find.textContaining('预计节省 ')), findsOneWidget);
    expect(find.descendant(of: alt2, matching: find.textContaining('-89.8%')), findsOneWidget);
  });

  testWidgets('What-If picker filters options by label and switches the simulated rates', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    await _openSheet(tester);

    await tester.tap(_key('whatif-option-picker'));
    await tester.pumpAndSettle();
    expect(_key('whatif-option-picker-sheet'), findsOneWidget);
    expect(find.text('选择参考模型 / 厂商费率'), findsOneWidget);
    expect(find.text('4 / 4'), findsOneWidget);
    for (final id in <String>[
      'claude-sonnet-4',
      'claude-sonnet-4@anthropic',
      'claude-sonnet-4@openrouter',
      'gpt-5.2',
    ]) {
      expect(_key('whatif-option-$id'), findsOneWidget, reason: id);
    }

    await tester.enterText(_key('whatif-option-search'), 'GPT');
    await tester.pumpAndSettle();
    expect(find.text('1 / 4'), findsOneWidget);
    expect(_key('whatif-option-gpt-5.2'), findsOneWidget);
    expect(_key('whatif-option-claude-sonnet-4'), findsNothing);

    await tester.tap(_key('whatif-option-gpt-5.2'));
    await tester.pumpAndSettle();
    expect(_key('whatif-option-picker-sheet'), findsNothing);
    expect(_textOfKey(tester, 'whatif-selected-label'), 'gpt-5.2');
    final result = _key('whatif-result-card');
    expect(find.descendant(of: result, matching: find.text(r'$0.125')), findsOneWidget);
    expect(_textOfKey(tester, 'whatif-delta'), startsWith('预计节省 '));
    expect(_textOfKey(tester, 'whatif-delta-percent'), '-89.8%');
    expect(find.text('模型默认费率'), findsOneWidget);
    // No same-family alternative for gpt-5.2: alternatives are the three cheapest claude options.
    expect(find.descendant(of: _key('whatif-alt-0'), matching: find.text('claude-sonnet-4')), findsOneWidget);
    expect(find.descendant(of: _key('whatif-alt-1'), matching: find.text('claude-sonnet-4 · anthropic')), findsOneWidget);
    expect(find.descendant(of: _key('whatif-alt-2'), matching: find.text('claude-sonnet-4 · openrouter')), findsOneWidget);

    // Pick a vendor override rate.
    await tester.tap(_key('whatif-option-picker'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('whatif-option-search'), 'openrouter');
    await tester.pumpAndSettle();
    expect(find.text('1 / 4'), findsOneWidget);
    await tester.tap(_key('whatif-option-claude-sonnet-4@openrouter'));
    await tester.pumpAndSettle();
    expect(_textOfKey(tester, 'whatif-selected-label'), 'claude-sonnet-4 · openrouter');
    expect(find.text('厂商覆盖费率'), findsOneWidget);
    expect(find.text('openrouter'), findsWidgets);
    expect(find.text('入 3.2 · 出 16 · 缓存读 0.32 · 缓存写 4 /M'), findsWidgets);
    expect(find.descendant(of: result, matching: find.text(r'$0.2592')), findsOneWidget);
    expect(_textOfKey(tester, 'whatif-delta-percent'), '-78.9%');

    // Empty search result and dismiss the picker without changing the selection.
    await tester.tap(_key('whatif-option-picker'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('whatif-option-search'), 'zzz-no-match');
    await tester.pumpAndSettle();
    expect(find.text('0 / 4'), findsOneWidget);
    expect(find.text('没有匹配的费率方案'), findsOneWidget);
    expect(_key('whatif-option-gpt-5.2'), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(_key('whatif-option-picker-sheet'), findsNothing);
    expect(_textOfKey(tester, 'whatif-selected-label'), 'claude-sonnet-4 · openrouter');

    // Close the simulator.
    await tester.tap(_key('whatif-close'));
    await tester.pumpAndSettle();
    expect(_key('whatif-sheet'), findsNothing);
    expect(find.text('Models × Vendors'), findsOneWidget);
  });

  testWidgets('What-If alternative rows are tappable and switch the selected option', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    await _openSheet(tester);

    await _tapVisible(tester, _key('whatif-alt-2'));
    expect(_textOfKey(tester, 'whatif-selected-label'), 'gpt-5.2');
    expect(_textOfKey(tester, 'whatif-delta-percent'), '-89.8%');
    expect(find.descendant(of: _key('whatif-result-card'), matching: find.text(r'$0.125')), findsOneWidget);

    await _tapVisible(tester, _key('whatif-alt-0'));
    expect(_textOfKey(tester, 'whatif-selected-label'), 'claude-sonnet-4');
    expect(_textOfKey(tester, 'whatif-delta-percent'), '-80.2%');
    expect(find.descendant(of: _key('whatif-result-card'), matching: find.text(r'$0.243')), findsOneWidget);
    expect(find.descendant(of: _key('whatif-alt-0'), matching: find.text('claude-sonnet-4 · anthropic')), findsOneWidget);
  });

  testWidgets('What-If uses the selected range summary', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    await tester.tap(_key('range-7d'));
    await tester.pumpAndSettle();
    await _openSheet(tester);

    expect(repo.summaryRanges, contains('7d'));
    expect(find.text('当前周期分项 Token × Catalog 费率 · 近 7 天'), findsOneWidget);
    expect(_textOfKey(tester, 'whatif-selected-label'), 'claude-sonnet-4');
    expect(_textOfKey(tester, 'whatif-delta-percent'), '-80.2%');
  });

  testWidgets('What-If shows a zero-cost note when the original cost is zero', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      summary: RepositoryResult<SummaryResponse>(data: results.summary(estimatedCostUsd: 0), stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    await _openSheet(tester);

    final result = _key('whatif-result-card');
    expect(find.descendant(of: result, matching: find.text(r'$0.00')), findsOneWidget);
    expect(find.descendant(of: result, matching: find.text(r'$0.243')), findsOneWidget);
    expect(_textOfKey(tester, 'whatif-delta'), r'预计增支 $0.243');
    expect(_textOfKey(tester, 'whatif-delta-percent'), '—');
    expect(find.text('原等效费用为 0，无法计算变化百分比'), findsOneWidget);
  });

  testWidgets('What-If shows an empty note when the catalog has no rates', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      catalog: RepositoryResult<CatalogConfig>(data: const CatalogConfig(version: 1), stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    await _openSheet(tester);

    expect(find.text('Catalog 中还没有可用的费率配置'), findsOneWidget);
    expect(_key('whatif-result-card'), findsNothing);
  });

  testWidgets('What-If shows an error when the summary fails and retries', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    repo.summaryError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    await _openSheet(tester);

    expect(find.text('无法加载当前周期的用量汇总'), findsOneWidget);
    expect(find.text('模拟器需要已拉取的 Catalog 定价表与当前周期汇总数据'), findsOneWidget);
    expect(_key('whatif-result-card'), findsNothing);

    repo.summaryError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('无法加载当前周期的用量汇总'), findsNothing);
    expect(_textOfKey(tester, 'whatif-selected-label'), 'claude-sonnet-4');
    expect(find.descendant(of: _key('whatif-result-card'), matching: find.text(r'$0.243')), findsOneWidget);
  });

  testWidgets('What-If shows an error when the catalog fails and retries', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    repo.catalogError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
    await _openSheet(tester);

    expect(find.text('无法加载 Catalog 定价表'), findsOneWidget);
    expect(_key('whatif-result-card'), findsNothing);

    repo.catalogError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.text('无法加载 Catalog 定价表'), findsNothing);
    expect(_textOfKey(tester, 'whatif-selected-label'), 'claude-sonnet-4');
    expect(find.descendant(of: _key('whatif-result-card'), matching: find.text(r'$0.243')), findsOneWidget);
  });
}