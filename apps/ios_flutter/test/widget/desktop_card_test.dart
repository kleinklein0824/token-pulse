import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/features/settings/desktop_card.dart';
import 'package:token_pulse/features/settings/settings_page.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/tray_provider.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

const _card = ValueKey<String>('settings-desktop-card');
const _minimize = ValueKey<String>('settings-minimize-to-tray');
const _autoStart = ValueKey<String>('settings-auto-start');

void main() {
  Future<({FakeTrayPlatform tray, SharedPreferences prefs})> pumpCard(
    WidgetTester tester, {
    bool supported = true,
    bool initializeResult = true,
    bool autoStart = false,
    bool autoStartSucceeds = true,
    Map<String, Object> prefsValues = const <String, Object>{},
    bool settle = true,
  }) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs(prefsValues);
    final tray = FakeTrayPlatform(
      isSupported: supported,
      initializeResult: initializeResult,
      autoStart: autoStart,
      autoStartSucceeds: autoStartSucceeds,
    );
    await pumpPage(
      tester,
      child: const SingleChildScrollView(child: DesktopCard()),
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        trayPlatformProvider.overrideWithValue(tray),
      ],
      settle: settle,
    );
    return (tray: tray, prefs: prefs);
  }

  testWidgets('hidden entirely on platforms without a tray', (tester) async {
    await pumpCard(tester, supported: false);
    expect(find.byKey(_card), findsNothing);
    expect(find.text('桌面常驻'), findsNothing);
    expect(find.byKey(_minimize), findsNothing);
    expect(find.byKey(_autoStart), findsNothing);
  });

  testWidgets('shows both switches with minimize-to-tray enabled by default', (tester) async {
    final env = await pumpCard(tester);
    expect(find.byKey(_card), findsOneWidget);
    expect(find.text('桌面常驻'), findsOneWidget);
    expect(find.text('关闭窗口时最小化到托盘'), findsOneWidget);
    expect(find.text('Windows 开机自动启动'), findsOneWidget);
    expect(find.textContaining('--minimized'), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(_minimize)).value, isTrue);
    expect(tester.widget<Switch>(find.byKey(_autoStart)).value, isFalse);
    expect(env.tray.calls, isEmpty);
  });

  testWidgets('turning off minimize-to-tray persists and notifies native', (tester) async {
    final env = await pumpCard(tester);
    await tester.tap(find.byKey(_minimize));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byKey(_minimize)).value, isFalse);
    expect(env.prefs.getBool(AppConstants.uiMinimizeToTrayKey), isFalse);
    expect(env.tray.closeToTrayValues.last, isFalse);

    await tester.tap(find.byKey(_minimize));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byKey(_minimize)).value, isTrue);
    expect(env.prefs.getBool(AppConstants.uiMinimizeToTrayKey), isTrue);
    expect(env.tray.closeToTrayValues.last, isTrue);
  });

  testWidgets('hydrates a persisted disabled minimize-to-tray preference', (tester) async {
    await pumpCard(tester, prefsValues: {AppConstants.uiMinimizeToTrayKey: false});
    expect(tester.widget<Switch>(find.byKey(_minimize)).value, isFalse);
  });

  testWidgets('toggling auto-start writes the registry and reflects the readback', (tester) async {
    final env = await pumpCard(tester);
    await tester.tap(find.byKey(_autoStart));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byKey(_autoStart)).value, isTrue);
    expect(env.tray.autoStart, isTrue);
    expect(env.tray.calls, contains('setAutoStart'));

    await tester.tap(find.byKey(_autoStart));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byKey(_autoStart)).value, isFalse);
    expect(env.tray.autoStart, isFalse);
  });

  testWidgets('auto-start reflects the registry state read on startup', (tester) async {
    final env = await pumpCard(tester, autoStart: true);
    final container = ProviderScope.containerOf(tester.element(find.byKey(_card)));
    await container.read(trayControllerProvider.notifier).initialize();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byKey(_autoStart)).value, isTrue);
    expect(env.tray.calls.first, 'initialize');
  });

  testWidgets('failed auto-start write shows a SnackBar and keeps the registry state', (tester) async {
    final env = await pumpCard(tester, autoStartSucceeds: false);
    await tester.tap(find.byKey(_autoStart));
    await tester.pumpAndSettle();
    expect(find.text('无法更新开机自动启动设置，请稍后重试'), findsOneWidget);
    expect(tester.widget<Switch>(find.byKey(_autoStart)).value, isFalse);
    expect(env.tray.autoStart, isFalse);
  });

  testWidgets('warns when the native tray icon could not be created', (tester) async {
    await pumpCard(tester, initializeResult: false);
    expect(find.textContaining('系统托盘暂不可用'), findsNothing);
    final container = ProviderScope.containerOf(tester.element(find.byKey(_card)));
    await container.read(trayControllerProvider.notifier).initialize();
    await tester.pumpAndSettle();
    expect(find.text('系统托盘暂不可用，关闭窗口将保持原有退出行为'), findsOneWidget);
  });

  testWidgets('settings page shows the desktop card on Windows and hides it when unsupported', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final store = InMemoryConfigStore();
    await pumpPage(
      tester,
      child: const SettingsPage(),
      overrides: testOverrides(prefs: prefs, repository: repo, configStore: store, trayPlatform: FakeTrayPlatform()),
    );
    await scrollTo(tester, find.byKey(_card));
    expect(find.byKey(_card), findsOneWidget);
    expect(find.text('关闭窗口时最小化到托盘'), findsOneWidget);
    expect(find.text('Windows 开机自动启动'), findsOneWidget);
  });

  testWidgets('settings page hides the desktop card on unsupported platforms', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final store = InMemoryConfigStore();
    await pumpPage(
      tester,
      child: const SettingsPage(),
      overrides: testOverrides(
        prefs: prefs,
        repository: repo,
        configStore: store,
        trayPlatform: FakeTrayPlatform(isSupported: false),
      ),
    );
    await scrollTo(tester, find.byKey(const ValueKey<String>('settings-actions')));
    expect(find.byKey(_card, skipOffstage: false), findsNothing);
    expect(find.text('关闭窗口时最小化到托盘', skipOffstage: false), findsNothing);
  });
}
