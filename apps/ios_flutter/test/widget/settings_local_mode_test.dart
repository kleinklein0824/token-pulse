import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/features/settings/settings_page.dart';
import 'package:token_pulse/services/local_discovery.dart';
import 'package:token_pulse/services/local_backend.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  const cloud = AppConfig(
    baseUrl: 'https://cloud.example/api/v1',
    readToken: 'cloud-token',
  );
  const local = AppConfig(
    baseUrl: 'http://127.0.0.1:8787/api/v1',
    readToken: 'tp_rd_local',
    mode: AppMode.local,
  );

  Future<
    ({
      FakeRepository repo,
      InMemoryConfigStore store,
      FakeLocalDiscovery discovery,
    })
  >
  pumpSettings(
    WidgetTester tester, {
    FakeLocalDiscovery? discovery,
    FakeRepository? repository,
    LocalBackendSupervisor? localBackend,
  }) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = repository ?? FakeRepository();
    final store = InMemoryConfigStore(cloud);
    final localDiscovery =
        discovery ??
        FakeLocalDiscovery(
          pairing: const LocalPairing(
            serverUrl: 'http://127.0.0.1:8787',
            readToken: 'tp_rd_local',
            deviceName: 'Workstation-Win',
          ),
        );
    await pumpPage(
      tester,
      child: const SettingsPage(),
      overrides: testOverrides(
        prefs: prefs,
        repository: repo,
        configStore: store,
        localDiscovery: localDiscovery,
        localBackend: localBackend,
      ),
    );
    return (repo: repo, store: store, discovery: localDiscovery);
  }

  testWidgets(
    'switches between cloud and local profiles and auto-pairs the local engine',
    (tester) async {
      final env = await pumpSettings(tester);

      // Starts in cloud mode with the cloud form visible.
      expect(
        find.byKey(const ValueKey<String>('settings-base-url')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('settings-local-connection')),
        findsNothing,
      );
      expect(find.text('本机：未配对 · 云端：已配置'), findsOneWidget);

      // Switch to local mode.
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('settings-local-connection')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('settings-base-url')),
        findsNothing,
      );
      expect(find.text('自动发现本机服务'), findsOneWidget);
      expect(
        find.text('尚未连接本机服务，请在电脑上启动 token-pulse local 后点击“自动发现本机服务”'),
        findsOneWidget,
      );
      expect(env.store.value, const AppConfig(mode: AppMode.local));

      // Pair with the running local engine.
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-pair-local')),
      );
      await tester.pumpAndSettle();
      expect(env.discovery.calls, 1);
      expect(env.repo.validateCalls, 1);
      expect(env.repo.lastValidated, local);
      expect(env.store.value, local);
      expect(find.text('已连接本机服务，配置已保存'), findsOneWidget);
      expect(find.text('本机服务连接正常 · 已校验本机 Read Token'), findsOneWidget);
      final profiles = await env.store.readProfiles();
      expect(profiles.mode, AppMode.local);
      expect(profiles.cloud, cloud);
      expect(profiles.local, local);

      // Switch back to cloud: the saved cloud profile is restored.
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-cloud')),
      );
      await tester.pumpAndSettle();
      expect(env.store.value, cloud);
      expect(
        find.byKey(const ValueKey<String>('settings-base-url')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('settings-base-url')),
            )
            .controller
            ?.text,
        'https://cloud.example/api/v1',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('settings-token')),
            )
            .controller
            ?.text,
        'cloud-token',
      );
      expect(find.text('已切换到云端模式'), findsOneWidget);

      // Switching back to local restores the paired profile without re-pairing.
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      expect(env.store.value, local);
      expect(env.discovery.calls, 1);
      expect(find.text('本机模式已配对 · 点击“自动发现本机服务”可重新校验'), findsOneWidget);
    },
  );

  testWidgets(
    'one-tap launch starts the local backend, pairs and saves the profile',
    (tester) async {
      final backend = FakeLocalBackendSupervisor();
      final env = await pumpSettings(tester, localBackend: backend);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();

      final launch = find.byKey(
        const ValueKey<String>('settings-launch-local'),
      );
      await scrollTo(tester, launch);
      expect(launch, findsOneWidget);
      expect(find.text('一键拉起本机服务'), findsOneWidget);

      await tester.tap(launch);
      await tester.pumpAndSettle();
      expect(backend.ensureRunningCalls, 1);
      expect(env.discovery.calls, 1);
      expect(env.repo.validateCalls, 1);
      expect(env.store.value, local);
      expect(find.text('已拉起本机服务并完成配对'), findsOneWidget);
      expect(find.text('本机服务连接正常 · 已校验本机 Read Token'), findsOneWidget);
    },
  );

  testWidgets(
    'one-tap launch reports a backend startup failure without pairing',
    (tester) async {
      final backend = FakeLocalBackendSupervisor(
        result: const LocalBackendStatus(
          state: LocalBackendState.failed,
          message: '未找到 Node.js',
        ),
      );
      final env = await pumpSettings(tester, localBackend: backend);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      final launch = find.byKey(
        const ValueKey<String>('settings-launch-local'),
      );
      await scrollTo(tester, launch);
      await tester.tap(launch);
      await tester.pumpAndSettle();
      expect(backend.ensureRunningCalls, 1);
      expect(env.discovery.calls, 0);
      expect(env.store.value, const AppConfig(mode: AppMode.local));
      expect(find.text('本机后端启动失败：未找到 Node.js'), findsAtLeastNWidgets(1));
    },
  );

  testWidgets(
    'discovery failure shows an actionable error and keeps the cloud profile',
    (tester) async {
      const message =
          '未发现本机服务：请先在电脑上运行 token-pulse local（默认 http://127.0.0.1:8787），再点击“自动发现本机服务”';
      final discovery = FakeLocalDiscovery(
        error: const ApiException(
          code: 'local_unavailable',
          message: message,
          kind: ApiErrorKind.configuration,
        ),
      );
      final env = await pumpSettings(tester, discovery: discovery);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-pair-local')),
      );
      await tester.pumpAndSettle();

      expect(env.discovery.calls, 1);
      expect(env.repo.validateCalls, 0);
      expect(env.store.value, const AppConfig(mode: AppMode.local));
      expect(find.text('连接失败：$message'), findsOneWidget);
      expect(find.text('连接本机服务失败：$message'), findsOneWidget);
      final profiles = await env.store.readProfiles();
      expect(profiles.cloud, cloud);
      expect(profiles.hasLocal, isFalse);
    },
  );

  testWidgets(
    'rejected local token is not saved and the cloud profile stays intact',
    (tester) async {
      final repo = FakeRepository();
      repo.validateError = const ApiException(
        code: 'unauthorized',
        message: 'Read Token 无效',
        statusCode: 401,
        kind: ApiErrorKind.http,
      );
      final env = await pumpSettings(tester, repository: repo);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-pair-local')),
      );
      await tester.pumpAndSettle();

      expect(env.repo.validateCalls, 1);
      expect(env.store.value, const AppConfig(mode: AppMode.local));
      expect(find.text('连接失败：Read Token 无效或已失效，请在设置中重新配置'), findsOneWidget);
      expect(find.text('连接本机服务失败：Read Token 无效或已失效，请在设置中重新配置'), findsOneWidget);
      final profiles = await env.store.readProfiles();
      expect(profiles.cloud, cloud);
      expect(profiles.hasLocal, isFalse);
    },
  );

  testWidgets(
    'disconnecting the local profile keeps the cloud profile and restores it on switch',
    (tester) async {
      final env = await pumpSettings(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-pair-local')),
      );
      await tester.pumpAndSettle();
      expect(env.store.value, local);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-clear-local-connection')),
      );
      await tester.pumpAndSettle();
      expect(find.text('断开本机连接'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('dialog-cancel')));
      await tester.pumpAndSettle();
      expect(env.store.value, local);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-clear-local-connection')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
      await tester.pumpAndSettle();
      expect(env.store.value, const AppConfig(mode: AppMode.local));
      expect(find.text('已断开本机连接'), findsOneWidget);
      expect(
        find.text('尚未连接本机服务，请在电脑上启动 token-pulse local 后点击“自动发现本机服务”'),
        findsOneWidget,
      );
      final profiles = await env.store.readProfiles();
      expect(profiles.cloud, cloud);
      expect(profiles.hasLocal, isFalse);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-cloud')),
      );
      await tester.pumpAndSettle();
      expect(env.store.value, cloud);
      expect(
        tester
            .widget<TextField>(
              find.byKey(const ValueKey<String>('settings-base-url')),
            )
            .controller
            ?.text,
        'https://cloud.example/api/v1',
      );
    },
  );

  testWidgets(
    'auto-discovery attached to an external backend does not report it as stopped',
    (tester) async {
      final backend = FakeLocalBackendSupervisor();
      final env = await pumpSettings(tester, localBackend: backend);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-pair-local')),
      );
      await tester.pumpAndSettle();

      expect(env.discovery.calls, 1);
      expect(backend.ensureRunningCalls, 0);
      expect(env.store.value, local);
      expect(find.text('本机服务连接正常 · 已校验本机 Read Token'), findsOneWidget);
      expect(find.text('已连接到正在运行的本机后端（127.0.0.1:8787）'), findsOneWidget);
      expect(find.text('本机后端已停止'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('settings-restart-local-backend')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'toggles LAN access from the desktop settings card and copies pairing info',
    (tester) async {
      final clipboardCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
        clipboardCalls.add(call);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final backend = FakeLocalBackendSupervisor();
      final env = await pumpSettings(tester, localBackend: backend);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-pair-local')),
      );
      await tester.pumpAndSettle();
      expect(env.repo.calls.where((String call) => call == 'localLanInfo'), isNotEmpty);

      final lanSwitch = find.byKey(const ValueKey<String>('settings-lan-switch'));
      await scrollTo(tester, lanSwitch);
      expect(tester.widget<Switch>(lanSwitch).value, isFalse);
      expect(find.text('局域网访问已关闭 · 当前仅本机可访问（默认安全）'), findsOneWidget);

      await tester.tap(lanSwitch);
      await tester.pumpAndSettle();
      expect(env.repo.lanToggleRequests, <bool>[true]);
      expect(find.text('局域网访问已开启 · 同一 Wi‑Fi 下的手机可直连本机服务'), findsOneWidget);
      expect(find.text('http://192.168.1.20:8787/api/v1'), findsOneWidget);

      final copyButton = find.byKey(
        const ValueKey<String>('settings-copy-lan-pairing'),
      );
      await scrollTo(tester, copyButton);
      await tester.tap(copyButton);
      await tester.pumpAndSettle();
      final clipboard = clipboardCalls.where(
        (MethodCall call) => call.method == 'Clipboard.setData',
      );
      expect(clipboard, isNotEmpty);
      final arguments = clipboard.last.arguments as Map<Object?, Object?>;
      final copied = arguments['text'] as String;
      expect(copied, contains('http://192.168.1.20:8787/api/v1'));
      expect(copied, contains('tp_rd_local'));
    },
  );

  testWidgets(
    'manually saves a computer LAN address and Read Token on a phone',
    (tester) async {
      final env = await pumpSettings(tester);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-mode-local')),
      );
      await tester.pumpAndSettle();
      final urlField = find.byKey(
        const ValueKey<String>('settings-local-manual-url'),
      );
      final tokenField = find.byKey(
        const ValueKey<String>('settings-local-manual-token'),
      );
      await scrollTo(tester, urlField);
      await tester.enterText(urlField, 'http://192.168.1.50:8787');
      await scrollTo(tester, tokenField);
      await tester.enterText(tokenField, 'tp_rd_lan');
      final saveButton = find.byKey(
        const ValueKey<String>('settings-local-manual-save'),
      );
      await scrollTo(tester, saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      const expected = AppConfig(
        baseUrl: 'http://192.168.1.50:8787/api/v1',
        readToken: 'tp_rd_lan',
        mode: AppMode.local,
      );
      expect(env.repo.validateCalls, 1);
      expect(env.repo.lastValidated, expected);
      expect(env.store.value, expected);
      expect(find.text('已连接电脑局域网服务，数据将通过同一 Wi‑Fi 直接读取'), findsOneWidget);
    },
  );
}
