import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/features/settings/catalog_editor_page.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

const String kSonnet = 'claude-sonnet-4';
const String kAlias2025 = 'claude-sonnet-4-20250514';
const String kAliasLegacy = 'claude-3-5-sonnet-20241022';

void main() {
  Future<FakeRepository> pumpEditor(WidgetTester tester, {FakeRepository? repository}) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = repository ?? FakeRepository();
    await pumpPage(
      tester,
      child: const CatalogEditorPage(),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );
    return repo;
  }

  testWidgets('renders exact aliases, normalization rules and pricing from the catalog', (tester) async {
    final repo = await pumpEditor(tester);

    expect(repo.catalogCalls, 1);
    expect(find.text('Catalog 配置'), findsOneWidget);
    expect(find.textContaining('版本 v3'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);

    // exact aliases
    expect(find.text('exact 别名'), findsOneWidget);
    expect(find.textContaining('精确匹配原始模型名 → canonical_model（2 条）'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alias-row-$kAlias2025')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alias-row-$kAliasLegacy')), findsOneWidget);
    expect(find.text('→ $kSonnet · claude'), findsNWidgets(2));

    // normalization rules (read-only display)
    await scrollTo(tester, find.text('归一化规则'));
    expect(find.text('归一化规则'), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey<String>('rule-row-r-gpt5')));
    expect(find.byKey(const ValueKey<String>('rule-row-r-gpt5')), findsOneWidget);
    final rule = find.byKey(const ValueKey<String>('rule-row-r-gpt5'));
    expect(find.descendant(of: rule, matching: find.text('r-gpt5')), findsOneWidget);
    expect(find.descendant(of: rule, matching: find.text('启用')), findsOneWidget);
    expect(find.descendant(of: rule, matching: find.text('优先级 10')), findsOneWidget);
    expect(find.descendant(of: rule, matching: find.text('^gpt-5')), findsOneWidget);
    expect(find.descendant(of: rule, matching: find.text('→ gpt-5 · gpt · flags: i')), findsOneWidget);
    expect(find.descendant(of: rule, matching: find.text('GPT-5 family')), findsOneWidget);
    final second = find.byKey(const ValueKey<String>('rule-row-r-o-series'));
    await scrollTo(tester, second);
    expect(find.descendant(of: second, matching: find.text('优先级 20')), findsOneWidget);
    expect(find.descendant(of: second, matching: find.text('→ o-series · openai')), findsOneWidget);

    // pricing cards
    await scrollTo(tester, find.text('模型定价'));
    expect(find.text('模型定价'), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey<String>('pricing-card-gpt-5.2')));
    expect(find.textContaining('pricing · USD / 1M tokens（2 个 canonical_model）'), findsOneWidget);
    final sonnetCard = find.byKey(const ValueKey<String>('pricing-card-$kSonnet'));
    expect(find.descendant(of: sonnetCard, matching: find.text('厂商价格覆盖（2）')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vendor-override-$kSonnet-anthropic')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('vendor-override-$kSonnet-openrouter')), findsOneWidget);
    expect(find.text('\$3.00'), findsWidgets);
    expect(find.text('\$15.00'), findsWidgets);
    expect(find.text('\$0.30'), findsWidgets);
    expect(find.text('\$3.75'), findsWidgets);
    final gptCard = find.byKey(const ValueKey<String>('pricing-card-gpt-5.2'));
    expect(find.descendant(of: gptCard, matching: find.text('厂商价格覆盖（0）')), findsOneWidget);
    expect(find.descendant(of: gptCard, matching: find.text('暂无厂商覆盖，全部使用默认费率')), findsOneWidget);
    expect(find.descendant(of: gptCard, matching: find.text('\$1.25')), findsOneWidget);
    expect(find.descendant(of: gptCard, matching: find.text('\$0.125')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('catalog-dirty-banner')), findsNothing);
  });

  testWidgets('adding, editing and deleting exact aliases updates the local draft only', (tester) async {
    final repo = await pumpEditor(tester);

    // Validation: empty key, then empty canonical.
    await tester.tap(find.byKey(const ValueKey<String>('catalog-add-alias')));
    await tester.pumpAndSettle();
    expect(find.text('新增 exact 别名'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('请输入别名（原始模型名）'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey<String>('alias-input-key')), 'my-model-raw');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('请输入 canonical_model'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey<String>('alias-input-canonical')), 'my-canonical');
    await tester.enterText(find.byKey(const ValueKey<String>('alias-input-family')), 'my-family');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('alias-row-my-model-raw')), findsOneWidget);
    expect(find.text('→ my-canonical · my-family'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('catalog-dirty-banner')), findsOneWidget);
    expect(find.textContaining('有未保存修改'), findsOneWidget);
    expect(find.textContaining('（3 条）'), findsOneWidget);
    expect(repo.saveCatalogCalls, 0);

    // Edit an existing alias, renaming its key.
    final edit = find.byKey(const ValueKey<String>('alias-edit-$kAliasLegacy'));
    await scrollTo(tester, edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('编辑 exact 别名'), findsOneWidget);
    final keyField = tester.widget<TextField>(find.byKey(const ValueKey<String>('alias-input-key')));
    expect(keyField.controller?.text, kAliasLegacy);
    await tester.enterText(find.byKey(const ValueKey<String>('alias-input-key')), 'claude-legacy');
    await tester.enterText(find.byKey(const ValueKey<String>('alias-input-canonical')), 'claude-legacy-canonical');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('alias-row-claude-legacy')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alias-row-$kAliasLegacy')), findsNothing);
    expect(find.text('→ claude-legacy-canonical · claude'), findsOneWidget);

    // Delete the alias just added.
    final delete = find.byKey(const ValueKey<String>('alias-delete-my-model-raw'));
    await scrollTo(tester, delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('alias-row-my-model-raw')), findsNothing);
    await scrollTo(tester, find.textContaining('（2 条）'), delta: -220);
    expect(find.textContaining('（2 条）'), findsOneWidget);
    expect(repo.saveCatalogCalls, 0);
  });

  testWidgets('editing default rates, adding a model, adding/editing/deleting vendor overrides and saving sends the strict body', (tester) async {
    final repo = await pumpEditor(tester);

    // 1. Edit default rates of claude-sonnet-4.
    final editRates = find.byKey(const ValueKey<String>('pricing-edit-$kSonnet'));
    await scrollTo(tester, editRates);
    await tester.tap(editRates);
    await tester.pumpAndSettle();
    expect(find.text('编辑默认费率 · $kSonnet'), findsOneWidget);
    final inputField = tester.widget<TextField>(find.byKey(const ValueKey<String>('rate-input-0')));
    expect(inputField.controller?.text, '3.00');
    expect(tester.widget<TextField>(find.byKey(const ValueKey<String>('rate-input-3'))).controller?.text, '3.75');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-0')), '4.5');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    final sonnetCard = find.byKey(const ValueKey<String>('pricing-card-$kSonnet'));
    expect(find.descendant(of: sonnetCard, matching: find.text('\$4.50')), findsOneWidget);
    expect(find.descendant(of: sonnetCard, matching: find.text('\$3.00')), findsOneWidget, reason: 'anthropic override stays at 3.00');

    // 2. Add a brand new canonical_model pricing, after a validation error.
    final addModel = find.byKey(const ValueKey<String>('catalog-add-model'));
    await scrollTo(tester, addModel);
    await tester.tap(addModel);
    await tester.pumpAndSettle();
    expect(find.text('新增 canonical_model 定价'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('请输入名称'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey<String>('model-input-name')), 'my-custom-model');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-0')), '');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('费率必须为 ≥ 0 的数字（USD / 1M tokens）'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-0')), '1');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-1')), '2');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-2')), '0.1');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-3')), '0.5');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    final custom = find.byKey(const ValueKey<String>('pricing-card-my-custom-model'));
    await scrollTo(tester, custom);
    expect(find.descendant(of: custom, matching: find.text('\$1.00')), findsOneWidget);
    expect(find.descendant(of: custom, matching: find.text('\$2.00')), findsOneWidget);
    expect(find.descendant(of: custom, matching: find.text('\$0.10')), findsOneWidget);
    expect(find.descendant(of: custom, matching: find.text('\$0.50')), findsOneWidget);

    // 3. Add a vendor override on gpt-5.2.
    final addVendor = find.byKey(const ValueKey<String>('pricing-add-vendor-gpt-5.2'));
    await scrollTo(tester, addVendor);
    await tester.tap(addVendor);
    await tester.pumpAndSettle();
    expect(find.text('添加厂商价格覆盖'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('请输入名称'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey<String>('vendor-input-name')), 'my-relay');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-0')), '0.5');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-1')), '1');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-2')), '0.05');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-3')), '0.25');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    final override = find.byKey(const ValueKey<String>('vendor-override-gpt-5.2-my-relay'));
    await scrollTo(tester, override);
    expect(override, findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey<String>('pricing-card-gpt-5.2')), matching: find.text('厂商价格覆盖（1）')), findsOneWidget);

    // 4. Edit that vendor override.
    final editVendor = find.byKey(const ValueKey<String>('vendor-edit-gpt-5.2-my-relay'));
    await scrollTo(tester, editVendor);
    await tester.tap(editVendor);
    await tester.pumpAndSettle();
    expect(find.text('编辑厂商覆盖 · my-relay'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey<String>('rate-input-1'))).controller?.text, '1.00');
    await tester.enterText(find.byKey(const ValueKey<String>('rate-input-1')), '2.5');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey<String>('vendor-override-gpt-5.2-my-relay')), matching: find.text('\$2.50')), findsOneWidget);

    // 5. Save: cancel in the confirmation dialog sends nothing.
    final saveBottom = find.byKey(const ValueKey<String>('catalog-save-bottom'));
    await scrollTo(tester, saveBottom);
    await tester.tap(saveBottom);
    await tester.pumpAndSettle();
    expect(find.text('保存 Catalog 配置'), findsOneWidget);
    expect(find.textContaining('将以版本 v3 提交 normalization 与 pricing 到云端（If-Match 乐观锁）'), findsOneWidget);
    expect(find.textContaining('包含 2 条 exact 别名、2 条规则、3 个模型定价'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dialog-cancel')));
    await tester.pumpAndSettle();
    expect(repo.saveCatalogCalls, 0);

    // 6. Confirm: body is strictly {normalization, pricing} with If-Match version 3.
    await tester.tap(saveBottom);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(repo.saveCatalogCalls, 1);
    expect(repo.lastSavedExpectedVersion, 3);
    final request = repo.lastSavedRequest!;
    final body = request.toJson();
    expect(body.keys.toSet(), {'normalization', 'pricing'});
    final pricing = body['pricing'] as Map<String, dynamic>;
    expect(pricing.keys.toSet(), {kSonnet, 'gpt-5.2', 'my-custom-model'});
    final sonnetBody = pricing[kSonnet] as Map<String, dynamic>;
    expect((sonnetBody['default'] as Map<String, dynamic>)['input_per_mtok'], 4.5);
    expect((sonnetBody['default'] as Map<String, dynamic>)['output_per_mtok'], 15.0);
    expect((sonnetBody['vendors'] as Map<String, dynamic>).keys.toSet(), {'anthropic', 'openrouter'});
    final gptBody = pricing['gpt-5.2'] as Map<String, dynamic>;
    final gptVendors = gptBody['vendors'] as Map<String, dynamic>;
    expect(gptVendors.keys.toSet(), {'my-relay'});
    expect((gptVendors['my-relay'] as Map<String, dynamic>)['output_per_mtok'], 2.5);
    final customBody = pricing['my-custom-model'] as Map<String, dynamic>;
    expect(customBody.containsKey('vendors'), isFalse, reason: 'empty vendor maps are omitted');
    expect(customBody['default'], {'input_per_mtok': 1.0, 'output_per_mtok': 2.0, 'cache_read_per_mtok': 0.1, 'cache_write_per_mtok': 0.5});
    final normalization = body['normalization'] as Map<String, dynamic>;
    expect(normalization.keys.toSet(), {'exact', 'rules'});
    expect((normalization['exact'] as Map<String, dynamic>).keys.toSet(), {kAlias2025, kAliasLegacy});
    expect((normalization['rules'] as List<dynamic>).length, 2);
    expect(request.normalization.rules.first.toJson()['flags'], 'i');
    expect(request.normalization.rules[1].toJson().containsKey('flags'), isFalse);
    expect(request.normalization.rules[1].toJson().containsKey('notes'), isFalse);
    // An omitted `enabled` stays omitted on the wire (the schema treats it as enabled by default).
    expect(request.normalization.rules[1].toJson().containsKey('enabled'), isFalse);
    expect(request.normalization.rules[1].toJson()['enabled'] ?? true, isTrue);

    // 7. Saved state: version bumps to v4, dirty flag cleared, catalog refetched.
    expect(find.text('保存成功 · 当前版本 v4'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('catalog-dirty-banner')), findsNothing);
    expect(find.textContaining('版本 v4'), findsOneWidget);
    expect(repo.catalogCalls, greaterThanOrEqualTo(2));
  });

  testWidgets('deleting a vendor override and a model pricing updates the draft', (tester) async {
    final repo = await pumpEditor(tester);

    final deleteVendor = find.byKey(const ValueKey<String>('vendor-delete-$kSonnet-openrouter'));
    await scrollTo(tester, deleteVendor);
    await tester.tap(deleteVendor);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('vendor-override-$kSonnet-openrouter')), findsNothing);
    expect(find.byKey(const ValueKey<String>('vendor-override-$kSonnet-anthropic')), findsOneWidget);
    expect(find.text('厂商价格覆盖（1）'), findsOneWidget);

    final deleteModel = find.byKey(const ValueKey<String>('pricing-delete-gpt-5.2'));
    await scrollTo(tester, deleteModel);
    await tester.tap(deleteModel);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('pricing-card-gpt-5.2')), findsNothing);
    expect(find.textContaining('（1 个 canonical_model）'), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey<String>('catalog-dirty-banner')), delta: -220);
    expect(find.byKey(const ValueKey<String>('catalog-dirty-banner')), findsOneWidget);
    expect(repo.saveCatalogCalls, 0);
  });

  testWidgets('409 conflict shows the conflict dialog and reloads the latest catalog', (tester) async {
    final repo = FakeRepository();
    repo.saveCatalogError = const ApiException(code: 'conflict', message: 'catalog version mismatch', statusCode: 409, kind: ApiErrorKind.http);
    await pumpEditor(tester, repository: repo);

    // Make a local edit first.
    await tester.tap(find.byKey(const ValueKey<String>('alias-delete-$kAliasLegacy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('alias-row-$kAliasLegacy')), findsNothing);
    expect(find.byKey(const ValueKey<String>('catalog-dirty-banner')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('catalog-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();

    expect(repo.saveCatalogCalls, 1);
    expect(repo.lastSavedExpectedVersion, 3);
    expect(find.text('版本冲突（409）'), findsOneWidget);
    expect(find.textContaining('云端 Catalog 已被其他端修改，当前草稿基于旧版本 v3'), findsOneWidget);
    // 409 is mapped to the actionable Chinese message from ApiException.userMessage.
    expect(find.textContaining('配置版本冲突，请刷新后重试'), findsOneWidget);
    expect(find.text('稍后再试'), findsOneWidget);
    expect(find.text('重新加载'), findsOneWidget);

    // Reload: discard the draft and refetch the catalog.
    final callsBefore = repo.catalogCalls;
    await tester.tap(find.byKey(const ValueKey<String>('dialog-reload')));
    await tester.pumpAndSettle();
    expect(repo.catalogCalls, callsBefore + 1);
    expect(find.text('已重新加载云端最新 Catalog'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('catalog-dirty-banner')), findsNothing);
    expect(find.byKey(const ValueKey<String>('alias-row-$kAliasLegacy')), findsOneWidget, reason: 'draft was discarded and latest catalog loaded');
  });

  testWidgets('non-conflict save errors keep the draft dirty and show the message', (tester) async {
    final repo = FakeRepository();
    repo.saveCatalogError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpEditor(tester, repository: repo);

    await tester.tap(find.byKey(const ValueKey<String>('alias-delete-$kAliasLegacy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('catalog-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();

    expect(repo.saveCatalogCalls, 1);
    expect(find.text('保存失败：服务器内部错误'), findsOneWidget);
    expect(find.text('版本冲突（409）'), findsNothing);
    expect(find.byKey(const ValueKey<String>('catalog-dirty-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alias-row-$kAliasLegacy')), findsNothing);
  });

  testWidgets('initial load error offers retry which reloads the catalog', (tester) async {
    final repo = FakeRepository();
    repo.catalogError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpEditor(tester, repository: repo);

    expect(find.text('Catalog 配置'), findsOneWidget);
    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('服务器内部错误'), findsOneWidget);

    repo.catalogError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.textContaining('版本 v3'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alias-row-$kAliasLegacy')), findsOneWidget);
    expect(repo.catalogCalls, greaterThanOrEqualTo(2));
  });
}
