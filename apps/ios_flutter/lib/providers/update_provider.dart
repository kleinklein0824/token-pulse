import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/constants/app_constants.dart';
import '../services/update_checker.dart';
import 'core_providers.dart';

/// 更新检查的展示状态。
enum UpdateCheckStatus {
  /// 尚未检查、或自动检查失败后静默回到的状态。
  idle,

  /// 正在请求 GitHub Releases。
  checking,

  /// 已是最新版本。
  upToDate,

  /// 发现了比当前版本更新的 Release。
  updateAvailable,

  /// 手动检查失败（界面只展示固定的中文提示，不展示原始异常）。
  failed,
}

const Object _unset = Object();

/// 更新检查的界面状态。
@immutable
class UpdateCheckState {
  const UpdateCheckState({
    this.status = UpdateCheckStatus.idle,
    this.currentVersion = AppConstants.appVersion,
    this.latest,
    this.lastCheckedAt,
    this.error,
  });

  final UpdateCheckStatus status;

  /// 当前运行的应用版本（来自 [AppConstants.appVersion]）。
  final String currentVersion;

  /// 最近一次成功获取到的 Release；仅在 [status] 为
  /// [UpdateCheckStatus.updateAvailable] 或 [UpdateCheckStatus.upToDate] 时非空。
  final AppRelease? latest;

  /// 最近一次检查的时间（无论成功还是失败）。
  final DateTime? lastCheckedAt;

  /// 手动检查失败时的固定中文提示；自动检查失败时始终为 null。
  final String? error;

  /// 复制状态。[latest]、[lastCheckedAt]、[error] 显式传 null 时会被清空。
  UpdateCheckState copyWith({
    UpdateCheckStatus? status,
    String? currentVersion,
    Object? latest = _unset,
    Object? lastCheckedAt = _unset,
    Object? error = _unset,
  }) {
    return UpdateCheckState(
      status: status ?? this.status,
      currentVersion: currentVersion ?? this.currentVersion,
      latest: identical(latest, _unset) ? this.latest : latest as AppRelease?,
      lastCheckedAt: identical(lastCheckedAt, _unset) ? this.lastCheckedAt : lastCheckedAt as DateTime?,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UpdateCheckState &&
        other.status == status &&
        other.currentVersion == currentVersion &&
        other.latest == latest &&
        other.lastCheckedAt == lastCheckedAt &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(status, currentVersion, latest, lastCheckedAt, error);

  @override
  String toString() => 'UpdateCheckState(status: $status, currentVersion: $currentVersion, latest: $latest, lastCheckedAt: $lastCheckedAt, error: $error)';
}

/// 手动检查失败时展示给用户的固定提示。
const String kUpdateCheckFailedMessage = '检查更新失败，请稍后重试';

/// 匿名读取 GitHub 最新 Release 的客户端（测试可覆盖）。
final updateCheckerProvider = Provider<UpdateChecker>((ref) => UpdateChecker());

DateTime? _readLastCheckedAt(SharedPreferences prefs) {
  try {
    final int? ms = prefs.getInt(AppConstants.updateLastCheckKey);
    if (ms == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  } catch (_) {
    // 本地值类型损坏时当作从未检查过，不影响启动。
    return null;
  }
}

AppRelease? _readCachedRelease(SharedPreferences prefs) {
  try {
    final String? raw = prefs.getString(AppConstants.updateLatestReleaseKey);
    if (raw == null || raw.isEmpty) return null;
    return AppRelease.fromJson(jsonDecode(raw));
  } catch (_) {
    // 缓存损坏时忽略，下次成功检查会覆盖。
    return null;
  }
}

/// 新版本检测状态控制器。
///
/// * 冷启动时直接读取本地缓存：若缓存 Release 的版本高于当前版本，初始状态就是
///   [UpdateCheckStatus.updateAvailable]，不必等待网络即可显示更新徽章。
/// * 自动检查受每日节流限制（距上次检查不足 24 小时直接跳过），失败时静默回到
///   [UpdateCheckStatus.idle] 且不保留错误；手动检查跳过检查节流，失败时进入
///   [UpdateCheckStatus.failed] 并带固定中文提示。
/// * 无论成功失败都会记录检查时间戳并写回 SharedPreferences，成功时同时缓存
///   Release JSON。时间统一取自 [nowProvider]，便于测试覆盖。
class UpdateCheckController extends Notifier<UpdateCheckState> {
  static const Duration _minCheckInterval = Duration(hours: 24);

  @override
  UpdateCheckState build() {
    final SharedPreferences prefs = ref.read(sharedPreferencesProvider);
    const String current = AppConstants.appVersion;
    final DateTime? lastCheckedAt = _readLastCheckedAt(prefs);
    final AppRelease? cached = _readCachedRelease(prefs);
    final bool hasUpdate = cached != null && compareVersions(cached.version, current) > 0;
    return UpdateCheckState(
      status: hasUpdate ? UpdateCheckStatus.updateAvailable : UpdateCheckStatus.idle,
      currentVersion: current,
      latest: hasUpdate ? cached : null,
      lastCheckedAt: lastCheckedAt,
    );
  }

  bool _isWithinThrottleWindow(DateTime now) {
    final DateTime? last = state.lastCheckedAt;
    if (last == null) return false;
    // 距上次检查不足 24 小时（含时钟回拨导致的负差值）都视为节流窗口内。
    return now.difference(last) < _minCheckInterval;
  }

  /// 检查是否有新版本。
  ///
  /// [manual] 为 true 时跳过每日节流，失败时展示失败状态；为 false 时受节流
  /// 限制，失败时静默回到 idle。正在检查时重复调用直接返回。
  Future<void> checkForUpdates({bool manual = false}) async {
    if (state.status == UpdateCheckStatus.checking) return;
    final DateTime Function() clock = ref.read(nowProvider);
    final DateTime startedAt = clock();
    if (!manual && _isWithinThrottleWindow(startedAt)) return;

    state = state.copyWith(status: UpdateCheckStatus.checking, error: null);
    AppRelease? release;
    try {
      release = await ref.read(updateCheckerProvider).fetchLatestRelease();
    } catch (_) {
      // 服务层约定不抛异常，这里再兜底一次，保证自动检查绝不阻塞主流程。
      release = null;
    }
    if (!ref.mounted) return;
    final SharedPreferences prefs = ref.read(sharedPreferencesProvider);
    final DateTime finishedAt = clock();
    final String current = state.currentVersion;

    // 无论成败都记录检查时间戳，避免失败后每次冷启动都重复请求。
    await prefs.setInt(
      AppConstants.updateLastCheckKey,
      finishedAt.millisecondsSinceEpoch,
    );
    if (!ref.mounted) return;

    if (release == null) {
      state = UpdateCheckState(
        status: manual ? UpdateCheckStatus.failed : UpdateCheckStatus.idle,
        currentVersion: current,
        lastCheckedAt: finishedAt,
        error: manual ? kUpdateCheckFailedMessage : null,
      );
      return;
    }

    final bool hasUpdate = compareVersions(release.version, current) > 0;
    try {
      await prefs.setString(
        AppConstants.updateLatestReleaseKey,
        jsonEncode(release.toJson()),
      );
    } catch (_) {
      // 缓存写入失败不影响本次检查结果的展示。
    }
    if (!ref.mounted) return;
    state = UpdateCheckState(
      status: hasUpdate ? UpdateCheckStatus.updateAvailable : UpdateCheckStatus.upToDate,
      currentVersion: current,
      latest: release,
      lastCheckedAt: finishedAt,
    );
  }

  /// 冷启动时调用：只有不在每日节流窗口内才会触发一次自动检查。
  Future<void> maybeCheckOnStartup() async {
    if (state.status == UpdateCheckStatus.checking) return;
    final DateTime now = ref.read(nowProvider)();
    if (_isWithinThrottleWindow(now)) return;
    await checkForUpdates(manual: false);
  }
}

final updateCheckControllerProvider =
    NotifierProvider<UpdateCheckController, UpdateCheckState>(UpdateCheckController.new);

/// 外部链接打开器（测试可覆盖为假实现）。
typedef ExternalLinkOpener = Future<bool> Function(Uri uri);

/// 使用系统默认浏览器打开外部链接；便于 widget 测试覆盖。
final externalLinkOpenerProvider = Provider<ExternalLinkOpener>((ref) => openExternalLink);

/// 仅允许 https 链接，用系统外部应用打开；任何异常或非 https 返回 false。
Future<bool> openExternalLink(Uri uri) async {
  if (uri.scheme != 'https' || uri.host.isEmpty) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
