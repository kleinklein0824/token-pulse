import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/data/models/summary.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/data_providers.dart';
import 'package:token_pulse/providers/tray_provider.dart';
import 'package:token_pulse/providers/ui_state_providers.dart';
import 'package:token_pulse/router/app_router.dart';
import 'package:token_pulse/services/local_backend.dart';
import 'package:flutter/material.dart' show SizedBox;

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

class _OrderRecordingBackend extends FakeLocalBackendSupervisor {
  _OrderRecordingBackend(this.log)
      : super(initial: const LocalBackendStatus(state: LocalBackendState.running, owned: true, port: 8787));

  final List<String> log;

  @override
  Future<void> shutdown() async {
    log.add('shutdown');
    await super.shutdown();
  }
}

class _OrderRecordingTray extends FakeTrayPlatform {
  _OrderRecordingTray(this.log);

  final List<String> log;

  @override
  Future<void> quit() async {
    log.add('quit');
    await super.quit();
  }
}

const AppConfig _localConfig = AppConfig(baseUrl: 'http://127.0.0.1:8787/api/v1', readToken: 'local-token', mode: AppMode.local);
const LocalBackendStatus _runningBackend = LocalBackendStatus(state: LocalBackendState.running, owned: true, port: 8787);

Future<void> _flush() => Future<void>.delayed(const Duration(milliseconds: 10));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer makeContainer({
    required FakeTrayPlatform tray,
    required SharedPreferences prefs,
    FakeRepository? repository,
    InMemoryConfigStore? store,
    LocalBackendSupervisor? backend,
    GoRouter? router,
  }) {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        trayPlatformProvider.overrideWithValue(tray),
        repositoryProvider.overrideWithValue(repository ?? FakeRepository()),
        configStoreProvider.overrideWithValue(store ?? InMemoryConfigStore()),
        localBackendProvider.overrideWithValue(backend ?? NoopLocalBackendSupervisor()),
        if (router != null) routerProvider.overrideWithValue(router),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('tray text formatting', () {
    test('tooltip shows app name, today tokens and cost', () {
      expect(buildTrayTooltip(12400000, 1.85), 'TokenPulse · 今日 12.4M tokens · \$1.85');
      expect(buildTrayTooltip(0, 0), 'TokenPulse · 今日 0 tokens · \$0.00');
    });

    test('summary line is the read-only menu item', () {
      expect(buildTraySummary(12400000, 1.85), '今日 12.4M tokens · \$1.85');
    });
  });

  test('unsupported platforms expose no tray and skip native calls', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform(isSupported: false);
    final container = makeContainer(tray: tray, prefs: prefs);
    final state = container.read(trayControllerProvider);
    expect(state.supported, isFalse);
    expect(state.closeToTray, isTrue);

    await container.read(trayControllerProvider.notifier).initialize();
    await container.read(trayControllerProvider.notifier).setCloseToTray(false);
    expect(await container.read(trayControllerProvider.notifier).setAutoStart(true), isFalse);
    expect(await container.read(trayControllerProvider.notifier).toggleLan(), isFalse);
    expect(tray.calls, isEmpty);
    expect(container.read(trayControllerProvider).initialized, isFalse);
  });

  test('close-to-tray defaults to true, forwards to native and persists to prefs', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final container = makeContainer(tray: tray, prefs: prefs);
    final controller = container.read(trayControllerProvider.notifier);
    expect(container.read(trayControllerProvider).closeToTray, isTrue);

    await controller.initialize();
    expect(container.read(trayControllerProvider).initialized, isTrue);
    expect(container.read(trayControllerProvider).trayAvailable, isTrue);
    expect(tray.closeToTrayValues, [true]);
    expect(tray.calls.first, 'initialize');

    await controller.setCloseToTray(false);
    expect(container.read(trayControllerProvider).closeToTray, isFalse);
    expect(prefs.getBool(AppConstants.uiMinimizeToTrayKey), isFalse);
    expect(tray.closeToTrayValues.last, isFalse);

    // A fresh container hydrates the persisted choice.
    final restored = makeContainer(tray: FakeTrayPlatform(), prefs: prefs);
    expect(restored.read(trayControllerProvider).closeToTray, isFalse);
  });

  test('close-to-tray hydrates a persisted false preference', () async {
    final prefs = await mockPrefs({AppConstants.uiMinimizeToTrayKey: false});
    final container = makeContainer(tray: FakeTrayPlatform(), prefs: prefs);
    expect(container.read(trayControllerProvider).closeToTray, isFalse);
  });

  test('initialize fails soft when the native tray cannot be created', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform(initializeResult: false);
    final container = makeContainer(tray: tray, prefs: prefs);
    await container.read(trayControllerProvider.notifier).initialize();
    final state = container.read(trayControllerProvider);
    expect(state.initialized, isTrue);
    expect(state.trayAvailable, isFalse);
  });

  test('auto-start reads the registry state on initialize and syncs after writes', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform(autoStart: true);
    final container = makeContainer(tray: tray, prefs: prefs);
    final controller = container.read(trayControllerProvider.notifier);
    await controller.initialize();
    expect(container.read(trayControllerProvider).autoStart, isTrue);

    expect(await controller.setAutoStart(false), isTrue);
    expect(tray.autoStart, isFalse);
    expect(container.read(trayControllerProvider).autoStart, isFalse);
    expect(tray.calls.where((c) => c == 'getAutoStart').length, 2);
  });

  test('auto-start stays in sync with the registry when the write fails', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform(autoStart: false, autoStartSucceeds: false);
    final container = makeContainer(tray: tray, prefs: prefs);
    final controller = container.read(trayControllerProvider.notifier);
    await controller.initialize();
    expect(await controller.setAutoStart(true), isFalse);
    expect(container.read(trayControllerProvider).autoStart, isFalse);
  });

  test('tooltip and summary follow today usage', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final summary = SummaryResponse.fromJson(summaryJson(totalTokens: 12400000, estimatedCostUsd: 1.85));
    final repository = FakeRepository(
      summary: RepositoryResult<SummaryResponse>(data: summary, stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    );
    final container = makeContainer(
      tray: tray,
      prefs: prefs,
      repository: repository,
      store: InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'test-read-token')),
    );
    final controller = container.read(trayControllerProvider.notifier);
    await controller.initialize();
    await container.read(todaySummaryProvider.future);
    await _flush();
    expect(tray.tooltips.last, 'TokenPulse · 今日 12.4M tokens · \$1.85');
    expect(tray.summaries.last, '今日 12.4M tokens · \$1.85');
    expect(tray.calls.indexOf('setTooltip'), lessThan(tray.calls.indexOf('setSummary')));
  });

  test('local mode pushes LAN availability and toggles it through the repository', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final repository = FakeRepository();
    final backend = FakeLocalBackendSupervisor(initial: _runningBackend);
    final container = makeContainer(
      tray: tray,
      prefs: prefs,
      repository: repository,
      backend: backend,
      store: InMemoryConfigStore(_localConfig),
    );
    final controller = container.read(trayControllerProvider.notifier);
    await controller.initialize();
    await container.read(configProvider.future);
    await _flush();
    expect(container.read(trayControllerProvider).lanAvailable, isTrue);
    expect(container.read(trayControllerProvider).lanEnabled, isFalse);
    expect(tray.lanStates.last, (available: true, enabled: false));

    expect(await controller.toggleLan(), isTrue);
    expect(repository.lanToggleRequests, [true]);
    expect(container.read(trayControllerProvider).lanEnabled, isTrue);
    expect(container.read(trayControllerProvider).lanBusy, isFalse);
    expect(tray.lanStates.last, (available: true, enabled: true));

    expect(await controller.toggleLan(), isTrue);
    expect(repository.lanToggleRequests, [true, false]);
    expect(container.read(trayControllerProvider).lanEnabled, isFalse);
  });

  test('LAN stays unavailable when the backend is not running or mode is cloud', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final container = makeContainer(
      tray: tray,
      prefs: prefs,
      store: InMemoryConfigStore(_localConfig),
      backend: FakeLocalBackendSupervisor(initial: const LocalBackendStatus(state: LocalBackendState.unavailable)),
    );
    final controller = container.read(trayControllerProvider.notifier);
    await controller.initialize();
    await container.read(configProvider.future);
    await _flush();
    expect(container.read(trayControllerProvider).lanAvailable, isFalse);
    expect(tray.lanStates.last, (available: false, enabled: false));
    expect(await controller.toggleLan(), isFalse);
    expect(tray.lanStates.last, (available: false, enabled: false));
  });

  test('LAN toggle failure restores the backend state', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final repository = FakeRepository()..localLanToggleError = Exception('boom');
    final container = makeContainer(
      tray: tray,
      prefs: prefs,
      repository: repository,
      backend: FakeLocalBackendSupervisor(initial: _runningBackend),
      store: InMemoryConfigStore(_localConfig),
    );
    final controller = container.read(trayControllerProvider.notifier);
    await controller.initialize();
    await container.read(configProvider.future);
    await _flush();
    expect(await controller.toggleLan(), isFalse);
    final state = container.read(trayControllerProvider);
    expect(state.lanBusy, isFalse);
    expect(state.lanEnabled, isFalse);
    expect(state.lanAvailable, isTrue);
  });

  test('show action brings the window back without changing the route', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final router = GoRouter(initialLocation: '/settings', routes: [
      GoRoute(path: '/overview', builder: (_, _) => const SizedBox.shrink()),
      GoRoute(path: '/settings', builder: (_, _) => const SizedBox.shrink()),
    ]);
    addTearDown(router.dispose);
    final container = makeContainer(tray: tray, prefs: prefs, router: router);
    await container.read(trayControllerProvider.notifier).initialize();
    tray.emit('show');
    await _flush();
    expect(tray.showWindowCalls, 1);
    expect(container.read(usageIslandOpenProvider), isFalse);
    expect(router.routeInformationProvider.value.uri.path, '/settings');
  });

  test('openDashboard shows the window and navigates to the overview', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final router = GoRouter(initialLocation: '/settings', routes: [
      GoRoute(path: '/overview', builder: (_, _) => const SizedBox.shrink()),
      GoRoute(path: '/settings', builder: (_, _) => const SizedBox.shrink()),
    ]);
    addTearDown(router.dispose);
    final container = makeContainer(tray: tray, prefs: prefs, router: router);
    await container.read(trayControllerProvider.notifier).initialize();
    tray.emit('openDashboard');
    await _flush();
    expect(tray.showWindowCalls, 1);
    expect(router.routeInformationProvider.value.uri.path, '/overview');
  });

  test('openIsland shows the window, navigates and opens the usage island', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final router = GoRouter(initialLocation: '/settings', routes: [
      GoRoute(path: '/overview', builder: (_, _) => const SizedBox.shrink()),
      GoRoute(path: '/settings', builder: (_, _) => const SizedBox.shrink()),
    ]);
    addTearDown(router.dispose);
    final container = makeContainer(tray: tray, prefs: prefs, router: router);
    await container.read(trayControllerProvider.notifier).initialize();
    tray.emit('openIsland');
    await _flush();
    expect(tray.showWindowCalls, 1);
    expect(router.routeInformationProvider.value.uri.path, '/overview');
    expect(container.read(usageIslandOpenProvider), isTrue);
    container.read(usageIslandOpenProvider.notifier).close();
    expect(container.read(usageIslandOpenProvider), isFalse);
  });

  test('tray toggleLan action reuses the local LAN endpoint', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final repository = FakeRepository();
    final container = makeContainer(
      tray: tray,
      prefs: prefs,
      repository: repository,
      backend: FakeLocalBackendSupervisor(initial: _runningBackend),
      store: InMemoryConfigStore(_localConfig),
    );
    await container.read(trayControllerProvider.notifier).initialize();
    await container.read(configProvider.future);
    await _flush();
    tray.emit('toggleLan');
    await _flush();
    expect(repository.lanToggleRequests, [true]);
    expect(container.read(trayControllerProvider).lanEnabled, isTrue);
  });

  test('exit action shuts down the local backend before quitting the app', () async {
    final prefs = await mockPrefs();
    final log = <String>[];
    final tray = _OrderRecordingTray(log);
    final backend = _OrderRecordingBackend(log);
    final container = makeContainer(tray: tray, prefs: prefs, backend: backend);
    await container.read(trayControllerProvider.notifier).initialize();
    tray.emit('exit');
    await _flush();
    expect(log, ['shutdown', 'quit']);
    expect(backend.shutdownCalls, 1);
    expect(tray.quitCalls, 1);
  });

  test('exit still quits when backend shutdown throws', () async {
    final prefs = await mockPrefs();
    final tray = FakeTrayPlatform();
    final backend = _ThrowingShutdownBackend();
    final container = makeContainer(tray: tray, prefs: prefs, backend: backend);
    await container.read(trayControllerProvider.notifier).initialize();
    await container.read(trayControllerProvider.notifier).exitApp();
    expect(backend.shutdownCalls, 1);
    expect(tray.quitCalls, 1);
  });
}

class _ThrowingShutdownBackend extends FakeLocalBackendSupervisor {
  @override
  Future<void> shutdown() async {
    shutdownCalls++;
    throw StateError('backend already gone');
  }
}
