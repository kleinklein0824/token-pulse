import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/services/update_checker.dart';

Map<String, Object?> _payload({
  Object? tag = 'v0.3.5',
  Object? url = 'https://github.com/kleinklein0824/token-pulse/releases/tag/v0.3.5',
  Object? draft = false,
  Object? prerelease = false,
}) =>
    <String, Object?>{
      'tag_name': tag,
      'html_url': url,
      'name': 'TokenPulse 0.3.5',
      'published_at': '2026-05-01T08:00:00Z',
      'body': '  修复若干问题  ',
      'draft': draft,
      'prerelease': prerelease,
    };

void main() {
  group('normalizeVersion', () {
    test('去掉前导 v/V 与首尾空白，支持两段与三段', () {
      expect(normalizeVersion('v0.3.4'), '0.3.4');
      expect(normalizeVersion('V0.3.4'), '0.3.4');
      expect(normalizeVersion('  v1.2  '), '1.2');
      expect(normalizeVersion('0.4'), '0.4');
      expect(normalizeVersion('1.2.3'), '1.2.3');
    });

    test('保留预发布与构建元数据，数字段去除前导零', () {
      expect(normalizeVersion('v1.2.0-beta.1'), '1.2.0-beta.1');
      expect(normalizeVersion('1.2.3+build.5'), '1.2.3+build.5');
      expect(normalizeVersion('v2.0.0-rc.1+exp.sha.5114f85'), '2.0.0-rc.1+exp.sha.5114f85');
      expect(normalizeVersion('v00.03.004'), '0.3.4');
    });

    test('非法输入返回 null 且不抛异常', () {
      expect(normalizeVersion(''), isNull);
      expect(normalizeVersion('   '), isNull);
      expect(normalizeVersion('v'), isNull);
      expect(normalizeVersion('1'), isNull);
      expect(normalizeVersion('1.2.3.4'), isNull);
      expect(normalizeVersion('abc'), isNull);
      expect(normalizeVersion('vv1.2.3'), isNull);
      expect(normalizeVersion('1.2.3-'), isNull);
      expect(normalizeVersion('1.2.3+'), isNull);
      expect(normalizeVersion('1.2.x'), isNull);
      expect(normalizeVersion('99999999999999999999999.1'), isNull);
    });
  });

  group('compareVersions', () {
    test('相等与大小关系', () {
      expect(compareVersions('0.3.4', '0.3.4'), 0);
      expect(compareVersions('1.0.0', '1.0.1'), lessThan(0));
      expect(compareVersions('1.0.1', '1.0.0'), greaterThan(0));
      expect(compareVersions('0.10.0', '0.9.9'), greaterThan(0));
    });

    test('忽略前导 v/V 与构建元数据', () {
      expect(compareVersions('v0.3.4', '0.3.4'), 0);
      expect(compareVersions('V1.2.3', 'v1.2.3'), 0);
      expect(compareVersions('1.0.0+build.1', '1.0.0+build.2'), 0);
      expect(compareVersions('1.0.0+20130313', '1.0.0+exp.sha.5114f85'), 0);
      expect(compareVersions('1.0.0-beta.1+aaa', '1.0.0-beta.1+zzz'), 0);
    });

    test('两段版本与三段版本等价比较', () {
      expect(compareVersions('0.4', '0.4.0'), 0);
      expect(compareVersions('0.4', '0.3.9'), greaterThan(0));
      expect(compareVersions('0.3', '0.3.1'), lessThan(0));
      expect(compareVersions('v0.3', '0.3.4'), lessThan(0));
      expect(compareVersions('0.3.4', '0.3.4.0'), greaterThan(0)); // 后者非法：合法版本更大
    });

    test('预发布版本优先级遵循 SemVer', () {
      expect(compareVersions('1.0.0-beta.1', '1.0.0'), lessThan(0));
      expect(compareVersions('1.0.0', '1.0.0-beta.1'), greaterThan(0));
      expect(compareVersions('v1.2.0-rc.1', '1.2.0'), lessThan(0));
      expect(compareVersions('1.0.0-beta.1', '1.0.0-beta.2'), lessThan(0));
      expect(compareVersions('1.0.0-beta.2', '1.0.0-beta.10'), lessThan(0));
      expect(compareVersions('1.0.0-alpha', '1.0.0-beta'), lessThan(0));
      expect(compareVersions('1.0.0-alpha', '1.0.0-alpha.1'), lessThan(0));
      expect(compareVersions('1.0.0-alpha.1', '1.0.0-alpha.beta'), lessThan(0));
      expect(compareVersions('1.0.0-1', '1.0.0-alpha'), lessThan(0));
      expect(compareVersions('1.0.0-2', '1.0.0-10'), lessThan(0));
      expect(compareVersions('1.0.0-rc.1', '1.0.0-beta.11'), greaterThan(0));
      expect(compareVersions('2.0.0-beta.1', '1.9.9'), greaterThan(0));
    });

    test('非法输入不抛异常，按确定规则降级比较', () {
      expect(compareVersions('', ''), 0);
      expect(compareVersions('abc', 'abc'), 0);
      expect(compareVersions('abc', 'abd'), lessThan(0));
      expect(compareVersions('abd', 'abc'), greaterThan(0));
      // 一方合法：合法版本更大。
      expect(compareVersions('abc', '1.2.3'), lessThan(0));
      expect(compareVersions('1.2.3', 'abc'), greaterThan(0));
      expect(compareVersions('', '0.0.1'), lessThan(0));
      // 两者非法：忽略大小写的字典序，再区分大小写打破平局（'A' < 'a'）。
      expect(compareVersions('ABC', 'abc'), lessThan(0));
      expect(compareVersions('abc', 'ABC'), greaterThan(0));
      expect(compareVersions('  xyz  ', 'xyz'), 0);
      // 反对称性。
      const List<String> samples = <String>['0.3.4', 'v0.3.4', 'beta', '1.2', 'garbage', ''];
      for (final String a in samples) {
        for (final String b in samples) {
          final int ab = compareVersions(a, b);
          final int ba = compareVersions(b, a);
          expect(ab.sign, -ba.sign, reason: '$a vs $b');
        }
        expect(compareVersions(a, a), 0);
      }
    });
  });

  group('parseLatestRelease', () {
    test('解析正常的 Release', () {
      final AppRelease? release = parseLatestRelease(_payload());
      expect(release, isNotNull);
      expect(release!.version, '0.3.5');
      expect(release.tagName, 'v0.3.5');
      expect(release.htmlUrl, 'https://github.com/kleinklein0824/token-pulse/releases/tag/v0.3.5');
      expect(release.name, 'TokenPulse 0.3.5');
      expect(release.publishedAt, '2026-05-01T08:00:00Z');
      expect(release.notes, '修复若干问题');
    });

    test('支持没有 v 前缀与 releases 页面根路径', () {
      final AppRelease? release = parseLatestRelease(
        _payload(
          tag: '0.4.0',
          url: 'https://github.com/kleinklein0824/token-pulse/releases',
        ),
      );
      expect(release, isNotNull);
      expect(release!.version, '0.4.0');
      expect(release.tagName, '0.4.0');
    });

    test('可选字段缺失返回 null 字段', () {
      final Map<String, Object?> json = _payload()
        ..remove('name')
        ..remove('published_at')
        ..remove('body');
      final AppRelease? release = parseLatestRelease(json);
      expect(release, isNotNull);
      expect(release!.name, isNull);
      expect(release.publishedAt, isNull);
      expect(release.notes, isNull);
    });

    test('draft 或 prerelease 为 true 时返回 null', () {
      expect(parseLatestRelease(_payload(draft: true)), isNull);
      expect(parseLatestRelease(_payload(prerelease: true)), isNull);
      expect(parseLatestRelease(_payload(draft: true, prerelease: true)), isNull);
      expect(parseLatestRelease(_payload(draft: false, prerelease: false)), isNotNull);
    });

    test('非 github / 非 https / 非本仓库 / 非 releases 路径的 URL 返回 null', () {
      final List<String> badUrls = <String>[
        'https://example.com/kleinklein0824/token-pulse/releases/tag/v0.3.5',
        'http://github.com/kleinklein0824/token-pulse/releases/tag/v0.3.5',
        'ftp://github.com/kleinklein0824/token-pulse/releases/tag/v0.3.5',
        'https://github.com/other/token-pulse/releases/tag/v0.3.5',
        'https://github.com/kleinklein0824/token-pulse/issues/1',
        'https://github.com/kleinklein0824/token-pulse',
        'not a url',
        '',
      ];
      for (final String url in badUrls) {
        expect(parseLatestRelease(_payload(url: url)), isNull, reason: url);
      }
    });

    test('缺字段、空 tag、非法 tag 或类型错误返回 null 且不抛异常', () {
      expect(parseLatestRelease(null), isNull);
      expect(parseLatestRelease('oops'), isNull);
      expect(parseLatestRelease(<Object?>[]), isNull);
      expect(parseLatestRelease(<String, Object?>{}), isNull);

      final Map<String, Object?> noTag = _payload()..remove('tag_name');
      expect(parseLatestRelease(noTag), isNull);
      final Map<String, Object?> noUrl = _payload()..remove('html_url');
      expect(parseLatestRelease(noUrl), isNull);

      expect(parseLatestRelease(_payload(tag: '')), isNull);
      expect(parseLatestRelease(_payload(tag: '   ')), isNull);
      expect(parseLatestRelease(_payload(tag: 'not-a-version')), isNull);
      expect(parseLatestRelease(_payload(tag: 123)), isNull);
      expect(parseLatestRelease(_payload(url: 123)), isNull);
      expect(parseLatestRelease(_payload(url: null)), isNull);
      expect(parseLatestRelease(_payload(draft: 'true')), isNull);
      expect(parseLatestRelease(_payload(prerelease: 1)), isNull);

      final Map<String, Object?> badName = _payload()..['name'] = 42;
      expect(parseLatestRelease(badName), isNull);
      final Map<String, Object?> badBody = _payload()..['body'] = <String>['x'];
      expect(parseLatestRelease(badBody), isNull);
      final Map<String, Object?> badPublished = _payload()..['published_at'] = 12345;
      expect(parseLatestRelease(badPublished), isNull);
    });
  });

  group('AppRelease JSON', () {
    test('toJson / fromJson 往返一致', () {
      final AppRelease release = parseLatestRelease(_payload())!;
      final String encoded = jsonEncode(release.toJson());
      final AppRelease? restored = AppRelease.fromJson(jsonDecode(encoded));
      expect(restored, release);
      expect(restored!.toJson(), release.toJson());
    });

    test('fromJson 校验必填字段、链接与类型', () {
      expect(AppRelease.fromJson(null), isNull);
      expect(AppRelease.fromJson('oops'), isNull);
      expect(AppRelease.fromJson(<String, Object?>{}), isNull);
      final Map<String, Object?> valid = parseLatestRelease(_payload())!.toJson();
      expect(AppRelease.fromJson(valid), isNotNull);
      expect(AppRelease.fromJson(valid..['htmlUrl'] = 'https://example.com/x'), isNull);
      expect(AppRelease.fromJson(valid..['version'] = 'abc'), isNull);
      expect(AppRelease.fromJson(valid..['tagName'] = ''), isNull);
      expect(AppRelease.fromJson(valid..['notes'] = 5), isNull);
    });
  });

  group('UpdateChecker', () {
    test('成功时解析 fetcher 返回的数据', () async {
      int calls = 0;
      final UpdateChecker checker = UpdateChecker(
        fetcher: () async {
          calls++;
          return _payload();
        },
      );
      final AppRelease? release = await checker.fetchLatestRelease();
      expect(calls, 1);
      expect(release, isNotNull);
      expect(release!.version, '0.3.5');
      expect(release.htmlUrl, 'https://github.com/kleinklein0824/token-pulse/releases/tag/v0.3.5');
    });

    test('fetcher 返回非 Map 或解析失败时返回 null', () async {
      expect(await UpdateChecker(fetcher: () async => 'oops').fetchLatestRelease(), isNull);
      expect(await UpdateChecker(fetcher: () async => null).fetchLatestRelease(), isNull);
      expect(
        await UpdateChecker(fetcher: () async => _payload(draft: true)).fetchLatestRelease(),
        isNull,
      );
    });

    test('fetcher 抛异常时返回 null', () async {
      final UpdateChecker asyncError = UpdateChecker(fetcher: () async => throw Exception('network down'));
      expect(await asyncError.fetchLatestRelease(), isNull);
      final UpdateChecker syncError = UpdateChecker(fetcher: () => throw StateError('boom'));
      expect(await syncError.fetchLatestRelease(), isNull);
    });

    test('超时返回 null', () async {
      final Completer<Object?> pending = Completer<Object?>();
      final UpdateChecker checker = UpdateChecker(
        fetcher: () => pending.future,
        timeout: const Duration(milliseconds: 30),
      );
      final Stopwatch watch = Stopwatch()..start();
      final AppRelease? release = await checker.fetchLatestRelease();
      watch.stop();
      expect(release, isNull);
      expect(watch.elapsedMilliseconds, lessThan(2000));
      // 即使超时后底层请求才完成，也不会抛未处理异常。
      pending.complete(_payload());
      await Future<void>.delayed(Duration.zero);
    });
  });
}
