import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/errors/api_exception.dart';
import '../../core/formatters/formatters.dart';
import '../../core/storage/config_store.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/catalog.dart';
import '../../data/models/devices.dart';
import '../../providers/core_providers.dart';
import '../../providers/data_providers.dart';
import '../../providers/theme_provider.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/theme_button.dart';
import '../theme/theme_workbench.dart';
import 'settings_cards.dart';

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

  @override
  void initState() {
    super.initState();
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
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  Future<void> _saveConnection() async {
    final rawUrl = _baseUrl.text.trim();
    final token = _token.text.trim();
    final uri = Uri.tryParse(rawUrl);
    if (rawUrl.isEmpty || uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      _showMessage('请输入有效的云端服务地址（以 http:// 或 https:// 开头）');
      return;
    }
    if (token.isEmpty) {
      _showMessage('请输入 Read Token');
      return;
    }
    final candidate = AppConfig(baseUrl: normalizeBaseUrl(rawUrl), readToken: token);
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
      ref.read(connectionStatusProvider.notifier).markFailure(error.userMessage);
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
          TextButton(key: const ValueKey<String>('dialog-cancel'), onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(key: const ValueKey<String>('dialog-confirm'), onPressed: () => Navigator.of(context).pop(true), child: const Text('清除')),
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

  Future<void> _syncNow() async {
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
      _showMessage('已触发手动同步');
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
          TextButton(key: const ValueKey<String>('dialog-cancel'), onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(key: const ValueKey<String>('dialog-confirm'), onPressed: () => Navigator.of(context).pop(true), child: const Text('清除')),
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
    final connection = ref.watch(connectionStatusProvider);
    final range = ref.watch(rangeProvider);
    final catalogAsync = ref.watch(catalogProvider);
    final themeState = ref.watch(themeProvider);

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
                    Text('设置与设备', style: context.texts.headlineSmall?.copyWith(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.7)),
                    const SizedBox(height: 2),
                    Text('云端连接、时间范围、开发机与 Catalog 定价', style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const ThemeButton(key: ValueKey<String>('theme-button-settings')),
            ],
          ),
          const SizedBox(height: 14),
          GlassCard(
            key: const ValueKey<String>('settings-connection'),
            tier: GlassTier.hero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SectionHeader(title: '云端连接', subtitle: 'Base URL 与 Read Token 保存在系统安全存储（Keychain）', padding: EdgeInsets.zero),
                const SizedBox(height: 12),
                if (config != null && config.isConfigured && connection.ok == true)
                  SettingsConnectionStatusLine(icon: Icons.verified_rounded, color: palette.success, text: '连接正常 · 已校验云端服务与 Read Token')
                else if (connection.checking)
                  SettingsConnectionStatusLine(icon: Icons.sync_rounded, color: palette.accent, text: '正在校验云端连接…', pulse: true)
                else if (connection.ok == false)
                  SettingsConnectionStatusLine(icon: Icons.error_outline_rounded, color: palette.danger, text: '连接失败：${connection.message ?? '未知错误'}')
                else if (config != null && !config.isConfigured)
                  SettingsConnectionStatusLine(icon: Icons.cloud_off_rounded, color: palette.warning, text: '尚未配置云端服务，请填写下方地址与 Read Token'),
                if (config != null && config.isConfigured) ...<Widget>[
                  const SizedBox(height: 10),
                  SettingsCurrentEndpoint(baseUrl: config.baseUrl, readToken: config.readToken),
                ],
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey<String>('settings-base-url'),
                  controller: _baseUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(labelText: '云端服务地址', hintText: 'https://your-server.example', prefixIcon: Icon(Icons.link_rounded, size: 18)),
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
                      onPressed: () => setState(() => _obscureToken = !_obscureToken),
                      icon: Icon(_obscureToken ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 18),
                      tooltip: _obscureToken ? '显示 Token' : '隐藏 Token',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Icon(Icons.lock_outline_rounded, size: 12, color: palette.onMuted),
                    const SizedBox(width: 4),
                    Expanded(child: Text('Token 仅保存在系统 Keychain，不会写入本地快照缓存', style: context.texts.labelSmall?.copyWith(color: palette.onMuted))),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey<String>('settings-save-connection'),
                        onPressed: _saving ? null : _saveConnection,
                        style: FilledButton.styleFrom(minimumSize: const Size(44, 48), padding: const EdgeInsets.symmetric(vertical: 13)),
                        child: _saving
                            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary))
                            : const Text('保存并校验'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: const ValueKey<String>('settings-clear-connection'),
                      onPressed: _saving ? null : _clearConnection,
                      style: OutlinedButton.styleFrom(minimumSize: const Size(44, 48), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13)),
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
                      Text('时间范围', style: context.texts.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('影响 Harnesses / Models 排行与详情 · 当前：${rangeLabel(range)}', style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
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
                              Icon(Icons.palette_outlined, size: 15, color: palette.accent),
                              const SizedBox(width: 6),
                              Text('外观与主题', style: context.texts.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text('当前：${themeStateLabel(themeState, Theme.of(context).brightness)} · 预设与自定义调色盘', style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: const ValueKey<String>('settings-open-theme'),
                      onPressed: () => showThemeWorkbench(context),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(44, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                        foregroundColor: palette.accent,
                        side: BorderSide(color: palette.accent.withValues(alpha: 0.40)),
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
                      for (final color in <Color>[palette.backgroundGradient.first, palette.surface, palette.accent, palette.accentSecondary, palette.chartSeries[2]])
                        Expanded(
                          child: Container(
                            height: 7,
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4), border: Border.all(color: palette.hairline, width: 0.5)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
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
                  if (result.stale) ...<Widget>[OfflineBanner(lastSyncedAt: result.fetchedAt), const SizedBox(height: 10)],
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
          const SectionHeader(title: 'Catalog 配置', subtitle: '厂商别名与自定义模型单价（/config/catalog）'),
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
                          style: context.texts.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        if (catalog.updatedAt != null) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            '更新于 ${formatDateTimeFull(parseIso(catalog.updatedAt))}',
                            style: context.mono.copyWith(fontSize: 10.5, color: palette.onMuted, height: 1.3),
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
                    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 46), foregroundColor: palette.accent, side: BorderSide(color: palette.accent.withValues(alpha: 0.40))),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('编辑厂商别名与定价'),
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
                    style: FilledButton.styleFrom(minimumSize: const Size(44, 46), padding: const EdgeInsets.symmetric(vertical: 12)),
                    icon: _syncing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.sync_rounded, size: 18),
                    label: const Text('手动同步云端数据'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('settings-clear-cache'),
                    onPressed: _clearCache,
                    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 46), padding: const EdgeInsets.symmetric(vertical: 12)),
                    icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                    label: const Text('清除本地缓存'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: Text('TokenPulse · 只读访问 · App Group ${AppConstants.appGroupId}', style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontSize: 10.5)),
          ),
        ],
      ),
    );
  }
}
