import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/features/settings/about_card.dart';
import 'package:token_pulse/providers/update_provider.dart';
import 'package:token_pulse/services/update_checker.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

class _FakeUpdateChecker extends UpdateChecker {
  _FakeUpdateChecker([this.release]);

  AppRelease? release;
  Completer<void>? gate;
  int calls = 0;

  @override
  Future<AppRelease?> fetchLatestRelease() async {
    calls++;
    final Completer<void>? pending = gate;
    if (pending != null) await pending.future;
    return release;
  }
}

AppRelease _release(String version) => AppRelease(
      version: version,
      tagName: 'v$version',
      htmlUrl: 'https://github.com/kleinklein0824/token-pulse/releases/tag/v$version',
      name: 'TokenPulse $version',
    );

Future<void> _pumpAbout(
  WidgetTester tester, {
  required _FakeUpdateChecker checker,
  required ThemeMode themeMode,
  SharedPreferences? prefs,
  Future<bool> Function(Uri uri)? opener,
}) async {
  setPhoneViewport(tester);
  final SharedPreferences preferences = prefs ?? await mockPrefs();
  await pumpPage(
    tester,
    themeMode: themeMode,
    child: const SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: AboutCard(),
    ),
    overrides: <Override>[
      ...testOverrides(prefs: preferences, repository: FakeRepository()),
      updateCheckerProvider.overrideWithValue(checker),
      externalLinkOpenerProvider.overrideWithValue(opener ?? (Uri uri) async => true),
    ],
  );
}

Future<void> _clearTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  const ValueKey<String> cardKey = ValueKey<String>('settings-about-card');
  const ValueKey<String> versionKey = ValueKey<String>('settings-about-version');
  const ValueKey<String> checkKey = ValueKey<String>('settings-check-update');
  const ValueKey<String> badgeKey = ValueKey<String>('settings-update-badge');
  const ValueKey<String> openKey = ValueKey<String>('settings-open-release');
  const ValueKey<String> statusKey = ValueKey<String>('settings-update-status');
  const ValueKey<String> failedKey = ValueKey<String>('settings-update-failed');
  const List<ThemeMode> themes = <ThemeMode>[ThemeMode.dark, ThemeMode.light];

  testWidgets('renders logo, title and version in dark and light without overflow', (tester) async {
    for (final ThemeMode mode in themes) {
      final _FakeUpdateChecker checker = _FakeUpdateChecker();
      await _pumpAbout(tester, checker: checker, themeMode: mode);

      expect(find.byKey(cardKey), findsOneWidget);
      expect(find.text('关于 TokenPulse'), findsOneWidget);
      final Finder versionFinder = find.byKey(versionKey);
      expect(versionFinder, findsOneWidget);
      expect(textOf(tester, versionFinder), '当前版本 v${AppConstants.appVersion}');

      final Image logo = tester.widget<Image>(find.byKey(const ValueKey<String>('settings-about-logo')));
      expect(logo.width, 44);
      expect(logo.height, 44);
      expect(logo.fit, BoxFit.cover);
      expect((logo.image as AssetImage).assetName, 'assets/branding/logo-icon.png');

      final Finder checkFinder = find.byKey(checkKey);
      expect(checkFinder, findsOneWidget);
      expect(find.descendant(of: checkFinder, matching: find.text('检查更新')), findsOneWidget);
      expect(tester.widget<OutlinedButton>(checkFinder).onPressed, isNotNull);
      expect(find.byKey(badgeKey), findsNothing);
      expect(find.byKey(openKey), findsNothing);
      expect(find.byKey(statusKey), findsNothing);
      expect(find.byKey(failedKey), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull, reason: 'theme $mode 下不应溢出或抛异常');

      await _clearTree(tester);
    }
  });

  testWidgets('tapping check update shows the update badge and release button', (tester) async {
    for (final ThemeMode mode in themes) {
      final _FakeUpdateChecker checker = _FakeUpdateChecker(_release('99.0.0'));
      await _pumpAbout(tester, checker: checker, themeMode: mode);

      await tester.tap(find.byKey(checkKey));
      await tester.pumpAndSettle();

      expect(checker.calls, 1);
      final Finder badge = find.byKey(badgeKey);
      expect(badge, findsOneWidget);
      expect(find.descendant(of: badge, matching: find.text('发现新版本 v99.0.0')), findsOneWidget);

      final Finder openFinder = find.byKey(openKey);
      expect(openFinder, findsOneWidget);
      expect(textOf(tester, openFinder), '查看 Release 页面');
      expect(find.byKey(statusKey), findsNothing);
      expect(find.byKey(failedKey), findsNothing);
      expect(tester.takeException(), isNull, reason: 'theme $mode 下不应溢出或抛异常');

      await _clearTree(tester);
    }
  });

  testWidgets('checking disables the button and shows a small progress indicator', (tester) async {
    final _FakeUpdateChecker checker = _FakeUpdateChecker(_release('99.0.0'))..gate = Completer<void>();
    await _pumpAbout(tester, checker: checker, themeMode: ThemeMode.light);

    await tester.tap(find.byKey(checkKey));
    await tester.pump();

    final Finder checkFinder = find.byKey(checkKey);
    expect(tester.widget<OutlinedButton>(checkFinder).onPressed, isNull);
    expect(find.descendant(of: checkFinder, matching: find.text('检查中…')), findsOneWidget);
    expect(find.descendant(of: checkFinder, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
    expect(find.byKey(badgeKey), findsNothing);
    expect(checker.calls, 1);

    // 禁用状态下再次点击不会发起第二次请求。
    await tester.tap(checkFinder, warnIfMissed: false);
    await tester.pump();
    expect(checker.calls, 1);

    checker.gate!.complete();
    await tester.pumpAndSettle();

    expect(checker.calls, 1);
    expect(find.byKey(badgeKey), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.widget<OutlinedButton>(find.byKey(checkKey)).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping open release passes the release URL to the opener', (tester) async {
    for (final ThemeMode mode in themes) {
      final _FakeUpdateChecker checker = _FakeUpdateChecker(_release('99.0.0'));
      final List<Uri> opened = <Uri>[];
      await _pumpAbout(
        tester,
        checker: checker,
        themeMode: mode,
        opener: (Uri uri) async {
          opened.add(uri);
          return true;
        },
      );

      await tester.tap(find.byKey(checkKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(openKey));
      await tester.pumpAndSettle();

      expect(opened, <Uri>[
        Uri.parse('https://github.com/kleinklein0824/token-pulse/releases/tag/v99.0.0'),
      ]);
      expect(find.text('无法打开浏览器，请手动访问 GitHub Releases'), findsNothing);
      expect(tester.takeException(), isNull);

      await _clearTree(tester);
    }
  });

  testWidgets('opener failure shows a fixed SnackBar without raw exception text', (tester) async {
    final List<Future<bool> Function(Uri)> failingOpeners = <Future<bool> Function(Uri)>[
      (Uri uri) async => false,
      (Uri uri) async => throw Exception('no browser plugin'),
    ];
    for (final Future<bool> Function(Uri) opener in failingOpeners) {
      final _FakeUpdateChecker checker = _FakeUpdateChecker(_release('99.0.0'));
      await _pumpAbout(tester, checker: checker, themeMode: ThemeMode.dark, opener: opener);

      await tester.tap(find.byKey(checkKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(openKey));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('无法打开浏览器，请手动访问 GitHub Releases'), findsOneWidget);
      expect(find.textContaining('no browser plugin'), findsNothing);

      // 让 SnackBar 自动消失并清理挂起的计时器。
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await _clearTree(tester);
    }
  });

  testWidgets('up to date shows a quiet success row', (tester) async {
    for (final ThemeMode mode in themes) {
      final _FakeUpdateChecker checker = _FakeUpdateChecker(_release(AppConstants.appVersion));
      await _pumpAbout(tester, checker: checker, themeMode: mode);

      await tester.tap(find.byKey(checkKey));
      await tester.pumpAndSettle();

      final Finder statusFinder = find.byKey(statusKey);
      expect(statusFinder, findsOneWidget);
      expect(find.descendant(of: statusFinder, matching: find.text('已是最新版本')), findsOneWidget);
      expect(find.byKey(badgeKey), findsNothing);
      expect(find.byKey(openKey), findsNothing);
      expect(find.byKey(failedKey), findsNothing);
      expect(tester.takeException(), isNull, reason: 'theme $mode 下不应溢出或抛异常');

      await _clearTree(tester);
    }
  });

  testWidgets('failed check shows the fixed Chinese message only', (tester) async {
    for (final ThemeMode mode in themes) {
      final _FakeUpdateChecker checker = _FakeUpdateChecker();
      await _pumpAbout(tester, checker: checker, themeMode: mode);

      await tester.tap(find.byKey(checkKey));
      await tester.pumpAndSettle();

      expect(checker.calls, 1);
      expect(find.byKey(failedKey), findsOneWidget);
      expect(find.text('检查更新失败，请稍后重试'), findsOneWidget);
      expect(find.byKey(badgeKey), findsNothing);
      expect(find.byKey(openKey), findsNothing);
      expect(find.byKey(statusKey), findsNothing);
      expect(find.textContaining('Exception'), findsNothing);
      expect(tester.takeException(), isNull, reason: 'theme $mode 下不应溢出或抛异常');

      await _clearTree(tester);
    }
  });

  testWidgets('cached newer release shows the badge immediately without network', (tester) async {
    final AppRelease cached = _release('99.0.0');
    final SharedPreferences prefs = await mockPrefs(<String, Object>{
      AppConstants.updateLastCheckKey: DateTime(2026, 4, 30, 12).millisecondsSinceEpoch,
      AppConstants.updateLatestReleaseKey: jsonEncode(cached.toJson()),
    });
    for (final ThemeMode mode in themes) {
      final _FakeUpdateChecker checker = _FakeUpdateChecker();
      await _pumpAbout(tester, checker: checker, themeMode: mode, prefs: prefs);

      expect(checker.calls, 0, reason: '仅渲染卡片不会触发网络检查');
      expect(find.byKey(badgeKey), findsOneWidget);
      expect(find.text('发现新版本 v99.0.0'), findsOneWidget);
      expect(find.byKey(openKey), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _clearTree(tester);
    }
  });

  testWidgets('cached release not newer than the app keeps the card idle', (tester) async {
    final SharedPreferences prefs = await mockPrefs(<String, Object>{
      AppConstants.updateLatestReleaseKey: jsonEncode(_release('0.0.1').toJson()),
    });
    final _FakeUpdateChecker checker = _FakeUpdateChecker();
    await _pumpAbout(tester, checker: checker, themeMode: ThemeMode.dark, prefs: prefs);

    expect(find.byKey(badgeKey), findsNothing);
    expect(find.byKey(openKey), findsNothing);
    expect(find.byKey(statusKey), findsNothing);
    expect(find.byKey(failedKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long prerelease version fits on a narrow phone viewport', (tester) async {
    final _FakeUpdateChecker checker = _FakeUpdateChecker(_release('10.20.30-beta.1+build.20260501'));
    await _pumpAbout(tester, checker: checker, themeMode: ThemeMode.light);

    await tester.tap(find.byKey(checkKey));
    await tester.pumpAndSettle();

    expect(find.byKey(badgeKey), findsOneWidget);
    expect(find.text('发现新版本 v10.20.30-beta.1+build.20260501'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
