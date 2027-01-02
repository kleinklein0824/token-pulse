import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';

/// 规范化后的 GitHub Release 信息（只包含公开展示所需的字段）。
@immutable
class AppRelease {
  const AppRelease({
    required this.version,
    required this.tagName,
    required this.htmlUrl,
    this.name,
    this.publishedAt,
    this.notes,
  });

  /// 去掉前导 v/V 的规范化版本号（保留预发布与构建元数据后缀）。
  final String version;

  /// GitHub Release 的原始 tag 名称（已去除首尾空白）。
  final String tagName;

  /// Release 页面地址，必须是本仓库的 https://github.com/.../releases 链接。
  final String htmlUrl;

  /// Release 标题（可选）。
  final String? name;

  /// 发布时间（ISO 8601 字符串，可选）。
  final String? publishedAt;

  /// Release 说明（GitHub 的 body 字段，可选）。
  final String? notes;

  Map<String, Object?> toJson() => <String, Object?>{
        'version': version,
        'tagName': tagName,
        'htmlUrl': htmlUrl,
        'name': name,
        'publishedAt': publishedAt,
        'notes': notes,
      };

  /// 从本地缓存 JSON 还原 Release；字段缺失、类型错误或链接非法时返回 null。
  static AppRelease? fromJson(Object? json) {
    if (json is! Map) return null;
    final Object? versionRaw = json['version'];
    final Object? tagNameRaw = json['tagName'];
    final Object? htmlUrlRaw = json['htmlUrl'];
    if (versionRaw is! String ||
        tagNameRaw is! String ||
        htmlUrlRaw is! String) {
      return null;
    }
    final String? version = normalizeVersion(versionRaw);
    final String trimmedTag = tagNameRaw.trim();
    if (version == null ||
        trimmedTag.isEmpty ||
        normalizeVersion(trimmedTag) == null) {
      return null;
    }
    if (!_isAllowedReleaseUrl(htmlUrlRaw)) return null;
    final Object? nameRaw = json['name'];
    final Object? publishedRaw = json['publishedAt'];
    final Object? notesRaw = json['notes'];
    if ((nameRaw != null && nameRaw is! String) ||
        (publishedRaw != null && publishedRaw is! String) ||
        (notesRaw != null && notesRaw is! String)) {
      return null;
    }
    return AppRelease(
      version: version,
      tagName: trimmedTag,
      htmlUrl: htmlUrlRaw.trim(),
      name: _trimToNull(nameRaw as String?),
      publishedAt: _trimToNull(publishedRaw as String?),
      notes: _trimToNull(notesRaw as String?),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppRelease &&
        other.version == version &&
        other.tagName == tagName &&
        other.htmlUrl == htmlUrl &&
        other.name == name &&
        other.publishedAt == publishedAt &&
        other.notes == notes;
  }

  @override
  int get hashCode => Object.hash(version, tagName, htmlUrl, name, publishedAt, notes);

  @override
  String toString() => 'AppRelease(version: $version, htmlUrl: $htmlUrl)';
}

/// 版本号语法：可选的前导 v/V，两段或三段数字核心，可选 -预发布 与 +构建元数据。
///
/// 例如 `v0.3.4`、`0.4`、`1.2.0-beta.1`、`1.2.3+20260102`。
/// 预发布 / 构建标识符只能由 [0-9A-Za-z-] 组成并以点分隔。
final RegExp _versionPattern = RegExp(
  r'^[vV]?(\d+(?:\.\d+){1,2})(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$',
);

/// 把原始版本号规范化为去掉前导 v/V 的形式；非法输入返回 null，不抛异常。
///
/// * 允许首尾空白与单个前导 `v`/`V`（` v0.3.4 ` → `0.3.4`）。
/// * 核心段要求两段或三段数字（`0.4`、`0.3.4`）；数字段的前导零会被去除
///   （`v00.03.004` → `0.3.4`）。
/// * 预发布（`-beta.1`）与构建元数据（`+build`）原样保留。
/// * `v`、`1`、`1.2.3.4`、`abc`、空串等返回 null。
String? normalizeVersion(String raw) {
  final RegExpMatch? match = _versionPattern.firstMatch(raw.trim());
  if (match == null) return null;
  final List<String> rawCore = match.group(1)!.split('.');
  final List<String> core = <String>[];
  for (final String part in rawCore) {
    final int? value = int.tryParse(part);
    if (value == null || value < 0) return null;
    core.add(value.toString());
  }
  final String? prerelease = match.group(2);
  final String? build = match.group(3);
  final StringBuffer buffer = StringBuffer(core.join('.'));
  if (prerelease != null) buffer.write('-$prerelease');
  if (build != null) buffer.write('+$build');
  return buffer.toString();
}

class _ParsedVersion {
  const _ParsedVersion(this.core, this.prerelease);

  final List<int> core;
  final List<String> prerelease;
}

_ParsedVersion? _parseVersion(String raw) {
  final String? normalized = normalizeVersion(raw);
  if (normalized == null) return null;
  // 构建元数据不参与优先级比较，直接截掉。
  final int plusIndex = normalized.indexOf('+');
  final String withoutBuild = plusIndex >= 0 ? normalized.substring(0, plusIndex) : normalized;
  final int dashIndex = withoutBuild.indexOf('-');
  final String corePart = dashIndex >= 0 ? withoutBuild.substring(0, dashIndex) : withoutBuild;
  final List<String> prerelease = dashIndex >= 0 ? withoutBuild.substring(dashIndex + 1).split('.') : const <String>[];
  final List<int> core = <int>[
    for (final String part in corePart.split('.')) int.parse(part),
  ];
  return _ParsedVersion(core, prerelease);
}

bool _isNumericIdentifier(String value) => RegExp(r'^[0-9]+$').hasMatch(value);

int _compareParsedVersions(_ParsedVersion a, _ParsedVersion b) {
  final int length = a.core.length > b.core.length ? a.core.length : b.core.length;
  for (int i = 0; i < length; i++) {
    final int av = i < a.core.length ? a.core[i] : 0;
    final int bv = i < b.core.length ? b.core[i] : 0;
    if (av != bv) return av < bv ? -1 : 1;
  }
  final List<String> aPre = a.prerelease;
  final List<String> bPre = b.prerelease;
  // 没有预发布标识的版本优先级更高（1.0.0 > 1.0.0-beta）。
  if (aPre.isEmpty && bPre.isEmpty) return 0;
  if (aPre.isEmpty) return 1;
  if (bPre.isEmpty) return -1;
  final int common = aPre.length < bPre.length ? aPre.length : bPre.length;
  for (int i = 0; i < common; i++) {
    final String x = aPre[i];
    final String y = bPre[i];
    final bool xNumeric = _isNumericIdentifier(x);
    final bool yNumeric = _isNumericIdentifier(y);
    if (xNumeric && yNumeric) {
      final int result = BigInt.parse(x).compareTo(BigInt.parse(y));
      if (result != 0) return result < 0 ? -1 : 1;
    } else if (xNumeric != yNumeric) {
      // 数字标识符的优先级低于字母数字标识符。
      return xNumeric ? -1 : 1;
    } else {
      final int result = x.compareTo(y);
      if (result != 0) return result < 0 ? -1 : 1;
    }
  }
  if (aPre.length == bPre.length) return 0;
  return aPre.length < bPre.length ? -1 : 1;
}

/// 比较两个版本号：a < b 返回负数，相等返回 0，a > b 返回正数。
///
/// 合法版本号按 SemVer 2.0.0 的优先级比较：
/// * 前导 `v`/`V` 忽略，两段版本缺少的第三段按 0 处理（`0.4` 等于 `0.4.0`）；
/// * 核心数字逐段按数值比较；
/// * 构建元数据（`+build`）不参与比较；
/// * 预发布版本优先级低于同核心的正式版（`1.0.0-beta.1 < 1.0.0`）；
/// * 预发布标识符从左到右比较：纯数字按数值比较，数字小于字母数字标识符，
///   字母数字按 ASCII 字典序比较，前缀相同则标识符更多的版本更大。
///
/// 非法输入的降级规则（保证确定、可逆且不抛异常）：
/// * 一方合法、一方非法时，合法版本视为更大（`compareVersions('1.0', 'abc') > 0`）；
/// * 两方都非法时，按去除首尾空白后的字典序比较（先忽略大小写，再区分大小写
///   打破平局）。因此对任意字符串都有 `compareVersions(a, b) == -compareVersions(b, a)`，
///   且 `compareVersions(x, x) == 0`。
int compareVersions(String a, String b) {
  final _ParsedVersion? pa = _parseVersion(a);
  final _ParsedVersion? pb = _parseVersion(b);
  if (pa != null && pb != null) return _compareParsedVersions(pa, pb);
  if (pa != null) return 1;
  if (pb != null) return -1;
  final String ta = a.trim();
  final String tb = b.trim();
  final int lower = ta.toLowerCase().compareTo(tb.toLowerCase());
  if (lower != 0) return lower;
  final int exact = ta.compareTo(tb);
  if (exact == 0) return 0;
  return exact < 0 ? -1 : 1;
}

const String _releasesPathPrefix = '/kleinklein0824/token-pulse/releases';

/// 校验 Release 链接：仅允许本仓库 GitHub Releases 的 https 地址。
bool _isAllowedReleaseUrl(String value) {
  final Uri? uri = Uri.tryParse(value.trim());
  if (uri == null) return false;
  if (uri.scheme != 'https') return false;
  if (uri.host.toLowerCase() != 'github.com') return false;
  return uri.path.startsWith(_releasesPathPrefix);
}

String? _trimToNull(String? value) {
  if (value == null) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// 解析 GitHub `releases/latest` 的返回体。
///
/// 返回 null 的情况（不抛异常）：不是 Map、`tag_name` 缺失/为空/无法规范化、
/// `html_url` 缺失或不是本仓库 GitHub Releases 的 https 地址、`draft` 或
/// `prerelease` 为 true、可选字段类型错误。
AppRelease? parseLatestRelease(Object? json) {
  if (json is! Map) return null;
  final Object? tagRaw = json['tag_name'];
  if (tagRaw is! String) return null;
  final String tagName = tagRaw.trim();
  if (tagName.isEmpty) return null;
  final String? version = normalizeVersion(tagName);
  if (version == null) return null;
  final Object? htmlUrlRaw = json['html_url'];
  if (htmlUrlRaw is! String || !_isAllowedReleaseUrl(htmlUrlRaw)) return null;
  final Object? draft = json['draft'];
  if (draft != null && draft is! bool) return null;
  if (draft == true) return null;
  final Object? prerelease = json['prerelease'];
  if (prerelease != null && prerelease is! bool) return null;
  if (prerelease == true) return null;
  final Object? nameRaw = json['name'];
  final Object? publishedRaw = json['published_at'];
  final Object? notesRaw = json['body'];
  if ((nameRaw != null && nameRaw is! String) ||
      (publishedRaw != null && publishedRaw is! String) ||
      (notesRaw != null && notesRaw is! String)) {
    return null;
  }
  return AppRelease(
    version: version,
    tagName: tagName,
    htmlUrl: (htmlUrlRaw).trim(),
    name: _trimToNull(nameRaw as String?),
    publishedAt: _trimToNull(publishedRaw as String?),
    notes: _trimToNull(notesRaw as String?),
  );
}

/// 匿名读取 GitHub 最新 Release 的客户端。
///
/// 只发送一个 `Accept: application/vnd.github+json` 请求头，不携带任何 token、
/// 不设置自定义 UA、不上传任何本地数据。超时、断网、限流、解析失败统一返回
/// null（由调用方决定是否静默忽略），绝不抛出异常阻塞主流程。
class UpdateChecker {
  UpdateChecker({
    Future<Object?> Function()? fetcher,
    Duration timeout = const Duration(seconds: 5),
  })  : _fetcher = fetcher,
        _timeout = timeout;

  final Future<Object?> Function()? _fetcher;
  final Duration _timeout;

  /// 读取并解析最新 Release；任何失败都返回 null。
  Future<AppRelease?> fetchLatestRelease() async {
    try {
      final Future<Object?> request = _fetcher != null ? _fetcher() : _fetchFromGithub();
      final Object? payload = await request.timeout(_timeout);
      return parseLatestRelease(payload);
    } catch (_) {
      return null;
    }
  }

  Future<Object?> _fetchFromGithub() async {
    final Dio dio = Dio(
      BaseOptions(
        connectTimeout: _timeout,
        receiveTimeout: _timeout,
        sendTimeout: _timeout,
        responseType: ResponseType.json,
        headers: const <String, Object?>{'Accept': 'application/vnd.github+json'},
      ),
    );
    try {
      final Response<Object?> response = await dio.get<Object?>(AppConstants.latestReleaseApiUrl);
      return response.data;
    } finally {
      dio.close();
    }
  }
}
