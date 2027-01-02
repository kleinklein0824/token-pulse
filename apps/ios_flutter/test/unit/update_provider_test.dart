import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/update_provider.dart';
import 'package:token_pulse/services/update_checker.dart';

import '../helpers/pump.dart' show mockPrefs;

class _FakeUpdateChecker extends UpdateChecker {
  AppRelease? release;
  Object? error;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<AppRelease?> fetchLatestRelease() async {
    calls++;
    final Completer<void>? pending = gate;
    if (pending != null) await pending.future;
    final Object? failure = error;
    if (failure != null) throw failure;
    return release;
  }
}

AppRelease _release(String version) => AppRelease(
      version: version,
      tagName: 'v$version',
      htmlUrl: 'https://github.com/kleinklein0824/token-pulse/releases/tag/v$version',
      name: 'TokenPulse $version',
    );

ProviderContainer _container({
  required SharedPreferences prefs,
  required _FakeUpdateChecker checker,
  required DateTime Function() clock,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      sharedPreferencesProvider.overrideWithValue(prefs),
      nowProvider.overrideWithValue(clock),
      updateCheckerProvider.overrideWithValue(checker),
    ],
  );
  addTearDown(container.dispose);
  // 保持监听，避免 provider 在测试期间被自动释放。
  container.listen(updateCheckControllerProvider, (_, _) {});
  return container;
}

void main() {
  test('无缓存时冷启动为 idle，当前版本来自 AppConstants', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker();
    final DateTime fixedNow = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => fixedNow);

    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(state.status, UpdateCheckStatus.idle);
    expect(state.currentVersion, AppConstants.appVersion);
    expect(state.latest, isNull);
    expect(state.lastCheckedAt, isNull);
    expect(state.error, isNull);
    expect(checker.calls, 0);
  });

  test('缓存 release 版本更高时冷启动即 updateAvailable', () async {
    final AppRelease cached = _release('99.0.0');
    final DateTime last = DateTime(2026, 4, 30, 12);
    final SharedPreferences prefs = await mockPrefs(<String, Object>{
      AppConstants.updateLastCheckKey: last.millisecondsSinceEpoch,
      AppConstants.updateLatestReleaseKey: jsonEncode(cached.toJson()),
    });
    final _FakeUpdateChecker checker = _FakeUpdateChecker();
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => DateTime(2026, 5, 1, 9));

    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(state.status, UpdateCheckStatus.updateAvailable);
    expect(state.latest, cached);
    expect(state.error, isNull);
    expect(state.lastCheckedAt, last);
    expect(checker.calls, 0, reason: '冷启动只读缓存，不主动发起网络请求');
  });

  test('缓存 release 不高于当前版本或缓存损坏时为 idle', () async {
    final SharedPreferences same = await mockPrefs(<String, Object>{
      AppConstants.updateLatestReleaseKey: jsonEncode(_release(AppConstants.appVersion).toJson()),
    });
    expect(
      _container(prefs: same, checker: _FakeUpdateChecker(), clock: () => DateTime(2026, 5, 1))
          .read(updateCheckControllerProvider)
          .status,
      UpdateCheckStatus.idle,
    );

    final SharedPreferences older = await mockPrefs(<String, Object>{
      AppConstants.updateLatestReleaseKey: jsonEncode(_release('0.0.1').toJson()),
    });
    expect(
      _container(prefs: older, checker: _FakeUpdateChecker(), clock: () => DateTime(2026, 5, 1))
          .read(updateCheckControllerProvider)
          .status,
      UpdateCheckStatus.idle,
    );

    final SharedPreferences broken = await mockPrefs(<String, Object>{
      AppConstants.updateLatestReleaseKey: '{not valid json',
      AppConstants.updateLastCheckKey: 'not-an-int',
    });
    final UpdateCheckState brokenState =
        _container(prefs: broken, checker: _FakeUpdateChecker(), clock: () => DateTime(2026, 5, 1))
            .read(updateCheckControllerProvider);
    expect(brokenState.status, UpdateCheckStatus.idle);
    expect(brokenState.latest, isNull);
    expect(brokenState.lastCheckedAt, isNull);
  });

  test('自动检查发现新版本：updateAvailable，缓存与时间戳写回 prefs', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()..release = _release('99.0.0');
    final DateTime fixedNow = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => fixedNow);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);

    await controller.maybeCheckOnStartup();

    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(checker.calls, 1);
    expect(state.status, UpdateCheckStatus.updateAvailable);
    expect(state.latest?.version, '99.0.0');
    expect(state.error, isNull);
    expect(state.lastCheckedAt, fixedNow);
    expect(prefs.getInt(AppConstants.updateLastCheckKey), fixedNow.millisecondsSinceEpoch);
    final String? cachedRaw = prefs.getString(AppConstants.updateLatestReleaseKey);
    expect(cachedRaw, isNotNull);
    final AppRelease? cached = AppRelease.fromJson(jsonDecode(cachedRaw!));
    expect(cached?.version, '99.0.0');
    expect(cached?.htmlUrl, 'https://github.com/kleinklein0824/token-pulse/releases/tag/v99.0.0');
  });

  test('自动检查已是最新：同版本或更低版本得到 upToDate', () async {
    for (final String version in <String>[AppConstants.appVersion, '0.0.1']) {
      final SharedPreferences prefs = await mockPrefs();
      final _FakeUpdateChecker checker = _FakeUpdateChecker()..release = _release(version);
      final DateTime fixedNow = DateTime(2026, 5, 1, 9);
      final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => fixedNow);
      await container.read(updateCheckControllerProvider.notifier).checkForUpdates();

      final UpdateCheckState state = container.read(updateCheckControllerProvider);
      expect(state.status, UpdateCheckStatus.upToDate, reason: version);
      expect(state.latest?.version, version);
      expect(state.error, isNull);
      expect(state.lastCheckedAt, fixedNow);
      expect(prefs.getInt(AppConstants.updateLastCheckKey), fixedNow.millisecondsSinceEpoch);
    }
  });

  test('自动检查失败静默回到 idle、无 error，且仍记录时间戳', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()..release = null;
    final DateTime fixedNow = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => fixedNow);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);

    await controller.maybeCheckOnStartup();

    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(checker.calls, 1);
    expect(state.status, UpdateCheckStatus.idle);
    expect(state.error, isNull);
    expect(state.latest, isNull);
    expect(state.lastCheckedAt, fixedNow);
    expect(prefs.getInt(AppConstants.updateLastCheckKey), fixedNow.millisecondsSinceEpoch);
    expect(prefs.getString(AppConstants.updateLatestReleaseKey), isNull);

    // 失败后同样受每日节流限制，不会每次启动都重试。
    await controller.maybeCheckOnStartup();
    expect(checker.calls, 1);
  });

  test('手动检查失败：status=failed、固定中文 error、不暴露原始异常', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()
      ..error = Exception('socket leak: secret-local-path');
    final DateTime fixedNow = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => fixedNow);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);

    await controller.checkForUpdates(manual: true);

    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(checker.calls, 1);
    expect(state.status, UpdateCheckStatus.failed);
    expect(state.error, '检查更新失败，请稍后重试');
    expect(state.error, isNot(contains('Exception')));
    expect(state.error, isNot(contains('secret-local-path')));
    expect(state.latest, isNull);
    expect(state.lastCheckedAt, fixedNow);
    expect(prefs.getInt(AppConstants.updateLastCheckKey), fixedNow.millisecondsSinceEpoch);
  });

  test('每日节流：24 小时内自动检查不重复请求，跨天后再次检查', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()..release = _release('99.0.0');
    DateTime now = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => now);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);

    await controller.maybeCheckOnStartup();
    expect(checker.calls, 1);
    expect(container.read(updateCheckControllerProvider).lastCheckedAt, DateTime(2026, 5, 1, 9));

    // 23 小时 59 分后仍在节流窗口内。
    now = DateTime(2026, 5, 2, 8, 59);
    await controller.maybeCheckOnStartup();
    await controller.checkForUpdates();
    expect(checker.calls, 1);
    expect(container.read(updateCheckControllerProvider).lastCheckedAt, DateTime(2026, 5, 1, 9));

    // 跨过 24 小时后再次自动检查。
    now = DateTime(2026, 5, 2, 9);
    await controller.maybeCheckOnStartup();
    expect(checker.calls, 2);
    expect(container.read(updateCheckControllerProvider).status, UpdateCheckStatus.updateAvailable);
    expect(container.read(updateCheckControllerProvider).lastCheckedAt, DateTime(2026, 5, 2, 9));
    expect(prefs.getInt(AppConstants.updateLastCheckKey), DateTime(2026, 5, 2, 9).millisecondsSinceEpoch);
  });

  test('手动检查绕过每日节流并更新缓存', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()..release = _release('99.0.0');
    DateTime now = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => now);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);

    await controller.checkForUpdates();
    expect(checker.calls, 1);

    now = DateTime(2026, 5, 1, 10);
    checker.release = _release('99.0.0');
    await controller.checkForUpdates(manual: true);
    expect(checker.calls, 2);
    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(state.status, UpdateCheckStatus.updateAvailable);
    expect(state.latest?.version, '99.0.0');
    expect(state.lastCheckedAt, now);
    expect(prefs.getInt(AppConstants.updateLastCheckKey), now.millisecondsSinceEpoch);
    expect(AppRelease.fromJson(jsonDecode(prefs.getString(AppConstants.updateLatestReleaseKey)!))?.version, '99.0.0');
  });

  test('节流状态持久化：新容器在同一天内不重复自动请求，仍显示缓存徽章', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()..release = _release('99.0.0');
    final DateTime fixedNow = DateTime(2026, 5, 1, 9);
    final ProviderContainer first = _container(prefs: prefs, checker: checker, clock: () => fixedNow);
    await first.read(updateCheckControllerProvider.notifier).maybeCheckOnStartup();
    expect(checker.calls, 1);

    final ProviderContainer second = _container(prefs: prefs, checker: checker, clock: () => fixedNow);
    expect(second.read(updateCheckControllerProvider).status, UpdateCheckStatus.updateAvailable);
    await second.read(updateCheckControllerProvider.notifier).maybeCheckOnStartup();
    expect(checker.calls, 1, reason: '同一天内的新容器仍处于每日节流窗口');
  });

  test('手动失败后可在节流窗口内重试，成功后清除错误并回到 updateAvailable', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()..error = Exception('offline');
    DateTime now = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => now);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);

    await controller.checkForUpdates(manual: true);
    expect(container.read(updateCheckControllerProvider).status, UpdateCheckStatus.failed);
    expect(container.read(updateCheckControllerProvider).error, '检查更新失败，请稍后重试');

    now = DateTime(2026, 5, 1, 9, 5);
    checker
      ..error = null
      ..release = _release('99.0.0');
    await controller.checkForUpdates(manual: true);
    expect(checker.calls, 2);
    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(state.status, UpdateCheckStatus.updateAvailable);
    expect(state.error, isNull);
    expect(state.latest?.version, '99.0.0');
    expect(state.lastCheckedAt, now);
  });

  test('自动检查成功后再失败（跨天后）静默回到 idle 并清除旧徽章缓存', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()..release = _release('99.0.0');
    DateTime now = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => now);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);
    await controller.maybeCheckOnStartup();
    expect(container.read(updateCheckControllerProvider).status, UpdateCheckStatus.updateAvailable);

    now = DateTime(2026, 5, 2, 10);
    checker.release = null;
    await controller.maybeCheckOnStartup();
    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(checker.calls, 2);
    expect(state.status, UpdateCheckStatus.idle);
    expect(state.error, isNull);
    expect(state.latest, isNull);
    expect(state.lastCheckedAt, now);
  });

  test('正在检查时重复调用不会并发重复请求', () async {
    final SharedPreferences prefs = await mockPrefs();
    final _FakeUpdateChecker checker = _FakeUpdateChecker()
      ..release = _release('99.0.0')
      ..gate = Completer<void>();
    final DateTime fixedNow = DateTime(2026, 5, 1, 9);
    final ProviderContainer container = _container(prefs: prefs, checker: checker, clock: () => fixedNow);
    final UpdateCheckController controller = container.read(updateCheckControllerProvider.notifier);

    final Future<void> first = controller.checkForUpdates(manual: true);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(updateCheckControllerProvider).status, UpdateCheckStatus.checking);
    await controller.checkForUpdates(manual: true);
    expect(checker.calls, 1);

    checker.gate!.complete();
    await first;
    final UpdateCheckState state = container.read(updateCheckControllerProvider);
    expect(state.status, UpdateCheckStatus.updateAvailable);
    expect(state.lastCheckedAt, fixedNow);
  });

  test('UpdateCheckState.copyWith 可显式清空可空字段', () async {
    final AppRelease release = _release('99.0.0');
    final UpdateCheckState state = UpdateCheckState(
      status: UpdateCheckStatus.failed,
      latest: release,
      lastCheckedAt: DateTime(2026, 5, 1),
      error: 'x',
    );
    final UpdateCheckState cleared = state.copyWith(latest: null, lastCheckedAt: null, error: null);
    expect(cleared.status, UpdateCheckStatus.failed);
    expect(cleared.latest, isNull);
    expect(cleared.lastCheckedAt, isNull);
    expect(cleared.error, isNull);
    final UpdateCheckState kept = state.copyWith(status: UpdateCheckStatus.checking);
    expect(kept.latest, release);
    expect(kept.lastCheckedAt, DateTime(2026, 5, 1));
    expect(kept.error, 'x');
  });

  group('openExternalLink', () {
    test('拒绝非 https 链接，不抛异常', () async {
      expect(await openExternalLink(Uri.parse('http://github.com/kleinklein0824/token-pulse/releases')), isFalse);
      expect(await openExternalLink(Uri.parse('ftp://github.com/kleinklein0824/token-pulse/releases')), isFalse);
      expect(await openExternalLink(Uri.parse('file:///C:/secret.txt')), isFalse);
      expect(await openExternalLink(Uri.parse('tokenpulse://open')), isFalse);
    });
  });
}
