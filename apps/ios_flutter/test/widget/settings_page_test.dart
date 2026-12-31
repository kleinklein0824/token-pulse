import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/features/settings/settings_page.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  Future<({FakeRepository repo, InMemoryConfigStore store, SharedPreferences prefs})> pumpSettings(
    WidgetTester tester, {
    FakeRepository? repository,
    InMemoryConfigStore? store,
    bool configured = true,
  }) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = repository ?? FakeRepository();
    final configStore = store ??
        InMemoryConfigStore(configured ? const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'test-read-token') : const AppConfig());
    await pumpPage(
      tester,
      child: const SettingsPage(),
      overrides: testOverrides(prefs: prefs, repository: repo, configStore: configStore),
    );
    return (repo: repo, store: configStore, prefs: prefs);
  }

  testWidgets('renders connection form, devices and catalog summary', (tester) async {
    final env = await pumpSettings(tester);

    expect(find.text('设置与设备'), findsOneWidget);
    final urlField = tester.widget<TextField>(find.byKey(const ValueKey<String>('settings-base-url')));
    final tokenField = tester.widget<TextField>(find.byKey(const ValueKey<String>('settings-token')));
    expect(urlField.controller?.text, 'https://example.test/api/v1');
    expect(tokenField.controller?.text, 'test-read-token');
    expect(tokenField.obscureText, isTrue);
    expect(find.text('保存并校验'), findsOneWidget);
    expect(find.text('清除配置'), findsOneWidget);

    // Devices section.
    await scrollTo(tester, find.byKey(const ValueKey<String>('device-card-dev-macbook')));
    final mac = find.byKey(const ValueKey<String>('device-card-dev-macbook'));
    expect(find.descendant(of: mac, matching: find.text('MacBook Pro 16')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('在线')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('darwin-arm64')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('collector 0.3.1')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('30 天 1,234 次事件')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('最后同步')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('最后心跳')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('已启用 Harness')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('检测到的 Harness')), findsOneWidget);
    expect(find.descendant(of: mac, matching: find.text('Claude Code')), findsWidgets);
    expect(find.descendant(of: mac, matching: find.text('Codex CLI')), findsWidgets);
    expect(find.descendant(of: mac, matching: find.text('Gemini CLI')), findsOneWidget);

    await scrollTo(tester, find.byKey(const ValueKey<String>('device-card-dev-win')));
    final win = find.byKey(const ValueKey<String>('device-card-dev-win'));
    expect(find.descendant(of: win, matching: find.text('Windows Desktop')), findsOneWidget);
    expect(find.descendant(of: win, matching: find.text('离线')), findsOneWidget);

    // Catalog summary card.
    await scrollTo(tester, find.byKey(const ValueKey<String>('settings-catalog-card')));
    expect(find.text('版本 v3 · 2 条 exact 别名 · 2 条规则 · 2 个模型定价'), findsOneWidget);
    expect(find.text('编辑厂商别名与定价'), findsOneWidget);

    // Maintenance actions.
    await scrollTo(tester, find.byKey(const ValueKey<String>('settings-actions')));
    expect(find.text('手动同步云端数据'), findsOneWidget);
    expect(find.text('清除本地缓存'), findsOneWidget);
    expect(find.textContaining('App Group group.com.example.tokenpulse'), findsOneWidget);
    expect(env.repo.calls.where((c) => c == 'devices').length, 1);
  });

  testWidgets('invalid URL or empty token is rejected before calling the server', (tester) async {
    final env = await pumpSettings(tester);

    await tester.enterText(find.byKey(const ValueKey<String>('settings-base-url')), 'not a url');
    await tester.tap(find.byKey(const ValueKey<String>('settings-save-connection')));
    await tester.pumpAndSettle();
    expect(find.text('请输入有效的云端服务地址（以 http:// 或 https:// 开头）'), findsOneWidget);
    expect(env.repo.validateCalls, 0);

    await tester.enterText(find.byKey(const ValueKey<String>('settings-base-url')), 'http://127.0.0.1:8787');
    await tester.enterText(find.byKey(const ValueKey<String>('settings-token')), '');
    await tester.tap(find.byKey(const ValueKey<String>('settings-save-connection')));
    await tester.pumpAndSettle();
    expect(find.text('请输入 Read Token'), findsOneWidget);
    expect(env.repo.validateCalls, 0);
  });

  testWidgets('saving validates the candidate config, persists it and shows the healthy banner', (tester) async {
    final env = await pumpSettings(tester);

    await tester.enterText(find.byKey(const ValueKey<String>('settings-base-url')), 'http://127.0.0.1:8787/');
    await tester.enterText(find.byKey(const ValueKey<String>('settings-token')), 'tok-new');
    await tester.tap(find.byKey(const ValueKey<String>('settings-save-connection')));
    await tester.pumpAndSettle();

    expect(env.repo.validateCalls, 1);
    expect(env.repo.lastValidated, const AppConfig(baseUrl: 'http://127.0.0.1:8787/api/v1', readToken: 'tok-new'));
    expect(env.store.value, const AppConfig(baseUrl: 'http://127.0.0.1:8787/api/v1', readToken: 'tok-new'));
    expect(env.store.writes, 1);
    expect(find.text('连接校验成功，配置已保存'), findsOneWidget);
    expect(find.text('连接正常 · 已校验云端服务与 Read Token'), findsOneWidget);
    final urlField = tester.widget<TextField>(find.byKey(const ValueKey<String>('settings-base-url')));
    expect(urlField.controller?.text, 'http://127.0.0.1:8787/api/v1');
  });

  testWidgets('failed validation keeps the previous config and shows the failure', (tester) async {
    final repo = FakeRepository();
    repo.validateError = const ApiException(code: 'unauthorized', message: 'Read Token 无效', statusCode: 401, kind: ApiErrorKind.http);
    final env = await pumpSettings(tester, repository: repo);

    await tester.enterText(find.byKey(const ValueKey<String>('settings-token')), 'bad-token');
    await tester.tap(find.byKey(const ValueKey<String>('settings-save-connection')));
    await tester.pumpAndSettle();

    expect(repo.validateCalls, 1);
    expect(env.store.writes, 0);
    expect(env.store.value.readToken, 'test-read-token');
    // 401 is mapped to the actionable Chinese message from ApiException.userMessage.
    const unauthorized = 'Read Token 无效或已失效，请在设置中重新配置';
    expect(find.text('校验失败：$unauthorized'), findsOneWidget);
    expect(find.text('连接失败：$unauthorized'), findsOneWidget);
  });

  testWidgets('clearing the connection asks for confirmation and wipes secure storage', (tester) async {
    final env = await pumpSettings(tester);

    await tester.tap(find.byKey(const ValueKey<String>('settings-clear-connection')));
    await tester.pumpAndSettle();
    expect(find.text('清除云端配置'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('dialog-cancel')));
    await tester.pumpAndSettle();
    expect(env.store.clears, 0);

    await tester.tap(find.byKey(const ValueKey<String>('settings-clear-connection')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(env.store.clears, 1);
    expect(env.store.value.isConfigured, isFalse);
    expect(find.text('已清除云端配置'), findsOneWidget);
    expect(find.text('尚未配置云端服务，请填写下方地址与 Read Token'), findsOneWidget);
    final urlField = tester.widget<TextField>(find.byKey(const ValueKey<String>('settings-base-url')));
    expect(urlField.controller?.text, isEmpty);
  });

  testWidgets('range selector persists the selected range', (tester) async {
    final env = await pumpSettings(tester);
    expect(find.text('影响 Harnesses / Models 排行与详情 · 当前：今日'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('range-30d')));
    await tester.pumpAndSettle();
    expect(find.text('影响 Harnesses / Models 排行与详情 · 当前：近 30 天'), findsOneWidget);
    // The selected range is persisted so other tabs pick it up.
    expect(env.prefs.getString('tp_ui_range'), '30d');
  });

  testWidgets('manual sync refetches providers and reports the result', (tester) async {
    final env = await pumpSettings(tester);
    expect(env.repo.devicesCalls, 1);
    final overviewBefore = env.repo.overviewRanges.length;
    final catalogBefore = env.repo.catalogCalls;
    final heatmapBefore = env.repo.heatmapCalls;

    await scrollTo(tester, find.byKey(const ValueKey<String>('settings-sync')));
    await tester.tap(find.byKey(const ValueKey<String>('settings-sync')));
    await tester.pumpAndSettle();

    // In this isolated page only devices and catalog are listened to; the other
    // providers are invalidated and refetch when a page watches them.
    expect(env.repo.devicesCalls, 2);
    expect(env.repo.catalogCalls, catalogBefore + 1);
    expect(env.repo.overviewRanges.length, overviewBefore);
    expect(env.repo.heatmapCalls, heatmapBefore);
    expect(find.text('已触发手动同步'), findsOneWidget);
  });

  testWidgets('clearing the cache asks for confirmation and reports the removed count', (tester) async {
    final repo = FakeRepository()..clearCacheResult = 5;
    final env = await pumpSettings(tester, repository: repo);

    await scrollTo(tester, find.byKey(const ValueKey<String>('settings-clear-cache')));
    await tester.tap(find.byKey(const ValueKey<String>('settings-clear-cache')));
    await tester.pumpAndSettle();
    expect(find.text('清除本地缓存'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('dialog-cancel')));
    await tester.pumpAndSettle();
    expect(env.repo.clearCacheCalls, 0);

    await tester.tap(find.byKey(const ValueKey<String>('settings-clear-cache')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(env.repo.clearCacheCalls, 1);
    expect(find.text('已清除 5 条本地缓存'), findsOneWidget);
  });

  testWidgets('unconfigured state shows the setup banner and empty devices/catalog errors', (tester) async {
    final repo = FakeRepository();
    repo.devicesError = const ApiException(code: 'not_configured', message: '尚未配置云端服务', kind: ApiErrorKind.configuration);
    repo.catalogError = const ApiException(code: 'not_configured', message: '尚未配置云端服务', kind: ApiErrorKind.configuration);
    await pumpSettings(tester, repository: repo, configured: false);

    expect(find.text('尚未配置云端服务，请填写下方地址与 Read Token'), findsOneWidget);
    await scrollTo(tester, find.text('尚未连接云端服务'));
    expect(find.text('尚未连接云端服务'), findsWidgets);
    expect(find.text('前往设置'), findsWidgets);
  });
}
