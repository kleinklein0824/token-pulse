import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/api_exception.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/catalog.dart';
import '../../data/repository.dart';
import '../../providers/core_providers.dart';
import '../../providers/data_providers.dart';
import '../../widgets/detail_header.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/section_header.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import 'catalog_dialogs.dart';
import 'catalog_rows.dart';

/// Online editor for `GET/PUT /config/catalog`. Edits are kept in a local
/// draft; nothing is sent until the user confirms the save dialog. The PUT
/// body is strictly `{normalization, pricing}` and carries `If-Match`.
class CatalogEditorPage extends ConsumerStatefulWidget {
  const CatalogEditorPage({super.key});

  @override
  ConsumerState<CatalogEditorPage> createState() => _CatalogEditorPageState();
}

class _CatalogEditorPageState extends ConsumerState<CatalogEditorPage> {
  CatalogConfig? _draft;
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual<AsyncValue<RepositoryResult<CatalogConfig>>>(catalogProvider, (previous, next) {
      final data = next.value?.data;
      if (data != null && _draft == null) {
        setState(() => _draft = data);
      }
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating));
  }

  void _apply(CatalogConfig next) {
    setState(() {
      _draft = next;
      _dirty = true;
    });
  }

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('保存 Catalog 配置'),
        content: Text(
          '将以版本 v${draft.version} 提交 normalization 与 pricing 到云端（If-Match 乐观锁）。\n'
          '包含 ${draft.normalization.exact.length} 条 exact 别名、${draft.normalization.rules.length} 条规则、${draft.pricing.length} 个模型定价。',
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
      final saved = await ref.read(repositoryProvider).saveCatalog(
            request: CatalogUpdateRequest(normalization: draft.normalization, pricing: draft.pricing),
            expectedVersion: draft.version,
          );
      if (!mounted) return;
      setState(() {
        _draft = saved.data;
        _dirty = false;
      });
      ref.invalidate(catalogProvider);
      _showMessage('保存成功 · 当前版本 v${saved.data.version}');
    } on ApiException catch (error) {
      if (!mounted) return;
      if (error.isConflict) {
        // Stop the save spinner before the conflict dialog stays open.
        setState(() => _saving = false);
        await _handleConflict(error);
      } else {
        _showMessage('保存失败：${error.userMessage}');
      }
    } catch (error) {
      _showMessage('保存失败：$error');
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  Future<void> _handleConflict(ApiException error) async {
    final reload = await showDialog<bool>(
      context: context,
      builder: (context) {
        final palette = context.palette;
        return AlertDialog(
          title: const Text('版本冲突（409）'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: palette.warning.withValues(alpha: context.isDark ? 0.18 : 0.12), borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.sync_problem_rounded, size: 22, color: palette.warning),
              ),
              const SizedBox(height: 12),
              Text(
                '云端 Catalog 已被其他端修改，当前草稿基于旧版本 v${_draft?.version ?? '?'}。\n'
                '请重新加载最新版本后再编辑。${error.userMessage.isEmpty ? '' : '\n${error.userMessage}'}',
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(key: const ValueKey<String>('dialog-cancel'), onPressed: () => Navigator.of(context).pop(false), child: const Text('稍后再试')),
            FilledButton(key: const ValueKey<String>('dialog-reload'), onPressed: () => Navigator.of(context).pop(true), child: const Text('重新加载')),
          ],
        );
      },
    );
    if (reload != true || !mounted) return;
    setState(() {
      _draft = null;
      _dirty = false;
    });
    ref.invalidate(catalogProvider);
    try {
      await ref.read(catalogProvider.future);
    } catch (_) {
      // Surfaced through the AsyncValue error state.
    }
    _showMessage('已重新加载云端最新 Catalog');
  }

  // ---- exact aliases -----------------------------------------------------

  Future<void> _addAlias() async {
    final draft = _draft;
    if (draft == null) return;
    final result = await showDialog<AliasDialogResult>(context: context, builder: (context) => const CatalogAliasDialog());
    if (result == null || !mounted) return;
    final exact = Map<String, NormalizationAlias>.of(draft.normalization.exact)..[result.key] = result.alias;
    _apply(draft.copyWith(normalization: draft.normalization.copyWith(exact: exact)));
  }

  Future<void> _editAlias(String key) async {
    final draft = _draft;
    if (draft == null) return;
    final current = draft.normalization.exact[key];
    if (current == null) return;
    final result = await showDialog<AliasDialogResult>(context: context, builder: (context) => CatalogAliasDialog(initialKey: key, initial: current));
    if (result == null || !mounted) return;
    final exact = Map<String, NormalizationAlias>.of(draft.normalization.exact);
    if (result.key != key) exact.remove(key);
    exact[result.key] = result.alias;
    _apply(draft.copyWith(normalization: draft.normalization.copyWith(exact: exact)));
  }

  void _deleteAlias(String key) {
    final draft = _draft;
    if (draft == null) return;
    final exact = Map<String, NormalizationAlias>.of(draft.normalization.exact)..remove(key);
    _apply(draft.copyWith(normalization: draft.normalization.copyWith(exact: exact)));
  }

  // ---- pricing -----------------------------------------------------------

  Future<void> _addModelPricing() async {
    final draft = _draft;
    if (draft == null) return;
    final result = await showDialog<RatesDialogResult>(
      context: context,
      builder: (context) => const CatalogRatesDialog(
        title: '新增 canonical_model 定价',
        withName: true,
        nameLabel: 'canonical_model',
        nameHint: 'e.g. my-custom-model',
        nameKey: 'model-input-name',
      ),
    );
    if (result == null || !mounted) return;
    final name = result.name!;
    final pricing = Map<String, ModelPricing>.of(draft.pricing);
    final existing = pricing[name];
    pricing[name] = existing == null ? ModelPricing(defaultRates: result.rates) : existing.copyWith(defaultRates: result.rates);
    _apply(draft.copyWith(pricing: pricing));
  }

  Future<void> _editDefaultRates(String model) async {
    final draft = _draft;
    if (draft == null) return;
    final current = draft.pricing[model];
    if (current == null) return;
    final result = await showDialog<RatesDialogResult>(
      context: context,
      builder: (context) => CatalogRatesDialog(title: '编辑默认费率 · $model', initialRates: current.defaultRates),
    );
    if (result == null || !mounted) return;
    final pricing = Map<String, ModelPricing>.of(draft.pricing)..[model] = current.copyWith(defaultRates: result.rates);
    _apply(draft.copyWith(pricing: pricing));
  }

  void _deleteModelPricing(String model) {
    final draft = _draft;
    if (draft == null) return;
    final pricing = Map<String, ModelPricing>.of(draft.pricing)..remove(model);
    _apply(draft.copyWith(pricing: pricing));
  }

  Future<void> _addVendorOverride(String model) async {
    final draft = _draft;
    if (draft == null) return;
    final current = draft.pricing[model];
    if (current == null) return;
    final result = await showDialog<RatesDialogResult>(
      context: context,
      builder: (context) => const CatalogRatesDialog(
        title: '添加厂商价格覆盖',
        withName: true,
        nameLabel: 'provider_vendor',
        nameHint: 'e.g. my-relay',
        nameKey: 'vendor-input-name',
      ),
    );
    if (result == null || !mounted) return;
    final vendor = result.name!;
    final vendors = Map<String, ModelRates>.of(current.vendors)..[vendor] = result.rates;
    final pricing = Map<String, ModelPricing>.of(draft.pricing)..[model] = current.copyWith(vendors: vendors);
    _apply(draft.copyWith(pricing: pricing));
  }

  Future<void> _editVendorOverride(String model, String vendor) async {
    final draft = _draft;
    if (draft == null) return;
    final current = draft.pricing[model];
    final rates = current?.vendors[vendor];
    if (current == null || rates == null) return;
    final result = await showDialog<RatesDialogResult>(
      context: context,
      builder: (context) => CatalogRatesDialog(title: '编辑厂商覆盖 · $vendor', initialRates: rates),
    );
    if (result == null || !mounted) return;
    final vendors = Map<String, ModelRates>.of(current.vendors)..[vendor] = result.rates;
    final pricing = Map<String, ModelPricing>.of(draft.pricing)..[model] = current.copyWith(vendors: vendors);
    _apply(draft.copyWith(pricing: pricing));
  }

  void _deleteVendorOverride(String model, String vendor) {
    final draft = _draft;
    if (draft == null) return;
    final current = draft.pricing[model];
    if (current == null) return;
    final vendors = Map<String, ModelRates>.of(current.vendors)..remove(vendor);
    final pricing = Map<String, ModelPricing>.of(draft.pricing)..[model] = current.copyWith(vendors: vendors);
    _apply(draft.copyWith(pricing: pricing));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(catalogProvider);
    final draft = _draft ?? async.value?.data;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: draft == null
              ? ListView(
                  key: const ValueKey<String>('catalog-editor-loading'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                  children: <Widget>[
                    const DetailHeader(title: 'Catalog 配置', subtitle: '厂商别名与自定义模型单价', fallbackLocation: '/settings'),
                    const SizedBox(height: 14),
                    SnapshotView<CatalogConfig>(
                      value: async,
                      onRetry: () async {
                        ref.invalidate(catalogProvider);
                        try {
                          await ref.read(catalogProvider.future);
                        } catch (_) {
                          // Surfaced through the AsyncValue error state.
                        }
                      },
                      skeleton: const SkeletonList(count: 3, height: 120),
                      builder: (context, result) => const SizedBox.shrink(),
                    ),
                  ],
                )
              : _buildEditor(context, draft, async.value),
        ),
      ),
    );
  }

  Widget _buildEditor(BuildContext context, CatalogConfig draft, RepositoryResult<CatalogConfig>? result) {
    final palette = context.palette;
    final aliasKeys = draft.normalization.exact.keys.toList()..sort();
    final pricingKeys = draft.pricing.keys.toList()..sort();
    final updatedAt = formatDateTimeFull(parseIso(draft.updatedAt));
    final meta = '版本 v${draft.version} · 更新于 $updatedAt${_dirty ? ' · 有未保存修改' : ''}';
    return ListView(
      key: const ValueKey<String>('catalog-editor-list'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: <Widget>[
        DetailHeader(
          title: 'Catalog 配置',
          subtitle: '厂商别名与自定义模型单价',
          trailing: FilledButton(
            key: const ValueKey<String>('catalog-save'),
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size(44, 40), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            child: _saving
                ? SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary))
                : const Text('保存'),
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
                  style: context.mono.copyWith(fontSize: 11, height: 1.35, color: _dirty ? palette.warning : palette.inkSecondary, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (result != null && result.stale) ...<Widget>[
          OfflineBanner(lastSyncedAt: result.fetchedAt),
          const SizedBox(height: 10),
        ],
        if (_dirty) ...<Widget>[
          Container(
            key: const ValueKey<String>('catalog-dirty-banner'),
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
                Expanded(child: Text('有未保存的修改，点击右上角「保存」提交到云端', style: context.texts.labelSmall?.copyWith(color: palette.warning, fontWeight: FontWeight.w700))),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        SectionHeader(
          title: 'exact 别名',
          subtitle: '精确匹配原始模型名 → canonical_model（${aliasKeys.length} 条）',
          trailing: TextButton.icon(
            key: const ValueKey<String>('catalog-add-alias'),
            onPressed: _addAlias,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('新增'),
          ),
        ),
        if (aliasKeys.isEmpty)
          GlassCard(tier: GlassTier.inset, child: Text('暂无 exact 别名', style: context.texts.bodySmall?.copyWith(color: palette.onMuted)))
        else
          GlassCard(
            tier: GlassTier.inset,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < aliasKeys.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: palette.hairline),
                  CatalogAliasRow(
                    aliasKey: aliasKeys[i],
                    alias: draft.normalization.exact[aliasKeys[i]]!,
                    onEdit: () => _editAlias(aliasKeys[i]),
                    onDelete: () => _deleteAlias(aliasKeys[i]),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 20),
        SectionHeader(
          title: '归一化规则',
          subtitle: 'normalization.rules · 正则规则（只读展示，${draft.normalization.rules.length} 条）',
        ),
        if (draft.normalization.rules.isEmpty)
          GlassCard(tier: GlassTier.inset, child: Text('暂无归一化规则', style: context.texts.bodySmall?.copyWith(color: palette.onMuted)))
        else
          GlassCard(
            tier: GlassTier.inset,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              children: <Widget>[
                for (var i = 0; i < draft.normalization.rules.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: palette.hairline),
                  CatalogRuleRow(rule: draft.normalization.rules[i]),
                ],
              ],
            ),
          ),
        const SizedBox(height: 20),
        SectionHeader(
          title: '模型定价',
          subtitle: 'pricing · USD / 1M tokens（${pricingKeys.length} 个 canonical_model）',
          trailing: TextButton.icon(
            key: const ValueKey<String>('catalog-add-model'),
            onPressed: _addModelPricing,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('新增'),
          ),
        ),
        if (pricingKeys.isEmpty)
          GlassCard(tier: GlassTier.inset, child: Text('暂无模型定价', style: context.texts.bodySmall?.copyWith(color: palette.onMuted)))
        else
          for (final model in pricingKeys)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: CatalogPricingCard(
                model: model,
                pricing: draft.pricing[model]!,
                onEditDefault: () => _editDefaultRates(model),
                onDeleteModel: () => _deleteModelPricing(model),
                onAddVendor: () => _addVendorOverride(model),
                onEditVendor: (vendor) => _editVendorOverride(model, vendor),
                onDeleteVendor: (vendor) => _deleteVendorOverride(model, vendor),
              ),
            ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const ValueKey<String>('catalog-save-bottom'),
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size(44, 50), padding: const EdgeInsets.symmetric(vertical: 13)),
            icon: _saving
                ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.onPrimary))
                : const Icon(Icons.cloud_upload_rounded, size: 18),
            label: const Text('保存到云端'),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.info_outline_rounded, size: 13, color: palette.onMuted)),
            const SizedBox(width: 5),
            Expanded(child: Text('PUT /config/catalog 仅提交 {normalization, pricing}，并携带 If-Match 版本号；409 冲突时会提示重新加载最新版本。', style: context.texts.labelSmall?.copyWith(color: palette.onMuted, height: 1.4))),
          ],
        ),
      ],
    );
  }
}
