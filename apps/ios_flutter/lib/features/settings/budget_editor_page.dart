import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/api_exception.dart';
import '../../core/formatters/formatters.dart';
import '../../core/storage/config_store.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/budget.dart';
import '../../data/repository.dart';
import '../../providers/core_providers.dart';
import '../../providers/data_providers.dart';
import '../../widgets/detail_header.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/section_header.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../budget/budget_widgets.dart';
import 'budget_webhook_dialog.dart';

/// Budget guard editor: limits, alert thresholds, spike detection and webhook
/// channels. In local mode the loopback admin API needs no key; in cloud mode
/// the user unlocks editing with the server ADMIN_KEY (read-only status stays
/// visible without it).
class BudgetEditorPage extends ConsumerStatefulWidget {
  const BudgetEditorPage({super.key});

  @override
  ConsumerState<BudgetEditorPage> createState() => _BudgetEditorPageState();
}

class _BudgetEditorPageState extends ConsumerState<BudgetEditorPage> {
  final TextEditingController _adminKey = TextEditingController();
  final TextEditingController _dailyCost = TextEditingController();
  final TextEditingController _monthlyCost = TextEditingController();
  final TextEditingController _dailyTokens = TextEditingController();
  final TextEditingController _monthlyTokens = TextEditingController();
  final TextEditingController _warnPct = TextEditingController();
  final TextEditingController _criticalPct = TextEditingController();
  final TextEditingController _spikeMultiplier = TextEditingController();

  BudgetAdminResponse? _admin;
  BudgetConfig? _draft;
  bool _dirty = false;
  bool _saving = false;
  bool _loadingAdmin = false;
  bool _adminAttempted = false;
  bool _obscureAdminKey = true;
  String? _adminError;
  String? _testingId;

  @override
  void initState() {
    super.initState();
    ref.listenManual<AsyncValue<AppConfig>>(configProvider, (previous, next) {
      final config = next.value;
      if (config != null && config.isLocal && !_adminAttempted) {
        _loadAdmin();
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _adminKey.dispose();
    _dailyCost.dispose();
    _monthlyCost.dispose();
    _dailyTokens.dispose();
    _monthlyTokens.dispose();
    _warnPct.dispose();
    _criticalPct.dispose();
    _spikeMultiplier.dispose();
    super.dispose();
  }

  bool get _localMode => ref.read(configProvider).value?.isLocal ?? false;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  String _adminErrorText(ApiException error) {
    if (error.statusCode == 401 || error.statusCode == 403 || error.code == 'unauthorized' || error.code == 'forbidden') {
      return 'Admin Key 无效，或当前无权访问预算管理接口';
    }
    if (error.statusCode == 422 || error.code == 'validation_error') {
      return '请求参数校验失败：${error.message}';
    }
    return error.userMessage;
  }

  static String _formatNumberInput(num? value) {
    if (value == null) return '';
    if (value is int) return '$value';
    final d = value.toDouble();
    if (d == d.roundToDouble()) return d.toStringAsFixed(0);
    return d.toString();
  }

  void _hydrate(BudgetAdminResponse admin) {
    final config = admin.config;
    _admin = admin;
    _draft = config;
    _dirty = false;
    _dailyCost.text = _formatNumberInput(config.dailyCostLimitUsd);
    _monthlyCost.text = _formatNumberInput(config.monthlyCostLimitUsd);
    _dailyTokens.text = config.dailyTokenLimit?.toString() ?? '';
    _monthlyTokens.text = config.monthlyTokenLimit?.toString() ?? '';
    _warnPct.text = '${config.warnThresholdPct}';
    _criticalPct.text = '${config.criticalThresholdPct}';
    _spikeMultiplier.text = _formatNumberInput(config.spikeMultiplier);
  }

  Future<void> _loadAdmin() async {
    if (_loadingAdmin) return;
    final config = ref.read(configProvider).value;
    if (config == null) return;
    final local = config.isLocal;
    final adminKey = local ? null : _adminKey.text.trim();
    if (!local && adminKey!.isEmpty) {
      setState(() => _adminError = '请输入 Admin Key');
      return;
    }
    setState(() {
      _loadingAdmin = true;
      _adminError = null;
      _adminAttempted = true;
    });
    try {
      final admin = await ref.read(repositoryProvider).fetchBudgetAdmin(adminKey: adminKey);
      if (!mounted) return;
      setState(() {
        _hydrate(admin);
        _loadingAdmin = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingAdmin = false;
        _adminError = _adminErrorText(error);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingAdmin = false;
        _adminError = '$error';
      });
    }
  }

  void _applyDraft(BudgetConfig next) {
    setState(() {
      _draft = next;
      _dirty = true;
    });
  }

  void _onFieldsChanged() {
    final draft = _draft;
    if (draft == null) return;
    final dailyCostText = _dailyCost.text.trim();
    final monthlyCostText = _monthlyCost.text.trim();
    final dailyTokensText = _dailyTokens.text.trim();
    final monthlyTokensText = _monthlyTokens.text.trim();
    final spikeText = _spikeMultiplier.text.trim();
    setState(() {
      _draft = draft.copyWith(
        dailyCostLimitUsd: double.tryParse(dailyCostText),
        clearDailyCostLimit: dailyCostText.isEmpty,
        monthlyCostLimitUsd: double.tryParse(monthlyCostText),
        clearMonthlyCostLimit: monthlyCostText.isEmpty,
        dailyTokenLimit: int.tryParse(dailyTokensText),
        clearDailyTokenLimit: dailyTokensText.isEmpty,
        monthlyTokenLimit: int.tryParse(monthlyTokensText),
        clearMonthlyTokenLimit: monthlyTokensText.isEmpty,
        warnThresholdPct: int.tryParse(_warnPct.text.trim()),
        criticalThresholdPct: int.tryParse(_criticalPct.text.trim()),
        spikeMultiplier: double.tryParse(spikeText),
        clearSpikeMultiplier: spikeText.isEmpty,
      );
      _dirty = true;
    });
  }

  String? _validateDraft() {
    String? checkCost(TextEditingController controller, String label) {
      final text = controller.text.trim();
      if (text.isEmpty) return null;
      final value = double.tryParse(text);
      if (value == null || !value.isFinite || value <= 0 || value > 1e9) {
        return '$label 需为大于 0 的数字';
      }
      return null;
    }

    String? checkTokens(TextEditingController controller, String label) {
      final text = controller.text.trim();
      if (text.isEmpty) return null;
      final value = int.tryParse(text);
      if (value == null || value <= 0 || value > 1e15) {
        return '$label 需为正整数';
      }
      return null;
    }

    final costError = checkCost(_dailyCost, '日成本限额') ?? checkCost(_monthlyCost, '月成本限额');
    if (costError != null) return costError;
    final tokenError = checkTokens(_dailyTokens, '日 Token 限额') ?? checkTokens(_monthlyTokens, '月 Token 限额');
    if (tokenError != null) return tokenError;
    final warn = int.tryParse(_warnPct.text.trim());
    if (warn == null || warn < 1 || warn > 100) return '预警阈值需为 1-100 的整数';
    final critical = int.tryParse(_criticalPct.text.trim());
    if (critical == null || critical < 1 || critical > 100) return '严重阈值需为 1-100 的整数';
    if (critical < warn) return '严重阈值不能低于预警阈值';
    final spikeText = _spikeMultiplier.text.trim();
    if (spikeText.isNotEmpty) {
      final spike = double.tryParse(spikeText);
      if (spike == null || !spike.isFinite || spike < 1 || spike > 1000) {
        return '突增倍数需在 1-1000 之间';
      }
    }
    final draft = _draft;
    if (draft == null) return '配置尚未加载';
    if (draft.webhooks.length > 20) return '最多配置 20 个 Webhook';
    final ids = <String>{};
    for (final webhook in draft.webhooks) {
      if (!ids.add(webhook.id)) return 'Webhook ID 不能重复：${webhook.id}';
    }
    return null;
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || _saving) return;
    final validation = _validateDraft();
    if (validation != null) {
      _showMessage(validation);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('保存预算与预警配置'),
        content: Text(
          '将保存日/月成本与 Token 限额、告警阈值（预警 ${draft.warnThresholdPct}% / 严重 ${draft.criticalThresholdPct}%）'
          '${draft.spikeMultiplier != null ? '、突增监测 ${_formatNumberInput(draft.spikeMultiplier)}×' : ''}'
          '与 ${draft.webhooks.length} 个 Webhook 渠道。',
        ),
        actions: <Widget>[
          TextButton(key: const ValueKey<String>('dialog-cancel'), onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(key: const ValueKey<String>('dialog-confirm'), onPressed: () => Navigator.of(context).pop(true), child: const Text('确认保存')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      final adminKey = _localMode ? null : _adminKey.text.trim();
      final saved = await ref.read(repositoryProvider).saveBudget(draft, adminKey: adminKey);
      if (!mounted) return;
      setState(() {
        _hydrate(saved);
        _saving = false;
      });
      ref.invalidate(budgetStatusProvider);
      _showMessage('预算配置已保存');
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('保存失败：${_adminErrorText(error)}');
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('保存失败：$error');
    }
  }

  Future<void> _testWebhook(BudgetWebhookConfig webhook) async {
    if (_testingId != null) return;
    setState(() => _testingId = webhook.id);
    try {
      final adminKey = _localMode ? null : _adminKey.text.trim();
      final result = await ref.read(repositoryProvider).testBudgetWebhook(webhook: webhook, adminKey: adminKey);
      if (!mounted) return;
      setState(() => _testingId = null);
      if (result.ok) {
        _showMessage('测试成功 · ${budgetWebhookKindLabel(result.kind)} · ${result.durationMs.round()}ms');
      } else {
        final reason = result.error ?? (result.statusCode != null ? 'HTTP ${result.statusCode}' : '未知错误');
        _showMessage('测试失败：$reason');
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _testingId = null);
      _showMessage('测试失败：${_adminErrorText(error)}');
    } catch (error) {
      if (!mounted) return;
      setState(() => _testingId = null);
      _showMessage('测试失败：$error');
    }
  }

  String _nextWebhookId(List<BudgetWebhookConfig> webhooks) {
    final existing = webhooks.map((webhook) => webhook.id).toSet();
    for (var index = 1; index <= 20; index++) {
      final candidate = 'hook-$index';
      if (!existing.contains(candidate)) return candidate;
    }
    return 'hook-${DateTime.now().millisecondsSinceEpoch}';
  }

  Future<void> _addWebhook() async {
    final draft = _draft;
    if (draft == null) return;
    if (draft.webhooks.length >= 20) {
      _showMessage('最多配置 20 个 Webhook');
      return;
    }
    final result = await showDialog<BudgetWebhookConfig>(
      context: context,
      builder: (context) => BudgetWebhookDialog(initialId: _nextWebhookId(draft.webhooks)),
    );
    if (result == null || !mounted) return;
    final current = _draft;
    if (current == null) return;
    _applyDraft(current.copyWith(webhooks: <BudgetWebhookConfig>[...current.webhooks, result]));
  }

  Future<void> _editWebhook(BudgetWebhookConfig webhook) async {
    final result = await showDialog<BudgetWebhookConfig>(
      context: context,
      builder: (context) => BudgetWebhookDialog(initialId: webhook.id, initial: webhook),
    );
    if (result == null || !mounted) return;
    final current = _draft;
    if (current == null) return;
    _applyDraft(current.copyWith(
      webhooks: <BudgetWebhookConfig>[
        for (final item in current.webhooks) item.id == webhook.id ? result : item,
      ],
    ));
  }

  Future<void> _deleteWebhook(BudgetWebhookConfig webhook) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除 Webhook'),
        content: Text('确定删除「${webhook.name}」？保存配置后生效。'),
        actions: <Widget>[
          TextButton(key: const ValueKey<String>('dialog-cancel'), onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(key: const ValueKey<String>('dialog-confirm'), onPressed: () => Navigator.of(context).pop(true), child: const Text('删除')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final current = _draft;
    if (current == null) return;
    _applyDraft(current.copyWith(
      webhooks: <BudgetWebhookConfig>[
        for (final item in current.webhooks)
          if (item.id != webhook.id) item,
      ],
    ));
  }

  void _toggleWebhook(BudgetWebhookConfig webhook, bool enabled) {
    final current = _draft;
    if (current == null) return;
    _applyDraft(current.copyWith(
      webhooks: <BudgetWebhookConfig>[
        for (final item in current.webhooks)
          if (item.id == webhook.id) item.copyWith(enabled: enabled) else item,
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final budgetAsync = ref.watch(budgetStatusProvider);
    final localMode = ref.watch(configProvider).value?.isLocal ?? false;
    final draft = _draft;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: draft == null
              ? _buildReadOnly(context, budgetAsync, localMode)
              : _buildEditor(context, draft, budgetAsync),
        ),
      ),
    );
  }

  Widget _buildReadOnly(BuildContext context, AsyncValue<RepositoryResult<BudgetStatusResponse>> budgetAsync, bool localMode) {
    final palette = context.palette;
    return ListView(
      key: const ValueKey<String>('budget-editor-loading'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
      children: <Widget>[
        const DetailHeader(title: '预算与预警', subtitle: '日/月限额、烧钱速率与 Webhook 通知', fallbackLocation: '/settings'),
        const SizedBox(height: 14),
        _buildStatusCard(context, budgetAsync),
        const SizedBox(height: 16),
        GlassCard(
          key: const ValueKey<String>('budget-access-card'),
          tier: GlassTier.inset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(localMode ? Icons.tune_rounded : Icons.lock_outline_rounded, size: 16, color: palette.accent),
                  const SizedBox(width: 8),
                  Text(
                    localMode ? '本机模式 · 可直接编辑' : '云端模式 · 需要 Admin Key',
                    style: context.texts.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                localMode
                    ? '本机服务对环回请求免 Admin Key 放行。加载配置后即可编辑预算阈值与 Webhook 渠道。'
                    : '当前仅可查看今日/本月消耗与烧钱速率。输入服务端 ADMIN_KEY 后可编辑并保存预算与 Webhook 配置；Admin Key 仅保存在本页内存中。',
                style: context.texts.bodySmall?.copyWith(color: palette.onMuted, height: 1.45),
              ),
              if (!localMode) ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('budget-admin-key'),
                  controller: _adminKey,
                  obscureText: _obscureAdminKey,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _loadAdmin(),
                  decoration: InputDecoration(
                    labelText: 'Admin Key',
                    hintText: '服务端 ADMIN_KEY',
                    prefixIcon: const Icon(Icons.key_rounded, size: 18),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscureAdminKey = !_obscureAdminKey),
                      icon: Icon(_obscureAdminKey ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 18),
                      tooltip: _obscureAdminKey ? '显示 Admin Key' : '隐藏 Admin Key',
                    ),
                  ),
                ),
              ],
              if (_adminError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _adminError!,
                    key: const ValueKey<String>('budget-admin-error'),
                    style: context.texts.labelSmall?.copyWith(color: palette.danger, fontWeight: FontWeight.w700),
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: ValueKey<String>(localMode ? 'budget-retry-load' : 'budget-unlock'),
                  onPressed: _loadingAdmin ? null : _loadAdmin,
                  style: FilledButton.styleFrom(minimumSize: const Size(44, 46)),
                  icon: _loadingAdmin
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(localMode ? Icons.refresh_rounded : Icons.lock_open_rounded, size: 18),
                  label: Text(
                    _loadingAdmin
                        ? '正在加载…'
                        : localMode
                        ? (_adminAttempted ? '重新加载配置' : '加载配置')
                        : '验证并解锁编辑',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Icon(Icons.info_outline_rounded, size: 13, color: palette.onMuted),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '预算与 Webhook 配置仅管理员可读写；只读状态接口绝不返回 Webhook URL 或签名密钥。',
                style: context.texts.labelSmall?.copyWith(color: palette.onMuted, height: 1.4),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _periodDetail(BudgetPeriodStatus period, {required bool daily}) {
    final parts = <String>[
      '已消耗 ${formatUsd(period.spentUsd)}',
      '${formatCompact(period.spentTokens)} tokens',
    ];
    final limits = <String>[];
    if (period.costLimitUsd != null) limits.add('限额 ${formatUsd(period.costLimitUsd)}');
    if (period.tokenLimit != null) limits.add('${formatCompact(period.tokenLimit!)} tokens');
    if (limits.isNotEmpty) parts.add(limits.join(' / '));
    if (daily) parts.add('预计 ${formatUsd(period.projectedUsd)}');
    return parts.join(' · ');
  }

  String _spikeText(BudgetSpikeStatus spike) {
    if (spike.active) {
      final ratio = spike.ratio != null ? '，为 7 天基线的 ${spike.ratio!.toStringAsFixed(1)}×' : '';
      return '突增预警已触发 · 近 15 分钟 ${formatCompact(spike.currentTokensPerMin)} tok/min$ratio';
    }
    final baseline = spike.baselineTokensPerMin;
    if (baseline == null) {
      return '突增监测 ${_formatNumberInput(spike.multiplier)}× · 近 15 分钟 ${formatCompact(spike.currentTokensPerMin)} tok/min · 暂无 7 天基线';
    }
    return '突增监测 ${_formatNumberInput(spike.multiplier)}× · 近 15 分钟 ${formatCompact(spike.currentTokensPerMin)} tok/min · 7 天基线 ${formatCompact(baseline)} tok/min';
  }

  Widget _buildStatusCard(BuildContext context, AsyncValue<RepositoryResult<BudgetStatusResponse>> budgetAsync) {
    final palette = context.palette;
    return GlassCard(
      key: const ValueKey<String>('budget-status-card'),
      tier: GlassTier.inset,
      child: SnapshotView<BudgetStatusResponse>(
        value: budgetAsync,
        onRetry: () async {
          ref.invalidate(budgetStatusProvider);
          try {
            await ref.read(budgetStatusProvider.future);
          } catch (_) {
            // Surfaced through the AsyncValue error state.
          }
        },
        skeleton: const SkeletonCard(height: 118, lines: 3),
        builder: (context, result) {
          final status = result.data;
          final spike = status.spike;
          final small = context.texts.labelSmall?.copyWith(color: palette.onMuted, height: 1.35);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.speed_rounded, size: 16, color: palette.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '实时消耗与烧钱速率',
                      style: context.texts.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (result.stale)
                    InfoChip(label: '缓存快照', color: palette.warning, icon: Icons.cloud_off_rounded),
                ],
              ),
              const SizedBox(height: 12),
              if (!status.configured)
                Text(
                  '尚未配置预算守护。保存配置后，概览页 Hero 卡片与用量灵动岛会显示今日/本月预算进度与当前烧钱速率。',
                  style: context.texts.bodySmall?.copyWith(color: palette.onMuted, height: 1.45),
                )
              else ...<Widget>[
                if (status.showProgress) ...<Widget>[
                  BudgetPeriodRow(
                    label: '今日',
                    period: status.day,
                    barKey: const ValueKey<String>('budget-status-day-bar'),
                    badgeKey: const ValueKey<String>('budget-status-day-badge'),
                  ),
                  const SizedBox(height: 4),
                  Text(_periodDetail(status.day, daily: true), style: small),
                  const SizedBox(height: 9),
                  BudgetPeriodRow(
                    label: '本月',
                    period: status.month,
                    barKey: const ValueKey<String>('budget-status-month-bar'),
                    badgeKey: const ValueKey<String>('budget-status-month-badge'),
                  ),
                  const SizedBox(height: 4),
                  Text(_periodDetail(status.month, daily: false), style: small),
                ] else
                  Text(
                    '已启用告警配置，但尚未设置日/月限额；设置限额后才会显示预算进度。',
                    style: context.texts.bodySmall?.copyWith(color: palette.onMuted, height: 1.45),
                  ),
                const SizedBox(height: 10),
                Divider(height: 1, color: palette.hairline),
                const SizedBox(height: 9),
                Row(
                  children: <Widget>[
                    Icon(Icons.local_fire_department_rounded, size: 14, color: palette.accent),
                    const SizedBox(width: 5),
                    Text(
                      '烧钱速率',
                      style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: BudgetBurnBadge(key: const ValueKey<String>('budget-status-burn'), burn: status.burnRate),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '近 1 小时 ${formatCompact(status.burnRate.window60mTokensPerMin)} tok/min · ${formatUsd(status.burnRate.window60mUsdPerHour)}/h',
                  style: small,
                ),
                if (spike.enabled) ...<Widget>[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        spike.active ? Icons.warning_amber_rounded : Icons.monitor_heart_outlined,
                        size: 14,
                        color: spike.active ? palette.danger : palette.onMuted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _spikeText(spike),
                          key: const ValueKey<String>('budget-status-spike'),
                          style: context.texts.labelSmall?.copyWith(
                            color: spike.active ? palette.danger : palette.onMuted,
                            fontWeight: spike.active ? FontWeight.w700 : FontWeight.w500,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
              if (result.stale) ...<Widget>[
                const SizedBox(height: 8),
                OfflineBanner(lastSyncedAt: result.fetchedAt),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _numberField({
    required Key key,
    required TextEditingController controller,
    required String label,
    String? hint,
    String? suffix,
    bool decimal = true,
  }) {
    return TextField(
      key: key,
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (_) => _onFieldsChanged(),
      decoration: InputDecoration(labelText: label, hintText: hint, suffixText: suffix),
    );
  }

  IconData _webhookIcon(String kind) {
    switch (kind) {
      case 'feishu':
      case 'dingtalk':
        return Icons.chat_bubble_outline_rounded;
      case 'telegram':
        return Icons.send_rounded;
      case 'bark':
        return Icons.notifications_active_outlined;
      default:
        return Icons.webhook_rounded;
    }
  }

  String _maskUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final hasPath = uri.path.isNotEmpty && uri.path != '/';
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host}$port${hasPath ? '/…' : ''}';
  }

  Widget _buildWebhookCard(BuildContext context, BudgetWebhookConfig webhook) {
    final palette = context.palette;
    final testing = _testingId == webhook.id;
    final compactButton = TextButton.styleFrom(
      minimumSize: const Size(44, 36),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      visualDensity: VisualDensity.compact,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        key: ValueKey<String>('budget-webhook-${webhook.id}'),
        tier: GlassTier.inset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: context.isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(_webhookIcon(webhook.kind), size: 18, color: palette.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        webhook.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.texts.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${budgetWebhookKindLabel(webhook.kind)} · 冷却 ${webhook.cooldownMinutes} 分钟${webhook.enabled ? '' : ' · 已停用'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.texts.labelSmall?.copyWith(color: palette.onMuted),
                      ),
                    ],
                  ),
                ),
                Switch(
                  key: ValueKey<String>('budget-webhook-enabled-${webhook.id}'),
                  value: webhook.enabled,
                  onChanged: (value) => _toggleWebhook(webhook, value),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _maskUrl(webhook.url),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.mono.copyWith(fontSize: 10.5, color: palette.onMuted, height: 1.3),
            ),
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                TextButton.icon(
                  key: ValueKey<String>('budget-webhook-test-${webhook.id}'),
                  onPressed: _testingId != null ? null : () => _testWebhook(webhook),
                  style: compactButton,
                  icon: testing
                      ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send_rounded, size: 15),
                  label: Text(testing ? '测试中…' : '测试'),
                ),
                const Spacer(),
                TextButton.icon(
                  key: ValueKey<String>('budget-webhook-edit-${webhook.id}'),
                  onPressed: () => _editWebhook(webhook),
                  style: compactButton,
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('编辑'),
                ),
                TextButton.icon(
                  key: ValueKey<String>('budget-webhook-delete-${webhook.id}'),
                  onPressed: () => _deleteWebhook(webhook),
                  style: compactButton.copyWith(foregroundColor: WidgetStatePropertyAll<Color>(palette.danger)),
                  icon: const Icon(Icons.delete_outline_rounded, size: 15),
                  label: const Text('删除'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditor(BuildContext context, BudgetConfig draft, AsyncValue<RepositoryResult<BudgetStatusResponse>> budgetAsync) {
    final palette = context.palette;
    final updatedAt = _admin?.updatedAt;
    final meta = _dirty
        ? '有未保存的修改 · 点击保存后生效'
        : updatedAt != null
        ? '配置已同步 · 更新于 ${formatDateTimeFull(updatedAt)}'
        : '配置已同步 · 尚未保存过配置';
    final alerts = _admin?.alerts ?? const <BudgetAlertRecord>[];
    final saveSpinner = SizedBox(
      width: 15,
      height: 15,
      child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary),
    );
    return ListView(
      key: const ValueKey<String>('budget-editor-list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: <Widget>[
        DetailHeader(
          title: '预算与预警',
          subtitle: '日/月限额、烧钱速率与 Webhook 通知',
          trailing: FilledButton(
            key: const ValueKey<String>('budget-save'),
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(
              minimumSize: const Size(44, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: _saving ? saveSpinner : const Text('保存'),
          ),
          fallbackLocation: '/settings',
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: palette.insetFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.hairline, width: 1),
          ),
          child: Row(
            children: <Widget>[
              Icon(_dirty ? Icons.edit_note_rounded : Icons.verified_outlined, size: 15, color: _dirty ? palette.warning : palette.accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  meta,
                  style: context.mono.copyWith(
                    fontSize: 11,
                    height: 1.35,
                    color: _dirty ? palette.warning : palette.inkSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_dirty) ...<Widget>[
          Container(
            key: const ValueKey<String>('budget-dirty-banner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: palette.warning.withValues(alpha: context.isDark ? 0.16 : 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.warning.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.edit_note_rounded, size: 16, color: palette.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '有未保存的修改，点击右上角「保存」提交到服务端',
                    style: context.texts.labelSmall?.copyWith(color: palette.warning, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        _buildStatusCard(context, budgetAsync),
        const SizedBox(height: 20),
        const SectionHeader(title: '预算限额', subtitle: '日/月成本（USD）与 Token 限额，留空表示不限制'),
        GlassCard(
          key: const ValueKey<String>('budget-limits-card'),
          tier: GlassTier.inset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: _numberField(
                      key: const ValueKey<String>('budget-input-daily-cost'),
                      controller: _dailyCost,
                      label: '日成本限额 (USD)',
                      hint: '不限制',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _numberField(
                      key: const ValueKey<String>('budget-input-monthly-cost'),
                      controller: _monthlyCost,
                      label: '月成本限额 (USD)',
                      hint: '不限制',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _numberField(
                      key: const ValueKey<String>('budget-input-daily-tokens'),
                      controller: _dailyTokens,
                      label: '日 Token 限额',
                      hint: '不限制',
                      decimal: false,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _numberField(
                      key: const ValueKey<String>('budget-input-monthly-tokens'),
                      controller: _monthlyTokens,
                      label: '月 Token 限额',
                      hint: '不限制',
                      decimal: false,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeader(title: '告警阈值', subtitle: '达到限额百分比时触发预警，突增按近 15 分钟对比 7 天基线'),
        GlassCard(
          key: const ValueKey<String>('budget-thresholds-card'),
          tier: GlassTier.inset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: _numberField(
                      key: const ValueKey<String>('budget-input-warn'),
                      controller: _warnPct,
                      label: '预警阈值 (%)',
                      hint: '80',
                      suffix: '%',
                      decimal: false,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _numberField(
                      key: const ValueKey<String>('budget-input-critical'),
                      controller: _criticalPct,
                      label: '严重阈值 (%)',
                      hint: '100',
                      suffix: '%',
                      decimal: false,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _numberField(
                key: const ValueKey<String>('budget-input-spike'),
                controller: _spikeMultiplier,
                label: '突增倍数（可选）',
                hint: '例如 3，留空关闭突增监测',
                suffix: '×',
              ),
              const SizedBox(height: 8),
              Text(
                '当近 15 分钟的 Token 速率超过过去 7 天同时段均值的该倍数时触发突增告警；留空则不检测。',
                style: context.texts.labelSmall?.copyWith(color: palette.onMuted, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionHeader(
          title: 'Webhook 通知',
          subtitle: '告警触发后按渠道推送（共 ${draft.webhooks.length} 个，冷却期内自动去重）',
          trailing: TextButton.icon(
            key: const ValueKey<String>('budget-add-webhook'),
            onPressed: _addWebhook,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('新增'),
          ),
        ),
        if (draft.webhooks.isEmpty)
          GlassCard(
            key: const ValueKey<String>('budget-webhooks-empty'),
            tier: GlassTier.inset,
            child: Text(
              '尚未配置 Webhook。添加渠道后，预算达到阈值或出现突增时会自动推送脱敏汇总（仅包含 Token、估算花费、阈值比例与 Top Harness/Model 名称）。',
              style: context.texts.bodySmall?.copyWith(color: palette.onMuted, height: 1.45),
            ),
          )
        else
          for (final webhook in draft.webhooks) _buildWebhookCard(context, webhook),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey<String>('budget-save-bottom'),
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size(44, 50), padding: const EdgeInsets.symmetric(vertical: 13)),
            icon: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.cloud_upload_rounded, size: 18),
            label: const Text('保存预算与预警配置'),
          ),
        ),
        if (alerts.isNotEmpty) ...<Widget>[
          const SizedBox(height: 20),
          const SectionHeader(title: '最近告警', subtitle: 'Webhook 发送历史（已脱敏）'),
          GlassCard(
            key: const ValueKey<String>('budget-alerts-card'),
            tier: GlassTier.inset,
            child: Column(
              children: <Widget>[
                for (final alert in alerts.take(5))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          alert.ok ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
                          size: 14,
                          color: alert.ok ? palette.success : palette.danger,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${alert.webhookId} · ${alert.alertKey} · ${alert.level}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.texts.labelSmall?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formatDateTimeFull(alert.sentAt),
                          style: context.mono.copyWith(fontSize: 10, color: palette.onMuted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Icon(Icons.info_outline_rounded, size: 13, color: palette.onMuted),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '保存后立即生效：服务端会在每次用量入库后评估预算与突增阈值，冷却期内不重复推送，并通过 SSE 实时刷新概览页与灵动岛。',
                style: context.texts.labelSmall?.copyWith(color: palette.onMuted, height: 1.4),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
