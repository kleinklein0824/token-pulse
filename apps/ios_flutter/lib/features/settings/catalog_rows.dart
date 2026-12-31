import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/catalog.dart';
import '../../../widgets/glass_card.dart';
import '../../../widgets/state_views.dart';
import '../../../widgets/tabular_number.dart';

/// Two decimals for ordinary rates (3 -> 3.00, 4.5 -> 4.50); keeps finer
/// precision (0.125) untouched. Shared by the rate summary and the dialog.
String formatRateValue(double value) {
  final fixed = value.toStringAsFixed(2);
  return double.parse(fixed) == value ? fixed : value.toString();
}

// Inset grouped rows for the Catalog editor. Each row is a pure StatelessWidget
// so rebuilds only touch the data that changed.
class CatalogAliasRow extends StatelessWidget {
  const CatalogAliasRow({super.key, required this.aliasKey, required this.alias, required this.onEdit, required this.onDelete});

  final String aliasKey;
  final NormalizationAlias alias;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      key: ValueKey<String>('alias-row-$aliasKey'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(aliasKey, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: palette.ink)),
                const SizedBox(height: 2),
                Text('→ ${alias.canonicalModel}${alias.modelFamily.isEmpty ? '' : ' · ${alias.modelFamily}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
              ],
            ),
          ),
          IconButton(
            key: ValueKey<String>('alias-edit-$aliasKey'),
            onPressed: onEdit,
            icon: Icon(Icons.edit_rounded, size: 18, color: palette.accent),
            tooltip: '编辑别名',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
          IconButton(
            key: ValueKey<String>('alias-delete-$aliasKey'),
            onPressed: onDelete,
            icon: Icon(Icons.delete_outline_rounded, size: 18, color: palette.danger),
            tooltip: '删除别名',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
        ],
      ),
    );
  }
}

class CatalogRuleRow extends StatelessWidget {
  const CatalogRuleRow({super.key, required this.rule});

  final NormalizationRule rule;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final enabled = rule.enabled ?? true;
    return Padding(
      key: ValueKey<String>('rule-row-${rule.id}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(rule.id.isEmpty ? '(无 id)' : rule.id, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.mono.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: palette.ink))),
              InfoChip(label: enabled ? '启用' : '停用', color: enabled ? palette.success : palette.muted, dense: true),
              const SizedBox(width: 6),
              InfoChip(label: '优先级 ${rule.priority}', color: palette.accentSecondary, dense: true),
            ],
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(color: palette.insetFill, borderRadius: BorderRadius.circular(8)),
            child: Text(rule.pattern, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.mono.copyWith(fontSize: 11, color: palette.accent)),
          ),
          const SizedBox(height: 4),
          Text('→ ${rule.canonicalModel}${rule.modelFamily.isEmpty ? '' : ' · ${rule.modelFamily}'}${rule.flags == null || rule.flags!.isEmpty ? '' : ' · flags: ${rule.flags}'}', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
          if (rule.notes != null && rule.notes!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(rule.notes!, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontStyle: FontStyle.italic)),
            ),
        ],
      ),
    );
  }
}

class CatalogPricingCard extends StatelessWidget {
  const CatalogPricingCard({
    super.key,
    required this.model,
    required this.pricing,
    required this.onEditDefault,
    required this.onDeleteModel,
    required this.onAddVendor,
    required this.onEditVendor,
    required this.onDeleteVendor,
  });

  final String model;
  final ModelPricing pricing;
  final VoidCallback onEditDefault;
  final VoidCallback onDeleteModel;
  final VoidCallback onAddVendor;
  final ValueChanged<String> onEditVendor;
  final ValueChanged<String> onDeleteVendor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final vendorNames = pricing.vendors.keys.toList()..sort();
    return GlassCard(
      key: ValueKey<String>('pricing-card-$model'),
      tier: GlassTier.inset,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(model, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.texts.titleSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2))),
              IconButton(
                key: ValueKey<String>('pricing-edit-$model'),
                onPressed: onEditDefault,
                icon: Icon(Icons.edit_rounded, size: 18, color: palette.accent),
                tooltip: '编辑默认费率',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
              IconButton(
                key: ValueKey<String>('pricing-delete-$model'),
                onPressed: onDeleteModel,
                icon: Icon(Icons.delete_outline_rounded, size: 18, color: palette.danger),
                tooltip: '删除该模型定价',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
            ],
          ),
          Text('默认费率 · USD / 1M tokens', style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
          const SizedBox(height: 6),
          CatalogRatesSummary(rates: pricing.defaultRates),
          const SizedBox(height: 10),
          Divider(height: 1, color: palette.hairline),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(child: Text('厂商价格覆盖（${vendorNames.length}）', style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontWeight: FontWeight.w700))),
              TextButton.icon(
                key: ValueKey<String>('pricing-add-vendor-$model'),
                onPressed: onAddVendor,
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), minimumSize: const Size(0, 32), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                icon: const Icon(Icons.add_rounded, size: 15),
                label: const Text('添加厂商覆盖', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          if (vendorNames.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('暂无厂商覆盖，全部使用默认费率', style: context.texts.labelSmall?.copyWith(color: palette.onMuted)),
            ),
          for (final vendor in vendorNames)
            Padding(
              key: ValueKey<String>('vendor-override-$model-$vendor'),
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 8),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: context.isDark ? 0.10 : 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.accent.withValues(alpha: 0.16), width: 0.8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(child: Text(vendor, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.mono.copyWith(fontSize: 11.5, fontWeight: FontWeight.w700, color: palette.ink))),
                        IconButton(
                          key: ValueKey<String>('vendor-edit-$model-$vendor'),
                          onPressed: () => onEditVendor(vendor),
                          icon: Icon(Icons.edit_rounded, size: 16, color: palette.accent),
                          tooltip: '编辑厂商覆盖',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          padding: EdgeInsets.zero,
                        ),
                        IconButton(
                          key: ValueKey<String>('vendor-delete-$model-$vendor'),
                          onPressed: () => onDeleteVendor(vendor),
                          icon: Icon(Icons.delete_outline_rounded, size: 16, color: palette.danger),
                          tooltip: '删除厂商覆盖',
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          padding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                    CatalogRatesSummary(rates: pricing.vendors[vendor]!),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class CatalogRatesSummary extends StatelessWidget {
  const CatalogRatesSummary({super.key, required this.rates});

  final ModelRates rates;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Wrap(
      spacing: 8,
      runSpacing: 5,
      children: <Widget>[
        _RatePill(label: '输入', value: formatRateValue(rates.inputPerMtok), color: palette.chartSeries[0]),
        _RatePill(label: '输出', value: formatRateValue(rates.outputPerMtok), color: palette.chartSeries[1]),
        _RatePill(label: 'Cache 读', value: formatRateValue(rates.cacheReadPerMtok), color: palette.chartSeries[2]),
        _RatePill(label: 'Cache 写', value: formatRateValue(rates.cacheWritePerMtok), color: palette.chartSeries[3]),
      ],
    );
  }
}

class _RatePill extends StatelessWidget {
  const _RatePill({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(width: 5, height: 5, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 4),
          Text('$label ', style: context.texts.labelSmall?.copyWith(color: palette.onMuted, fontSize: 9.5)),
          TabularNumber('\$$value', style: context.texts.labelSmall?.copyWith(fontWeight: FontWeight.w800, fontSize: 10)),
        ],
      ),
    );
  }
}
