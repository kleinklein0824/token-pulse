import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/errors/api_exception.dart';
import '../../core/feedback/feedback_events.dart';
import '../../core/formatters/formatters.dart';
import '../../core/storage/config_store.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liuli_style.dart';
import '../../data/models/budget.dart';
import '../../data/models/catalog.dart';
import '../../data/models/devices.dart';
import '../../data/models/local_lan.dart';
import '../../providers/core_providers.dart';
import '../../providers/data_providers.dart';
import '../../providers/feedback_provider.dart';
import '../../providers/liuli_provider.dart';
import '../../providers/theme_provider.dart';
import '../../providers/ui_state_providers.dart';
import '../../services/local_backend.dart';
import '../../services/local_discovery.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/theme_button.dart';
import '../budget/budget_widgets.dart';
import '../theme/theme_workbench.dart';
import 'settings_cards.dart';
import 'desktop_card.dart';
import 'about_card.dart';

/// Tab 4 — connection settings, global range, devices and maintenance actions.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final TextEditingController _baseUrl = TextEditingController();
  final TextEditingController _token = TextEditingController();
  bool _obscureToken = true;
  bool _saving = false;
  bool _syncing = false;
  bool _hydrated = false;
  bool _pairingLocal = false;
  bool _switchingMode = false;
  bool _restartingBackend = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(feedbackControllerProvider).prepare());
    final config = ref.read(configProvider).value;
    if (config != null) {
      _baseUrl.text = config.baseUrl;
      _token.text = config.readToken;
      _hydrated = true;
    }
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _token.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _saveConnection() async {
    final rawUrl = _baseUrl.text.trim();
    final token = _token.text.trim();
    final uri = Uri.tryParse(rawUrl);
    if (rawUrl.isEmpty ||
        uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      _showMessage('请输入有效的云端服务地址（以 http:// 或 https:// 开头）');
      return;
    }
    if (token.isEmpty) {
      _showMessage('请输入 Read Token');
      return;
    }
    final candidate = AppConfig(
      baseUrl: normalizeBaseUrl(rawUrl),
      readToken: token,
    );
    setState(() => _saving = true);
    ref.read(connectionStatusProvider.notifier).markChecking();
    try {
      await ref.read(repositoryProvider).validateConfig(candidate);
      if (!mounted) return;
      final saved = await ref.read(configProvider.notifier).save(candidate);
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markSuccess();
      _baseUrl.text = saved.baseUrl;
      _token.text = saved.readToken;
      _showMessage('连接校验成功，配置已保存');
    } on ApiException catch (error) {
      if (!mounted) return;
      ref
          .read(connectionStatusProvider.notifier)
          .markFailure(error.userMessage);
      _showMessage('校验失败：${error.userMessage}');
    } catch (error) {
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markFailure(error.toString());
      _showMessage('校验失败：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearConnection() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除云端配置'),
        content: const Text('将删除本机安全存储中的云端地址与 Read Token（不会删除本地缓存快照）。'),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('dialog-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('dialog-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(configProvider.notifier).clear();
    if (!mounted) return;
    ref.read(connectionStatusProvider.notifier).reset();
    _baseUrl.text = '';
    _token.text = '';
    _showMessage('已清除云端配置');
  }

  Future<void> _switchMode(AppMode mode) async {
    final current = ref.read(configProvider).value?.mode ?? AppMode.cloud;
    if (_switchingMode || current == mode) return;
    setState(() => _switchingMode = true);
    try {
      final active = await ref.read(configProvider.notifier).activateMode(mode);
      if (!mounted) return;
      if (active.isCloud) {
        _hydrated = true;
        _baseUrl.text = active.baseUrl;
        _token.text = active.readToken;
      }
      ref.read(connectionStatusProvider.notifier).reset();
      _showMessage(mode == AppMode.local ? '已切换到本机模式' : '已切换到云端模式');
    } catch (error) {
      if (mounted) _showMessage('切换模式失败：$error');
    } finally {
      if (mounted) setState(() => _switchingMode = false);
    }
  }

  Future<void> _pairLocal() async {
    setState(() => _pairingLocal = true);
    ref.read(connectionStatusProvider.notifier).markChecking();
    try {
      final found = await _discoverOrStartLocal();
      final pairing = found.pairing;
      final candidate = AppConfig(
        baseUrl: normalizeBaseUrl(pairing.serverUrl),
        readToken: pairing.readToken,
        mode: AppMode.local,
      );
      await ref.read(repositoryProvider).validateConfig(candidate);
      if (!mounted) return;
      await ref.read(configProvider.notifier).save(candidate);
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markSuccess();
      _showMessage(found.started ? '已拉起本机服务并完成配对' : '已连接本机服务，配置已保存');
    } on ApiException catch (error) {
      if (!mounted) return;
      ref
          .read(connectionStatusProvider.notifier)
          .markFailure(error.userMessage);
      _showMessage('连接本机服务失败：${error.userMessage}');
    } catch (error) {
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markFailure(error.toString());
      _showMessage('连接本机服务失败：$error');
    } finally {
      if (mounted) setState(() => _pairingLocal = false);
    }
  }

  /// Discover the local engine; if nothing is listening yet and this platform
  /// has a backend supervisor, start it (installing/building dependencies when
  /// needed) and retry discovery once.
  Future<({LocalPairing pairing, bool started})> _discoverOrStartLocal() async {
    try {
      return (
        pairing: await ref.read(localDiscoveryProvider).discover(),
        started: false,
      );
    } on ApiException catch (error) {
      final backend = ref.read(localBackendProvider);
      if (error.code != 'local_unavailable' || !backend.status.available) {
        rethrow;
      }
      final status = await backend.ensureRunning();
      if (!status.isRunning) {
        throw ApiException(
          code: 'local_backend_failed',
          message: status.message ?? '本机后端未能启动',
          kind: ApiErrorKind.configuration,
        );
      }
      final pairing = await ref.read(localDiscoveryProvider).discover();
      return (pairing: pairing, started: status.owned || status.launched);
    }
  }

  Future<void> _restartLocalBackend() async {
    if (_restartingBackend) return;
    setState(() => _restartingBackend = true);
    try {
      final status = await ref.read(localBackendProvider).ensureRunning();
      if (!mounted) return;
      if (status.isRunning) {
        _showMessage(
          status.owned
              ? '本机后端已由桌面应用启动'
              : status.launched
              ? '已拉起本机服务'
              : '已连接到正在运行的本机后端',
        );
      } else {
        _showMessage('本机后端启动失败：${status.message ?? '未知错误'}');
      }
    } finally {
      if (mounted) setState(() => _restartingBackend = false);
    }
  }

  /// One-tap local mode: detect/bind the local backend process, wait for it to
  /// become reachable, then pair automatically with the loopback token.
  Future<void> _launchLocal() async {
    if (_pairingLocal || _restartingBackend) return;
    setState(() => _pairingLocal = true);
    ref.read(connectionStatusProvider.notifier).markChecking();
    try {
      final status = await ref.read(localBackendProvider).ensureRunning();
      if (!mounted) return;
      if (!status.isRunning) {
        final message = status.message ?? '本机后端未能启动';
        ref.read(connectionStatusProvider.notifier).markFailure(message);
        _showMessage('本机后端启动失败：$message');
        return;
      }
      final pairing = await ref.read(localDiscoveryProvider).discover();
      final candidate = AppConfig(
        baseUrl: normalizeBaseUrl(pairing.serverUrl),
        readToken: pairing.readToken,
        mode: AppMode.local,
      );
      await ref.read(repositoryProvider).validateConfig(candidate);
      if (!mounted) return;
      await ref.read(configProvider.notifier).save(candidate);
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markSuccess();
      _showMessage(
        status.owned || status.launched ? '已拉起本机服务并完成配对' : '已连接本机服务，配置已保存',
      );
    } on ApiException catch (error) {
      if (!mounted) return;
      ref
          .read(connectionStatusProvider.notifier)
          .markFailure(error.userMessage);
      _showMessage('一键拉起失败：${error.userMessage}');
    } catch (error) {
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markFailure(error.toString());
      _showMessage('一键拉起失败：$error');
    } finally {
      if (mounted) setState(() => _pairingLocal = false);
    }
  }

  Future<void> _clearLocal() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('断开本机连接'),
        content: const Text('将删除本机安全存储中的本机地址与 Read Token（不会删除电脑上的本机数据与云端配置）。'),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('dialog-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('dialog-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('断开'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(configProvider.notifier).clearLocal();
    if (!mounted) return;
    ref.read(connectionStatusProvider.notifier).reset();
    _showMessage('已断开本机连接');
  }

  Future<void> _syncNow() async {
    final isLocal = ref.read(configProvider).value?.isLocal ?? false;
    setState(() => _syncing = true);
    ref.invalidate(todaySummaryProvider);
    ref.invalidate(todayHeatmapProvider);
    ref.invalidate(harnessOverviewProvider);
    ref.invalidate(modelOverviewProvider);
    ref.invalidate(vendorOverviewProvider);
    ref.invalidate(devicesProvider);
    ref.invalidate(catalogProvider);
    try {
      await ref.read(devicesProvider.future);
      _showMessage(isLocal ? '已刷新本机数据' : '已触发手动同步');
    } catch (error) {
      _showMessage('同步失败：${asApiException(error).userMessage}');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除本地缓存'),
        content: const Text('将删除本机保存的所有接口快照（含离线数据与最后同步时间），下次打开需要联网获取。'),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('dialog-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey<String>('dialog-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final removed = await ref.read(repositoryProvider).clearCache();
    if (!mounted) return;
    ref.invalidate(todaySummaryProvider);
    ref.invalidate(todayHeatmapProvider);
    ref.invalidate(harnessOverviewProvider);
    ref.invalidate(modelOverviewProvider);
    ref.invalidate(vendorOverviewProvider);
    ref.invalidate(devicesProvider);
    ref.invalidate(catalogProvider);
    _showMessage('已清除 $removed 条本地缓存');
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    ref.listen<AsyncValue<AppConfig>>(configProvider, (previous, next) {
      final config = next.value;
      if (config != null && !_hydrated) {
        _hydrated = true;
        _baseUrl.text = config.baseUrl;
        _token.text = config.readToken;
      }
    });
    final configAsync = ref.watch(configProvider);
    final config = configAsync.value;
    final profiles =
        ref.watch(configProfilesProvider).value ?? ConfigProfiles.empty;
    final activeMode = config?.mode ?? AppMode.cloud;
    final connection = ref.watch(connectionStatusProvider);
    final localBackend = ref.watch(localBackendProvider);
    final range = ref.watch(rangeProvider);
    final catalogAsync = ref.watch(catalogProvider);
    final budgetAsync = ref.watch(budgetStatusProvider);
    final themeState = ref.watch(themeProvider);
    final LiuliEffectStyle liuliStyle = ref.watch(liuliStyleProvider);
    final FeedbackSettings feedbackSettings = ref.watch(feedbackSettingsProvider);

    return SafeArea(
      bottom: false,
      child: ListView(
        key: const ValueKey<String>('settings-list'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 116),
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '设置与设备',
                      style: context.texts.headlineSmall?.copyWith(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.7,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '云端连接、时间范围、开发机与 Catalog 定价',
                      style: context.texts.labelSmall?.copyWith(
                        color: palette.onMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const ThemeButton(key: ValueKey<String>('theme-button-settings')),
            ],
          ),
          const SizedBox(height: 14),
          _SettingsModeCard(
            mode: activeMode,
            hasLocal: profiles.hasLocal,
            hasCloud: profiles.hasCloud,
            busy: _switchingMode,
            onSelect: _switchMode,
          ),
          const SizedBox(height: 12),
          if (activeMode == AppMode.local)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ValueListenableBuilder<LocalBackendStatus>(
                  valueListenable: localBackend,
                  builder: (context, backendStatus, _) =>
                      _SettingsLocalConnectionCard(
                        config: config,
                        connection: connection,
                        busy: _pairingLocal,
                        backend: backendStatus,
                        restartingBackend: _restartingBackend,
                        onPair: _pairLocal,
                        onLaunchLocal: _launchLocal,
                        onRestartBackend: _restartLocalBackend,
                        onClear: _clearLocal,
                      ),
                ),
                const SizedBox(height: 12),
                _SettingsLocalLanCard(
                  config: config,
                  connection: connection,
                  backend: localBackend,
                ),
              ],
            )
          else
            GlassCard(
              key: const ValueKey<String>('settings-connection'),
              tier: GlassTier.hero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SectionHeader(
                    title: '云端连接',
                    subtitle: 'Base URL 与 Read Token 保存在系统安全存储（Keychain）',
                    padding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 12),
                  if (config != null &&
                      config.isConfigured &&
                      connection.ok == true)
                    SettingsConnectionStatusLine(
                      icon: Icons.verified_rounded,
                      color: palette.success,
                      text: '连接正常 · 已校验云端服务与 Read Token',
                    )
                  else if (connection.checking)
                    SettingsConnectionStatusLine(
                      icon: Icons.sync_rounded,
                      color: palette.accent,
                      text: '正在校验云端连接…',
                      pulse: true,
                    )
                  else if (connection.ok == false)
                    SettingsConnectionStatusLine(
                      icon: Icons.error_outline_rounded,
                      color: palette.danger,
                      text: '连接失败：${connection.message ?? '未知错误'}',
                    )
                  else if (config != null && !config.isConfigured)
                    SettingsConnectionStatusLine(
                      icon: Icons.cloud_off_rounded,
                      color: palette.warning,
                      text: '尚未配置云端服务，请填写下方地址与 Read Token',
                    ),
                  if (config != null && config.isConfigured) ...<Widget>[
                    const SizedBox(height: 10),
                    SettingsCurrentEndpoint(
                      baseUrl: config.baseUrl,
                      readToken: config.readToken,
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey<String>('settings-base-url'),
                    controller: _baseUrl,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: '云端服务地址',
                      hintText: 'https://your-server.example',
                      prefixIcon: Icon(Icons.link_rounded, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey<String>('settings-token'),
                    controller: _token,
                    obscureText: _obscureToken,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Read Token',
                      hintText: '只读访问令牌',
                      prefixIcon: const Icon(Icons.key_rounded, size: 18),
                      suffixIcon: IconButton(
                        onPressed: () =>
                            setState(() => _obscureToken = !_obscureToken),
                        icon: Icon(
                          _obscureToken
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                          size: 18,
                        ),
                        tooltip: _obscureToken ? '显示 Token' : '隐藏 Token',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 12,
                        color: palette.onMuted,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'Token 仅保存在系统 Keychain，不会写入本地快照缓存',
                          style: context.texts.labelSmall?.copyWith(
                            color: palette.onMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey<String>(
                            'settings-save-connection',
                          ),
                          onPressed: _saving ? null : _saveConnection,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(44, 48),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                          ),
                          child: _saving
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onPrimary,
                                  ),
                                )
                              : const Text('保存并校验'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: const ValueKey<String>(
                          'settings-clear-connection',
                        ),
                        onPressed: _saving ? null : _clearConnection,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                        ),
                        child: const Text('清除配置'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          GlassCard(
            key: const ValueKey<String>('settings-range'),
            tier: GlassTier.inset,
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '时间范围',
                        style: context.texts.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '影响 Harnesses / Models 排行与详情 · 当前：${rangeLabel(range)}',
                        style: context.texts.labelSmall?.copyWith(
                          color: palette.onMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const RangeSelector(),
              ],
            ),
          ),
          const SizedBox(height: 12),
          GlassCard(
            key: const ValueKey<String>('settings-theme-card'),
            tier: GlassTier.inset,
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Icon(
                                Icons.palette_outlined,
                                size: 15,
                                color: palette.accent,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '外观与主题',
                                style: context.texts.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '当前：${themeStateLabel(themeState, Theme.of(context).brightness)} · 预设与自定义调色盘',
                            style: context.texts.labelSmall?.copyWith(
                              color: palette.onMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('settings-open-theme'),
                      onPressed: () => showThemeWorkbench(context),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(44, 40),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 9,
                        ),
                        foregroundColor: palette.accent,
                        side: BorderSide(
                          color: palette.accent.withValues(alpha: 0.40),
                        ),
                      ),
                      icon: const Icon(Icons.palette_rounded, size: 16),
                      label: const Text('主题'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ExcludeSemantics(
                  child: Row(
                    children: <Widget>[
                      for (final color in <Color>[
                        palette.backgroundGradient.first,
                        palette.surface,
                        palette.accent,
                        palette.accentSecondary,
                        palette.chartSeries[2],
                      ])
                        Expanded(
                          child: Container(
                            height: 7,
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: palette.hairline,
                                width: 0.5,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _LiuliEffectCard(
            selected: liuliStyle,
            onSelect: (style) {
              ref.read(liuliStyleProvider.notifier).select(style);
            },
            onPreview: () => ref.read(liuliPreviewTickProvider.notifier).play(),
          ),
          const SizedBox(height: 12),
          _FeedbackCard(
            settings: feedbackSettings,
            onSoundChanged: (value) {
              ref.read(feedbackSettingsProvider.notifier).setSoundEnabled(value);
            },
            onHapticsChanged: (value) {
              ref.read(feedbackSettingsProvider.notifier).setHapticsEnabled(value);
            },
            onStrengthChanged: (strength) {
              ref.read(feedbackSettingsProvider.notifier).setHapticStrength(strength);
            },
            onPreview: () {
              final LiuliEffectStyle style = ref.read(liuliStyleProvider);
              ref
                  .read(feedbackControllerProvider)
                  .play(
                    style.isEnabled
                        ? feedbackEventForLiuli(style)
                        : FeedbackEvent.islandOpen,
                  );
            },
          ),
          const SizedBox(height: 20),
          const SectionHeader(title: '设备', subtitle: '各开发机采集器状态与在线心跳'),
          SnapshotView<DevicesResponse>(
            value: ref.watch(devicesProvider),
            onRetry: () async {
              ref.invalidate(devicesProvider);
              try {
                await ref.read(devicesProvider.future);
              } catch (_) {
                // Surfaced through the AsyncValue error state.
              }
            },
            skeleton: const SkeletonList(count: 2, height: 150),
            builder: (context, result) {
              final devices = result.data.devices;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (result.stale) ...<Widget>[
                    OfflineBanner(lastSyncedAt: result.fetchedAt),
                    const SizedBox(height: 10),
                  ],
                  if (devices.isEmpty)
                    const GlassCard(
                      tier: GlassTier.inset,
                      child: EmptyState(
                        title: '暂无设备',
                        message: '还没有任何开发机上报心跳，请在开发机启动 TokenPulse Collector',
                        icon: Icons.devices_other_rounded,
                      ),
                    )
                  else
                    for (final device in devices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SettingsDeviceCard(device: device),
                      ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          const SectionHeader(
            title: 'Catalog 配置',
            subtitle: '厂商别名与自定义模型单价（/config/catalog）',
          ),
          GlassCard(
            key: const ValueKey<String>('settings-catalog-card'),
            tier: GlassTier.inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SnapshotView<CatalogConfig>(
                  value: catalogAsync,
                  onRetry: () async {
                    ref.invalidate(catalogProvider);
                    try {
                      await ref.read(catalogProvider.future);
                    } catch (_) {
                      // Surfaced through the AsyncValue error state.
                    }
                  },
                  skeleton: const SkeletonCard(height: 64, lines: 2),
                  builder: (context, result) {
                    final catalog = result.data;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '版本 v${catalog.version} · ${catalog.normalization.exact.length} 条 exact 别名 · ${catalog.normalization.rules.length} 条规则 · ${catalog.pricing.length} 个模型定价',
                          style: context.texts.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (catalog.updatedAt != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            '更新于 ${formatDateTimeFull(parseIso(catalog.updatedAt))}',
                            style: context.mono.copyWith(
                              fontSize: 10.5,
                              color: palette.onMuted,
                              height: 1.3,
                            ),
                          ),
                        ],
                        if (result.stale) ...<Widget>[
                          const SizedBox(height: 8),
                          OfflineBanner(lastSyncedAt: result.fetchedAt),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('settings-open-catalog'),
                    onPressed: () => context.push('/settings/catalog'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 46),
                      foregroundColor: palette.accent,
                      side: BorderSide(
                        color: palette.accent.withValues(alpha: 0.40),
                      ),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('编辑厂商别名与定价'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionHeader(
            title: '预算与预警',
            subtitle: '日/月限额、烧钱速率与 Webhook 通知',
          ),
          GlassCard(
            key: const ValueKey<String>('settings-budget-card'),
            tier: GlassTier.inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SnapshotView<BudgetStatusResponse>(
                  value: budgetAsync,
                  onRetry: () async {
                    ref.invalidate(budgetStatusProvider);
                    try {
                      await ref.read(budgetStatusProvider.future);
                    } catch (_) {
                      // Surfaced through the AsyncValue error state.
                    }
                  },
                  skeleton: const SkeletonCard(height: 64, lines: 2),
                  builder: (context, result) {
                    final status = result.data;
                    final summary = status.showProgress
                        ? '今日预算 ${formatBudgetPct(status.day.usedPct)} · 本月 ${formatBudgetPct(status.month.usedPct)} · 烧钱 ${formatCompact(status.burnRate.window15mTokensPerMin)} tok/min'
                        : status.configured
                        ? '已启用预算预警，尚未设置日/月限额'
                        : '尚未配置预算限额与 Webhook 预警通知';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.shield_outlined,
                              size: 16,
                              color: status.showProgress
                                  ? budgetLevelColor(context, status.day.level)
                                  : palette.onMuted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                summary,
                                style: context.texts.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (result.stale) ...<Widget>[
                          const SizedBox(height: 8),
                          OfflineBanner(lastSyncedAt: result.fetchedAt),
                        ],
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('settings-open-budget'),
                    onPressed: () => context.push('/settings/budget'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 46),
                      foregroundColor: palette.accent,
                      side: BorderSide(
                        color: palette.accent.withValues(alpha: 0.40),
                      ),
                    ),
                    icon: const Icon(Icons.shield_outlined, size: 18),
                    label: const Text('预算与预警设置'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionHeader(title: '维护', subtitle: '手动触发云端同步与清理本地缓存'),
          GlassCard(
            key: const ValueKey<String>('settings-actions'),
            tier: GlassTier.inset,
            child: Column(
              children: <Widget>[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey<String>('settings-sync'),
                    onPressed: _syncing ? null : _syncNow,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 46),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: _syncing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                    label: Text(
                      activeMode == AppMode.local ? '刷新本机数据' : '手动同步云端数据',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('settings-clear-cache'),
                    onPressed: _clearCache,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 46),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: const Text('清除本地缓存'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const DesktopCard(),
          const SizedBox(height: 16),
          const AboutCard(),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'TokenPulse · 只读访问 · App Group ${AppConstants.appGroupId}',
              style: context.texts.labelSmall?.copyWith(
                color: palette.onMuted,
                fontSize: 10.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Sound + haptic preferences for the usage island. Each glazed-light style
/// has its own sound/haptic signature; the switches and strength apply to all
/// island feedback (open/close, day-month switch, card export).
class _FeedbackCard extends StatelessWidget {
  const _FeedbackCard({
    required this.settings,
    required this.onSoundChanged,
    required this.onHapticsChanged,
    required this.onStrengthChanged,
    required this.onPreview,
  });

  final FeedbackSettings settings;
  final ValueChanged<bool> onSoundChanged;
  final ValueChanged<bool> onHapticsChanged;
  final ValueChanged<HapticStrength> onStrengthChanged;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final bool anyEnabled = settings.soundEnabled || settings.hapticsEnabled;
    return GlassCard(
      key: const ValueKey<String>('settings-feedback-card'),
      tier: GlassTier.inset,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: palette.accent.withValues(alpha: 0.16),
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.32),
                    width: 0.6,
                  ),
                ),
                child: Icon(
                  Icons.graphic_eq_rounded,
                  size: 15,
                  color: palette.accent,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '声效与触感',
                      style: context.texts.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '每种琉璃光效拥有专属轻音与振动节奏，展开、收起、切卡和导出卡片时也会响应。',
                      style: context.texts.labelSmall?.copyWith(
                        color: palette.onMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _FeedbackSwitchRow(
            switchKey: const ValueKey<String>('settings-feedback-sound'),
            icon: Icons.volume_up_rounded,
            title: '声效',
            subtitle: '液体玻璃质感的轻提示音，音量克制，不打断专注',
            value: settings.soundEnabled,
            onChanged: onSoundChanged,
          ),
          Divider(height: 18, color: palette.hairline.withValues(alpha: 0.7)),
          _FeedbackSwitchRow(
            switchKey: const ValueKey<String>('settings-feedback-haptics'),
            icon: Icons.vibration_rounded,
            title: '触感',
            subtitle: 'iOS 上以 Core Haptics 定制振动节奏；Web 在支持的浏览器使用系统振动',
            value: settings.hapticsEnabled,
            onChanged: onHapticsChanged,
          ),
          if (settings.hapticsEnabled) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  '触感强度',
                  style: context.texts.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: palette.inkSecondary,
                  ),
                ),
                for (final HapticStrength strength in HapticStrength.values)
                  ChoiceChip(
                    key: ValueKey<String>(
                      'settings-feedback-strength-${strength.storageId}',
                    ),
                    label: Text(strength.label),
                    selected: settings.hapticStrength == strength,
                    onSelected: (_) => onStrengthChanged(strength),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    labelStyle: context.texts.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: settings.hapticStrength == strength
                          ? palette.accent
                          : palette.inkSecondary,
                    ),
                    selectedColor: palette.accent.withValues(alpha: 0.16),
                    backgroundColor: palette.surface.withValues(alpha: 0.5),
                    side: BorderSide(
                      color: settings.hapticStrength == strength
                          ? palette.accent.withValues(alpha: 0.55)
                          : palette.hairline,
                      width: 0.7,
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'iOS 声效遵循系统静音开关；Windows 仅播放声效。',
                  style: context.texts.labelSmall?.copyWith(
                    fontSize: 9.8,
                    height: 1.3,
                    color: palette.onMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey<String>('settings-feedback-preview'),
                onPressed: anyEnabled ? onPreview : null,
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: const Text('试听'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  foregroundColor: palette.accent,
                  side: BorderSide(
                    color: anyEnabled
                        ? palette.accent.withValues(alpha: 0.45)
                        : palette.hairline,
                    width: 0.8,
                  ),
                  textStyle: context.texts.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeedbackSwitchRow extends StatelessWidget {
  const _FeedbackSwitchRow({
    required this.switchKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: <Widget>[
        Icon(icon, size: 18, color: palette.inkSecondary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: context.texts.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: context.texts.labelSmall?.copyWith(
                  fontSize: 10,
                  height: 1.3,
                  color: palette.onMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Switch(
          key: switchKey,
          value: value,
          onChanged: onChanged,
        ),
      ],
    );
  }
}


/// Segmented switch between the cloud profile and the zero-deployment local
/// profile. Both profiles stay saved, switching only changes the active mode.
class _SettingsModeCard extends StatelessWidget {
  const _SettingsModeCard({
    required this.mode,
    required this.hasLocal,
    required this.hasCloud,
    required this.busy,
    required this.onSelect,
  });

  final AppMode mode;
  final bool hasLocal;
  final bool hasCloud;
  final bool busy;
  final ValueChanged<AppMode> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      key: const ValueKey<String>('settings-mode'),
      tier: GlassTier.inset,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SectionHeader(
            title: '数据来源',
            subtitle: '本机零部署或云端同步，两套配置同时保存，可随时切换',
            padding: EdgeInsets.zero,
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: _ModeOption(
                  key: const ValueKey<String>('settings-mode-local'),
                  icon: Icons.computer_rounded,
                  label: '本机模式',
                  selected: mode == AppMode.local,
                  onTap: busy ? null : () => onSelect(AppMode.local),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ModeOption(
                  key: const ValueKey<String>('settings-mode-cloud'),
                  icon: Icons.cloud_outlined,
                  label: '云端模式',
                  selected: mode == AppMode.cloud,
                  onTap: busy ? null : () => onSelect(AppMode.cloud),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '本机：${hasLocal ? '已配对' : '未配对'} · 云端：${hasCloud ? '已配置' : '未配置'}',
            style: context.texts.labelSmall?.copyWith(color: palette.onMuted),
          ),
        ],
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final foreground = selected ? palette.accent : palette.onMuted;
    return Material(
      color: selected
          ? palette.accent.withValues(alpha: 0.14)
          : palette.insetFill,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? palette.accent.withValues(alpha: 0.55)
                  : palette.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 16, color: foreground),
              const SizedBox(width: 6),
              Text(
                label,
                style: context.texts.labelSmall?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// LAN access for local mode: lets the computer's local backend serve the
/// phone IPA over the same Wi-Fi, and lets a phone save the computer's LAN
/// address + Read Token manually.
class _SettingsLocalLanCard extends ConsumerStatefulWidget {
  const _SettingsLocalLanCard({
    required this.config,
    required this.connection,
    required this.backend,
  });

  final AppConfig? config;
  final ConnectionStatus connection;
  final LocalBackendSupervisor backend;

  @override
  ConsumerState<_SettingsLocalLanCard> createState() =>
      _SettingsLocalLanCardState();
}

class _SettingsLocalLanCardState
    extends ConsumerState<_SettingsLocalLanCard> {
  final TextEditingController _manualUrl = TextEditingController();
  final TextEditingController _manualToken = TextEditingController();
  bool _obscureManualToken = true;
  bool _savingManual = false;
  bool _lanBusy = false;
  bool _lanLoaded = false;
  bool _lanEnabled = false;
  bool _lanUnavailable = false;
  List<String> _lanUrls = const <String>[];
  String? _lanMessage;
  String _prefillKey = '';

  @override
  void initState() {
    super.initState();
    _prefillManual();
    widget.backend.addListener(_onBackendChanged);
    _scheduleRefreshLan();
  }

  @override
  void didUpdateWidget(covariant _SettingsLocalLanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _prefillManual();
    if (oldWidget.backend != widget.backend) {
      oldWidget.backend.removeListener(_onBackendChanged);
      widget.backend.addListener(_onBackendChanged);
    }
    if (oldWidget.config?.baseUrl != widget.config?.baseUrl ||
        oldWidget.config?.readToken != widget.config?.readToken ||
        oldWidget.config?.mode != widget.config?.mode) {
      _scheduleRefreshLan();
    }
  }

  @override
  void dispose() {
    widget.backend.removeListener(_onBackendChanged);
    _manualUrl.dispose();
    _manualToken.dispose();
    super.dispose();
  }

  void _onBackendChanged() {
    _scheduleRefreshLan();
  }

  void _scheduleRefreshLan() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshLan());
    });
  }

  void _prefillManual() {
    final config = widget.config;
    final key = config != null && config.isLocal && config.isConfigured
        ? '${config.baseUrl}|${config.readToken}'
        : '';
    if (key.isEmpty || key == _prefillKey) return;
    _prefillKey = key;
    _manualUrl.text = config!.baseUrl;
    _manualToken.text = config.readToken;
  }

  bool get _isWebLoopback {
    if (!kIsWeb) return false;
    final host = Uri.base.host.toLowerCase();
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }

  bool get _canManageLan =>
      widget.backend.status.available || _isWebLoopback;

  Future<void> _refreshLan() async {
    final config = widget.config;
    final canRead =
        _canManageLan && config != null && config.isLocal && config.isConfigured;
    if (!canRead) {
      if (!mounted) return;
      if (_lanLoaded || _lanEnabled || _lanUrls.isNotEmpty) {
        setState(() {
          _lanLoaded = true;
          _lanUnavailable = false;
          _lanEnabled = false;
          _lanUrls = const <String>[];
          _lanMessage = null;
        });
      }
      return;
    }
    try {
      final info = await ref.read(repositoryProvider).fetchLocalLanInfo();
      if (!mounted) return;
      setState(() {
        _lanLoaded = true;
        _lanUnavailable = false;
        _lanEnabled = info.lanEnabled;
        _lanUrls = info.lanUrls;
        _lanMessage = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _lanLoaded = true;
        _lanUnavailable = true;
        _lanEnabled = false;
        _lanUrls = const <String>[];
        _lanMessage = error.userMessage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _lanLoaded = true;
        _lanUnavailable = true;
        _lanEnabled = false;
        _lanUrls = const <String>[];
        _lanMessage = error.toString();
      });
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _toggleLan(bool value) async {
    if (_lanBusy) return;
    setState(() {
      _lanBusy = true;
      _lanMessage = null;
    });
    try {
      final info = await ref
          .read(repositoryProvider)
          .setLocalLanAccess(enabled: value);
      if (!mounted) return;
      setState(() {
        _lanBusy = false;
        _lanLoaded = true;
        _lanUnavailable = false;
        _lanEnabled = info.lanEnabled;
        _lanUrls = info.lanUrls;
        _lanMessage = null;
      });
      if (info.lanEnabled && info.lanUrls.isEmpty) {
        _showMessage('局域网访问已开启，但未检测到局域网 IPv4 地址，请检查电脑的 Wi‑Fi 或有线网络');
      } else if (info.lanEnabled) {
        _showMessage('局域网访问已开启，手机可连接 ${info.lanUrls.first}');
      } else {
        _showMessage('局域网访问已关闭（仅本机可访问）');
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _lanBusy = false;
        _lanMessage = error.userMessage;
      });
      _showMessage('切换局域网访问失败：${error.userMessage}');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _lanBusy = false;
        _lanMessage = error.toString();
      });
      _showMessage('切换局域网访问失败：$error');
    }
  }

  Future<void> _copyPairingInfo() async {
    final config = widget.config;
    if (config == null || !config.isLocal || !config.isConfigured) return;
    final base = _lanUrls.isNotEmpty
        ? normalizeLanBaseUrl(_lanUrls.first)
        : config.baseUrl;
    final text = 'TokenPulse 本机局域网服务\n服务器地址：$base\nRead Token：${config.readToken}';
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      _showMessage('复制失败，请手动长按选择服务器地址与 Read Token');
      return;
    }
    if (!mounted) return;
    _showMessage('已复制服务器地址与 Read Token，请在手机端“手动填写”中粘贴');
  }

  Future<void> _saveManual() async {
    final rawUrl = _manualUrl.text.trim();
    final token = _manualToken.text.trim();
    final uri = Uri.tryParse(rawUrl);
    if (rawUrl.isEmpty ||
        uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      _showMessage('请输入电脑的局域网地址（例如 http://192.168.1.20:8787）');
      return;
    }
    if (token.isEmpty) {
      _showMessage('请输入电脑端显示的 Read Token');
      return;
    }
    final candidate = AppConfig(
      baseUrl: normalizeBaseUrl(rawUrl),
      readToken: token,
      mode: AppMode.local,
    );
    setState(() => _savingManual = true);
    ref.read(connectionStatusProvider.notifier).markChecking();
    try {
      await ref.read(repositoryProvider).validateConfig(candidate);
      if (!mounted) return;
      final saved = await ref.read(configProvider.notifier).save(candidate);
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markSuccess();
      _manualUrl.text = saved.baseUrl;
      _manualToken.text = saved.readToken;
      _showMessage('已连接电脑局域网服务，数据将通过同一 Wi‑Fi 直接读取');
    } on ApiException catch (error) {
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markFailure(error.userMessage);
      _showMessage('连接失败：${error.userMessage}');
    } catch (error) {
      if (!mounted) return;
      ref.read(connectionStatusProvider.notifier).markFailure(error.toString());
      _showMessage('连接失败：$error');
    } finally {
      if (mounted) setState(() => _savingManual = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final config = widget.config;
    final local = config != null && config.isLocal && config.isConfigured
        ? config
        : null;
    final canManageLan = _canManageLan && local != null;
    return GlassCard(
      key: const ValueKey<String>('settings-local-lan'),
      tier: GlassTier.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SectionHeader(
            title: '局域网访问',
            subtitle: '无需云服务器：手机 IPA 与电脑连接同一 Wi‑Fi，即可直接读取电脑本机模式的数据',
            padding: EdgeInsets.zero,
          ),
          const SizedBox(height: 12),
          if (canManageLan) ...<Widget>[
            if (_lanUnavailable)
              SettingsConnectionStatusLine(
                icon: Icons.warning_amber_rounded,
                color: palette.warning,
                text: '无法读取局域网状态：${_lanMessage ?? '本机服务未响应'}',
              )
            else if (_lanEnabled)
              SettingsConnectionStatusLine(
                icon: Icons.lan_rounded,
                color: palette.success,
                text: '局域网访问已开启 · 同一 Wi‑Fi 下的手机可直连本机服务',
              )
            else
              SettingsConnectionStatusLine(
                icon: Icons.lan_outlined,
                color: palette.onMuted,
                text: '局域网访问已关闭 · 当前仅本机可访问（默认安全）',
              ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '允许同一局域网内的设备访问',
                    style: context.texts.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Switch.adaptive(
                  key: const ValueKey<String>('settings-lan-switch'),
                  value: _lanEnabled,
                  onChanged: _lanBusy ? null : (bool value) => _toggleLan(value),
                ),
              ],
            ),
            if (_lanBusy) ...<Widget>[
              const SizedBox(height: 4),
              const LinearProgressIndicator(minHeight: 2),
            ],
            if (_lanEnabled && _lanUrls.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: palette.insetFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.hairline, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '手机端填写以下地址（同一 Wi‑Fi）',
                      style: context.texts.labelSmall?.copyWith(
                        color: palette.onMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    for (final url in _lanUrls)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: SelectableText(
                          normalizeLanBaseUrl(url),
                          style: context.mono.copyWith(
                            fontSize: 12,
                            color: palette.inkSecondary,
                            height: 1.35,
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('settings-copy-lan-pairing'),
                      onPressed: _copyPairingInfo,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('复制服务器地址与 Read Token'),
                    ),
                  ],
                ),
              ),
            ] else if (_lanEnabled && _lanLoaded) ...<Widget>[
              const SizedBox(height: 8),
              SettingsConnectionStatusLine(
                icon: Icons.wifi_off_rounded,
                color: palette.warning,
                text: '未检测到局域网 IPv4 地址，请检查电脑的 Wi‑Fi 或有线网络后重试',
              ),
            ],
            const SizedBox(height: 6),
            Text(
              '安全说明：局域网仅暴露 Read Token 只读接口；开启/关闭与自动配对仅允许在电脑本机操作。首次开启时 Windows/macOS 可能询问是否允许 Node 接受入站连接，请选择允许。',
              style: context.texts.labelSmall?.copyWith(color: palette.onMuted),
            ),
          ] else if (local != null) ...<Widget>[
            SettingsConnectionStatusLine(
              icon: Icons.info_outline_rounded,
              color: palette.accent,
              text: '当前正在通过局域网访问电脑本机服务；如需开启或关闭局域网访问，请在电脑端操作',
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: palette.hairline),
          const SizedBox(height: 12),
          Text(
            '手动填写（手机连接电脑 / 指定局域网地址）',
            style: context.texts.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            '在电脑端开启“局域网访问”后，把电脑显示的服务器地址与 Read Token 填入下方；电脑与手机需连接同一 Wi‑Fi。',
            style: context.texts.labelSmall?.copyWith(color: palette.onMuted),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey<String>('settings-local-manual-url'),
            controller: _manualUrl,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: '服务器地址',
              hintText: 'http://192.168.1.20:8787',
              prefixIcon: Icon(Icons.dns_outlined),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey<String>('settings-local-manual-token'),
            controller: _manualToken,
            obscureText: _obscureManualToken,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'Read Token',
              hintText: '电脑端显示的 Read Token',
              prefixIcon: const Icon(Icons.key_rounded),
              suffixIcon: IconButton(
                tooltip: _obscureManualToken ? '显示' : '隐藏',
                onPressed: () => setState(
                  () => _obscureManualToken = !_obscureManualToken,
                ),
                icon: Icon(
                  _obscureManualToken
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey<String>('settings-local-manual-save'),
              onPressed: _savingManual ? null : _saveManual,
              style: FilledButton.styleFrom(
                minimumSize: const Size(44, 48),
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              icon: _savingManual
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.link_rounded, size: 18),
              label: Text(_savingManual ? '正在连接…' : '保存并连接'),
            ),
          ),
        ],
      ),
    );
  }
}
/// Zero-deployment local mode: one tap discovers the engine running on this
/// computer and stores its Read Token in secure storage.
class _SettingsLocalConnectionCard extends StatelessWidget {
  const _SettingsLocalConnectionCard({
    required this.config,
    required this.connection,
    required this.busy,
    required this.backend,
    required this.restartingBackend,
    required this.onPair,
    required this.onLaunchLocal,
    required this.onRestartBackend,
    required this.onClear,
  });

  final AppConfig? config;
  final ConnectionStatus connection;
  final bool busy;
  final LocalBackendStatus backend;
  final bool restartingBackend;
  final VoidCallback onPair;
  final VoidCallback onLaunchLocal;
  final VoidCallback onRestartBackend;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final current = config;
    final local = current != null && current.isLocal && current.isConfigured
        ? current
        : null;
    // Auto-discovery may attach to a backend started outside this web/desktop
    // shell (for example the VS Code launcher helper). In that case the
    // supervisor still reports idle, but the service is demonstrably running;
    // show it as attached instead of contradicting the success banner.
    final attachedExternally =
        local != null &&
        connection.ok == true &&
        !backend.isRunning &&
        !backend.isBusy &&
        backend.state != LocalBackendState.failed;
    return GlassCard(
      key: const ValueKey<String>('settings-local-connection'),
      tier: GlassTier.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SectionHeader(
            title: '本机连接',
            subtitle: '零部署：点击下方按钮即可自动启动本机服务与依赖，无需手动运行脚本',
            padding: EdgeInsets.zero,
          ),
          const SizedBox(height: 12),
          if (local != null && connection.ok == true)
            SettingsConnectionStatusLine(
              icon: Icons.verified_rounded,
              color: palette.success,
              text: '本机服务连接正常 · 已校验本机 Read Token',
            )
          else if (connection.checking)
            SettingsConnectionStatusLine(
              icon: Icons.sync_rounded,
              color: palette.accent,
              text: backend.isBusy ? '正在启动本机服务…' : '正在发现本机服务…',
              pulse: true,
            )
          else if (connection.ok == false)
            SettingsConnectionStatusLine(
              icon: Icons.error_outline_rounded,
              color: palette.danger,
              text: '连接失败：${connection.message ?? '未知错误'}',
            )
          else if (local != null)
            SettingsConnectionStatusLine(
              icon: Icons.computer_rounded,
              color: palette.success,
              text: '本机模式已配对 · 点击“自动发现本机服务”可重新校验',
            )
          else
            SettingsConnectionStatusLine(
              icon: Icons.computer_rounded,
              color: palette.warning,
              text: backend.available
                  ? '尚未连接本机服务，点击“一键拉起本机服务”或“自动发现本机服务”即可自动启动'
                  : '尚未连接本机服务，请在电脑上启动 token-pulse local 后点击“自动发现本机服务”',
            ),
          if (backend.available) ...<Widget>[
            const SizedBox(height: 8),
            if (backend.isRunning)
              SettingsConnectionStatusLine(
                icon: Icons.desktop_windows_rounded,
                color: palette.success,
                text: backend.owned
                    ? '桌面应用已启动并守护本机后端（127.0.0.1:${backend.port ?? 8787}）'
                    : backend.launched
                    ? '已拉起本机后端并连接（127.0.0.1:${backend.port ?? 8787}）'
                    : '已连接到正在运行的本机后端（127.0.0.1:${backend.port ?? 8787}）',
              )
            else if (backend.isBusy)
              const SettingsConnectionStatusLine(
                icon: Icons.sync_rounded,
                color: Colors.blueAccent,
                text: '正在启动本机后端…',
                pulse: true,
              )
            else if (backend.state == LocalBackendState.failed)
              SettingsConnectionStatusLine(
                icon: Icons.error_outline_rounded,
                color: palette.danger,
                text: '本机后端启动失败：${backend.message ?? '未知错误'}',
              )
            else if (attachedExternally)
              SettingsConnectionStatusLine(
                icon: Icons.desktop_windows_rounded,
                color: palette.success,
                text: '已连接到正在运行的本机后端（127.0.0.1:${backend.port ?? 8787}）',
              )
            else
              SettingsConnectionStatusLine(
                icon: Icons.desktop_access_disabled_rounded,
                color: palette.warning,
                text: '本机后端已停止',
              ),
          ],
          if (local != null) ...<Widget>[
            const SizedBox(height: 10),
            SettingsCurrentEndpoint(
              baseUrl: local.baseUrl,
              readToken: local.readToken,
            ),
          ],
          const SizedBox(height: 14),
          if (backend.available) ...<Widget>[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey<String>('settings-launch-local'),
                onPressed: busy || restartingBackend ? null : onLaunchLocal,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(44, 48),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                icon: busy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.rocket_launch_rounded, size: 18),
                label: Text(busy ? '正在拉起本机服务…' : '一键拉起本机服务'),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey<String>('settings-pair-local'),
                  onPressed: busy ? null : onPair,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 48),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  icon: busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.wifi_find_rounded, size: 18),
                  label: Text(
                    busy
                        ? (backend.isBusy ? '正在启动本机服务…' : '正在发现…')
                        : '自动发现本机服务',
                  ),
                ),
              ),
              if (local != null) ...<Widget>[
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const ValueKey<String>(
                    'settings-clear-local-connection',
                  ),
                  onPressed: busy ? null : onClear,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 13,
                    ),
                  ),
                  child: const Text('断开本机'),
                ),
              ],
            ],
          ),
          if (backend.available &&
              !attachedExternally &&
              (backend.state == LocalBackendState.failed ||
                  backend.state == LocalBackendState.idle)) ...<Widget>[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey<String>('settings-restart-local-backend'),
                onPressed: busy || restartingBackend ? null : onRestartBackend,
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: Text(restartingBackend ? '正在启动…' : '重新启动本机后端'),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Icon(Icons.shield_outlined, size: 12, color: palette.onMuted),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  '本机数据仅保存在当前电脑（~/.token-pulse/local），不调用厂商接口；手机 IPA 可在同一 Wi‑Fi 下用局域网访问直连，外出请使用云端模式',
                  style: context.texts.labelSmall?.copyWith(
                    color: palette.onMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "琉璃光效" picker: lets the user choose the mood of the glazed-light bloom
/// that plays when the usage island opens, and replay it as a full-screen
/// preview. The selection is persisted through [liuliStyleProvider].
class _LiuliEffectCard extends StatelessWidget {
  const _LiuliEffectCard({
    required this.selected,
    required this.onSelect,
    required this.onPreview,
  });

  final LiuliEffectStyle selected;
  final ValueChanged<LiuliEffectStyle> onSelect;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    return GlassCard(
      key: const ValueKey<String>('settings-liuli-card'),
      tier: GlassTier.inset,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome_rounded, size: 15, color: palette.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '琉璃光效',
                  style: context.texts.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '当前：${selected.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: context.texts.labelSmall?.copyWith(
                    color: palette.onMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '打开日卡或月卡时在页面边缘流动的琉璃光影，选一款喜欢的质感，点一下就会预览。',
            style: context.texts.labelSmall?.copyWith(
              color: palette.onMuted,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final double tileWidth = ((constraints.maxWidth - 10) / 2)
                  .clamp(104.0, 220.0)
                  .toDouble();
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: <Widget>[
                  for (final style in LiuliEffectStyle.values)
                    SizedBox(
                      width: tileWidth,
                      child: _LiuliStyleTile(
                        style: style,
                        selected: style == selected,
                        isDark: isDark,
                        palette: palette,
                        onTap: () => onSelect(style),
                      ),
                    ),
                ],
              );
            },
          ),
          if (selected.isEnabled) ...<Widget>[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('settings-liuli-preview'),
                onPressed: onPreview,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  foregroundColor: palette.accent,
                  side: BorderSide(
                    color: palette.accent.withValues(alpha: 0.40),
                  ),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: const Text('预览光效'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One selectable glazed-light style: gradient swatch, name and description.
class _LiuliStyleTile extends StatelessWidget {
  const _LiuliStyleTile({
    required this.style,
    required this.selected,
    required this.isDark,
    required this.palette,
    required this.onTap,
  });

  final LiuliEffectStyle style;
  final bool selected;
  final bool isDark;
  final AppPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final List<Color> swatch = liuliSwatchColors(
      style,
      base: palette.accentBright,
      secondary: palette.accentSecondary,
      isDark: isDark,
    );
    final Color primary = swatch.first;
    return Semantics(
      button: true,
      selected: selected,
      label: '${style.label}光效 ${style.description}',
      child: GestureDetector(
        key: ValueKey<String>('settings-liuli-${style.storageId}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected
                ? primary.withValues(alpha: isDark ? 0.16 : 0.10)
                : palette.insetFill.withValues(alpha: 0.55),
            border: Border.all(
              color: selected
                  ? primary.withValues(alpha: 0.78)
                  : palette.hairline,
              width: selected ? 1.1 : 0.8,
            ),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: primary.withValues(alpha: 0.20),
                      blurRadius: 14,
                      spreadRadius: -4,
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: style.isEnabled
                          ? LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: <Color>[swatch[0], swatch[1], swatch[2]],
                            )
                          : null,
                      color: style.isEnabled
                          ? null
                          : palette.onMuted.withValues(alpha: 0.14),
                      boxShadow: style.isEnabled
                          ? <BoxShadow>[
                              BoxShadow(
                                color: swatch[0].withValues(alpha: 0.38),
                                blurRadius: 10,
                                spreadRadius: -2,
                              ),
                            ]
                          : null,
                    ),
                    child: style.isEnabled
                        ? const SizedBox.shrink()
                        : Icon(
                            Icons.block_rounded,
                            size: 14,
                            color: palette.onMuted,
                          ),
                  ),
                  const Spacer(),
                  if (selected)
                    Icon(Icons.check_circle_rounded, size: 16, color: primary),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                style.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.texts.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: selected ? palette.ink : palette.inkSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                style.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.texts.labelSmall?.copyWith(
                  fontSize: 9.8,
                  height: 1.3,
                  color: palette.onMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
