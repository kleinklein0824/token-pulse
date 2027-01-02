import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/model_overview.dart';
import '../../data/repository.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/provider_badge.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/segmented_control.dart';
import '../../widgets/share_distribution_card.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';
import '../../widgets/theme_button.dart';
import 'whatif_sheet.dart';

/// Tab 3 — the same usage data in two exact perspectives:
/// * 按模型统一统计: every canonical model with its real per-vendor token split
///   from GET /matrix/model-overview;
/// * 按厂商统计: every vendor with its real per-model token split from
///   GET /matrix/vendor-overview.
/// Both endpoints are built from the same grouped rows, so every model vendor
/// split and vendor model split reconcile with the shared overall without the
/// old "harness vendor upper bound" attribution.
class ModelsPage extends ConsumerStatefulWidget {
  const ModelsPage({super.key});

  @override
  ConsumerState<ModelsPage> createState() => _ModelsPageState();
}

class _ModelsPageState extends ConsumerState<ModelsPage> {
  bool _byVendor = false;

  Future<void> _ignore(Future<Object?> future) async {
    try {
      await future;
    } catch (_) {
      // Surfaced through each AsyncValue / SnapshotView error state.
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(modelOverviewProvider);
    ref.invalidate(vendorOverviewProvider);
    await Future.wait<void>(<Future<void>>[
      _ignore(ref.read(modelOverviewProvider.future)),
      _ignore(ref.read(vendorOverviewProvider.future)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final modelAsync = ref.watch(modelOverviewProvider);
    final vendorAsync = ref.watch(vendorOverviewProvider);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          key: const ValueKey<String>('models-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 112),
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Models × Vendors', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.7, color: palette.ink, height: 1.1)),
                      const SizedBox(height: 3),
                      Text('按模型统一统计 · 按厂商拆分 · ${rangeLabel(range)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const ThemeButton(key: ValueKey<String>('theme-button-models')),
              ],
            ),
            const SizedBox(height: 10),
            const Align(alignment: Alignment.centerLeft, child: RangeSelector()),
            const SizedBox(height: 10),
            GlassSegmentedControl<bool>(
              key: const ValueKey<String>('models-perspective-toggle'),
              expanded: true,
              height: 36,
              segments: const <GlassSegment<bool>>[
                GlassSegment<bool>(value: false, label: '按模型统一统计'),
                GlassSegment<bool>(value: true, label: '按厂商统计'),
              ],
              selected: _byVendor,
              keyBuilder: (byVendor) => ValueKey<String>(byVendor ? 'models-view-vendor' : 'models-view-model'),
              onChanged: (byVendor) => setState(() => _byVendor = byVendor),
              semanticsLabel: '统计视角',
            ),
            const SizedBox(height: 10),
            GlassCard(
              key: const ValueKey<String>('models-whatif-entry'),
              tier: GlassTier.inset,
              borderRadius: 16,
              padding: EdgeInsets.zero,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => showWhatIfSheet(context, initialModel: _topModel(ref)),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: palette.accent.withValues(alpha: context.isDark ? 0.18 : 0.10),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(Icons.swap_horiz_rounded, size: 18, color: palette.accent),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text('费率换算模拟（What-If）', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2)),
                              const SizedBox(height: 2),
                              Text('把当前周期用量按其他模型 / 厂商费率重算，对比原等效费用与 Top 3 替代方案', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3)),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 20, color: palette.onMuted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (_byVendor) _buildVendorView(context, vendorAsync) else _buildModelView(context, modelAsync),
          ],
        ),
      ),
    );
  }

  String? _topModel(WidgetRef ref) {
    final result = ref.read(modelOverviewProvider).value;
    if (result == null) return null;
    final models = result.data.models;
    if (models.isEmpty) return null;
    final sorted = List<ModelOverviewItem>.of(models)..sort((a, b) => b.totalTokens.compareTo(a.totalTokens));
    return sorted.first.canonicalModel;
  }

  Widget _buildModelView(BuildContext context, AsyncValue<RepositoryResult<ModelOverviewResponse>> async) {
    final palette = context.palette;
    return SnapshotView<ModelOverviewResponse>(
      value: async,
      onRetry: _refresh,
      skeleton: const SkeletonList(count: 5, height: 76),
      builder: (context, result) {
        final data = result.data;
        final models = List<ModelOverviewItem>.of(data.models)..sort((a, b) {
            final byTokens = b.totalTokens.compareTo(a.totalTokens);
            if (byTokens != 0) return byTokens;
            return a.canonicalModel.compareTo(b.canonicalModel);
          });
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
            if (models.isNotEmpty) ...<Widget>[
              ShareDistributionCard(
                cardKey: 'models-share-card',
                title: '模型用量构成',
                subtitle: '按归一化模型 Token 占比',
                items: <ShareDistributionItem>[
                  for (var i = 0; i < models.length; i++)
                    ShareDistributionItem(
                      label: models[i].canonicalModel,
                      value: models[i].totalTokens,
                      color: palette.vendorColors[i % palette.vendorColors.length],
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            SectionHeader(
              title: '归一化模型',
              subtitle: '${models.length} 个 canonical_model · 汇总 ${formatCompact(data.overall.totalTokens)} tokens',
            ),
            if (models.isEmpty)
              const GlassCard(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: EmptyState(
                  title: '暂无模型数据',
                  message: '当前时间范围内没有可聚合的模型调用记录',
                  icon: Icons.hub_outlined,
                ),
              )
            else
              GlassCard(
                key: const ValueKey<String>('model-index-card'),
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    for (var i = 0; i < models.length; i++) ...<Widget>[
                      if (i > 0) Divider(height: 1, thickness: 0.8, indent: 14, endIndent: 14, color: palette.hairline),
                      _ModelOverviewRow(model: models[i]),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildVendorView(BuildContext context, AsyncValue<RepositoryResult<VendorOverviewResponse>> async) {
    final palette = context.palette;
    return SnapshotView<VendorOverviewResponse>(
      value: async,
      onRetry: _refresh,
      skeleton: const SkeletonList(count: 4, height: 140),
      builder: (context, result) {
        final data = result.data;
        final vendors = List<VendorOverviewItem>.of(data.vendors)..sort((a, b) {
            final byTokens = b.totalTokens.compareTo(a.totalTokens);
            if (byTokens != 0) return byTokens;
            return a.providerVendor.compareTo(b.providerVendor);
          });
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
            if (vendors.isNotEmpty) ...<Widget>[
              ShareDistributionCard(
                cardKey: 'vendors-share-card',
                title: '厂商用量构成',
                subtitle: '按厂商 Token 占比',
                items: <ShareDistributionItem>[
                  for (var i = 0; i < vendors.length; i++)
                    ShareDistributionItem(
                      label: vendors[i].providerVendor,
                      value: vendors[i].totalTokens,
                      color: palette.vendorColors[i % palette.vendorColors.length],
                    ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            SectionHeader(
              title: '厂商分布',
              subtitle: '${vendors.length} 家厂商 · 汇总 ${formatCompact(data.overall.totalTokens)} tokens',
            ),
            if (vendors.isEmpty)
              const GlassCard(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: EmptyState(
                  title: '暂无厂商数据',
                  message: '当前时间范围内没有可聚合的厂商调用记录',
                  icon: Icons.storefront_outlined,
                ),
              )
            else ...<Widget>[
              for (var i = 0; i < vendors.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _VendorOverviewCard(
                    vendor: vendors[i],
                    accentColor: palette.vendorColors[i % palette.vendorColors.length],
                  ),
                ),
              Row(
                children: <Widget>[
                  Icon(Icons.info_outline_rounded, size: 13, color: palette.onMuted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '按厂商逐项展示模型 Token；点击模型可查看该模型的跨厂商对比矩阵',
                      style: TextStyle(fontSize: 11, color: palette.onMuted, height: 1.3),
                    ),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ModelOverviewRow extends StatelessWidget {
  const _ModelOverviewRow({required this.model});

  final ModelOverviewItem model;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final vendors = List<ModelVendorBreakdown>.of(model.vendors)
      ..sort((a, b) {
        final byTokens = b.totalTokens.compareTo(a.totalTokens);
        if (byTokens != 0) return byTokens;
        return a.providerVendor.compareTo(b.providerVendor);
      });
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey<String>('model-card-${model.canonicalModel}'),
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.push('/models/${Uri.encodeComponent(model.canonicalModel)}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Text(model.canonicalModel, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: palette.ink, height: 1.2)),
                  ),
                  const SizedBox(width: 8),
                  TabularNumber(formatCompact(model.totalTokens), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: palette.ink, height: 1.15)),
                  Icon(Icons.chevron_right_rounded, size: 18, color: palette.onMuted),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        if (model.modelFamily != null && model.modelFamily!.isNotEmpty) InfoChip(label: model.modelFamily!, color: palette.accentSecondary, icon: Icons.category_rounded),
                        InfoChip(label: '${model.vendorCount} 家厂商', color: palette.accent, icon: Icons.storefront_rounded),
                        InfoChip(label: '${model.harnesses.length} 个 Harness', color: palette.chartSeries[1], icon: Icons.memory_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TabularNumber(formatUsd(model.estimatedCostUsd), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: palette.accent, height: 1.2)),
                ],
              ),
              if (vendors.isNotEmpty) ...<Widget>[
                const SizedBox(height: 9),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    for (final vendor in vendors)
                      _ModelVendorChip(
                        key: ValueKey<String>('model-vendor-${model.canonicalModel}-${vendor.providerVendor}'),
                        vendor: vendor,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelVendorChip extends StatelessWidget {
  const _ModelVendorChip({super.key, required this.vendor});

  final ModelVendorBreakdown vendor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = ProviderTypeBadge.colorFor(context, vendor.providerType);
    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.14 : 0.09),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          BrandLogo.vendor(vendor.providerVendor, size: 16),
          const SizedBox(width: 6),
          Flexible(child: Text(vendor.providerVendor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: palette.ink, height: 1.2))),
          const SizedBox(width: 5),
          Text(formatCompact(vendor.totalTokens), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: palette.accent, height: 1.2)),
          const SizedBox(width: 4),
          Text(formatPercent(vendor.tokenShare, decimals: 0), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.2)),
        ],
      ),
    );
  }
}

class _VendorOverviewCard extends StatelessWidget {
  const _VendorOverviewCard({required this.vendor, required this.accentColor});

  final VendorOverviewItem vendor;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final models = List<VendorModelBreakdown>.of(vendor.models)
      ..sort((a, b) {
        final byTokens = b.totalTokens.compareTo(a.totalTokens);
        if (byTokens != 0) return byTokens;
        return a.canonicalModel.compareTo(b.canonicalModel);
      });
    final typeColor = ProviderTypeBadge.colorFor(context, vendor.providerType);
    return GlassCard(
      key: ValueKey<String>('vendor-overview-card-${vendor.providerVendor}'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              BrandLogo.vendor(vendor.providerVendor, size: 30),
              const SizedBox(width: 9),
              Expanded(
                child: Text(vendor.providerVendor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: palette.ink, height: 1.2)),
              ),
              const SizedBox(width: 6),
              ProviderTypeBadge(type: vendor.providerType),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    InfoChip(label: '${formatPercent(vendor.tokenShare, decimals: 1)} 占比', color: accentColor, icon: Icons.pie_chart_rounded),
                    InfoChip(label: '${vendor.modelCount} 个模型', color: palette.chartSeries[1], icon: Icons.hub_rounded),
                    InfoChip(label: '${vendor.harnesses.length} 个 Harness', color: typeColor, icon: Icons.memory_rounded),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  TabularNumber(formatCompact(vendor.totalTokens), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: palette.ink, height: 1.15)),
                  const SizedBox(height: 2),
                  TabularNumber(formatUsd(vendor.estimatedCostUsd), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: palette.accent, height: 1.2)),
                ],
              ),
            ],
          ),
          if (models.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Divider(height: 1, thickness: 0.8, color: palette.hairline),
            const SizedBox(height: 2),
            for (var i = 0; i < models.length; i++) ...<Widget>[
              if (i > 0) Divider(height: 1, thickness: 0.5, color: palette.hairline.withValues(alpha: 0.6)),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: ValueKey<String>('vendor-model-${vendor.providerVendor}-${models[i].canonicalModel}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => context.push('/models/${Uri.encodeComponent(models[i].canonicalModel)}'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                    child: Row(
                      children: <Widget>[
                        Container(width: 5, height: 5, decoration: BoxDecoration(color: typeColor.withValues(alpha: 0.8), shape: BoxShape.circle)),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(models[i].canonicalModel, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: palette.ink, height: 1.2)),
                        ),
                        const SizedBox(width: 6),
                        TabularNumber(formatCompact(models[i].totalTokens), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: palette.ink, height: 1.2)),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 42,
                          child: Text(formatPercent(models[i].tokenShare, decimals: 1), textAlign: TextAlign.right, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.2)),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 16, color: palette.onMuted),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
