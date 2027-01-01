import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/model_vendors.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/charts/vendor_stack_chart.dart';
import '../../widgets/detail_header.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/provider_badge.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';

/// Detail page `/models/:canonicalModel`: cross-vendor comparison matrix from
/// `GET /matrix/model-vendors?canonical_model=...&range=...`.
class ModelVendorMatrixPage extends ConsumerWidget {
  const ModelVendorMatrixPage({super.key, required this.canonicalModel});

  final String canonicalModel;

  Future<void> _refresh(WidgetRef ref, ModelVendorsQuery query) async {
    ref.invalidate(modelVendorsProvider(query));
    try {
      await ref.read(modelVendorsProvider(query).future);
    } catch (_) {
      // Surfaced through the AsyncValue error state.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final query = ModelVendorsQuery(canonicalModel: canonicalModel, range: range);
    final async = ref.watch(modelVendorsProvider(query));
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () => _refresh(ref, query),
            child: ListView(
              key: const ValueKey<String>('vendor-matrix-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: <Widget>[
                DetailHeader(
                  title: canonicalModel,
                  subtitle: '跨厂商对比矩阵 · ${rangeLabel(range)}',
                  below: const RangeSelector(),
                  fallbackLocation: '/models',
                ),
                const SizedBox(height: 14),
                SnapshotView<ModelVendorsResponse>(
                  value: async,
                  onRetry: () => _refresh(ref, query),
                  skeleton: const SkeletonList(count: 3, height: 140),
                  builder: (context, result) {
                    final data = result.data;
                    final vendors = List<ModelVendorCell>.of(data.vendors)..sort((a, b) => b.totalTokens.compareTo(a.totalTokens));
                    double? lowestPriced;
                    for (final vendor in vendors) {
                      final cost = vendor.effectiveCostPerMtok;
                      if (cost == null) continue;
                      if (lowestPriced == null || cost < lowestPriced) lowestPriced = cost;
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
                        _OverallCard(data: data, vendorCount: vendors.length),
                        const SizedBox(height: 12),
                        if (vendors.isEmpty)
                          const GlassCard(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: EmptyState(
                              title: '暂无厂商数据',
                              message: '该模型在所选时间范围内没有可对比的厂商记录',
                              icon: Icons.storefront_outlined,
                            ),
                          )
                        else ...<Widget>[
                          _VendorShareRibbonCard(vendors: vendors),
                          const SizedBox(height: 18),
                          const SectionHeader(title: '按厂商 Token 构成', subtitle: '堆叠展示 输入 / 输出 / Cache 读 / Cache 写'),
                          GlassCard(
                            key: const ValueKey<String>('vendor-matrix-chart'),
                            child: VendorStackChart(vendors: vendors, height: 210),
                          ),
                          const SizedBox(height: 18),
                          SectionHeader(
                            title: '厂商对比',
                            subtitle: '${vendors.length} 家厂商 · Token 占比 / Cache 命中率 / 等效每百万 Token 成本',
                          ),
                          for (var i = 0; i < vendors.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _VendorComparisonCard(
                                vendor: vendors[i],
                                color: palette.vendorColors[i % palette.vendorColors.length],
                                lowestCost: lowestPriced != null && vendors[i].effectiveCostPerMtok == lowestPriced,
                              ),
                            ),
                          Row(
                            children: <Widget>[
                              Icon(Icons.info_outline_rounded, size: 13, color: palette.onMuted),
                              const SizedBox(width: 5),
                              Expanded(child: Text('等效每百万 Token 成本 = 估算花费 / 总 Token × 1,000,000；无已定价 Token 时显示 —', style: TextStyle(fontSize: 11, color: palette.onMuted, height: 1.3))),
                            ],
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VendorShareRibbonCard extends StatelessWidget {
  const _VendorShareRibbonCard({required this.vendors});

  final List<ModelVendorCell> vendors;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final segments = <ShareSegment>[
      for (var i = 0; i < vendors.length; i++)
        ShareSegment(
          label: vendors[i].providerVendor,
          value: vendors[i].totalTokens.toDouble(),
          color: palette.vendorColors[i % palette.vendorColors.length],
        ),
    ];
    return GlassCard(
      key: const ValueKey<String>('vendor-share-ribbon'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('厂商份额', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.1)),
          const SizedBox(height: 2),
          Text('按 Token 占比划分，颜色对应下方厂商卡片', style: TextStyle(fontSize: 10.5, color: palette.onMuted)),
          const SizedBox(height: 10),
          VendorShareRibbon(segments: segments, height: 12),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 7,
            children: <Widget>[
              for (var i = 0; i < vendors.length; i++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    BrandLogo.vendor(vendors[i].providerVendor, size: 16),
                    const SizedBox(width: 6),
                    Flexible(child: Text(vendors[i].providerVendor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.ink))),
                    const SizedBox(width: 4),
                    TabularNumber(formatPercent(vendors[i].tokenShare, decimals: 0), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: palette.onMuted)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OverallCard extends StatelessWidget {
  const _OverallCard({required this.data, required this.vendorCount});

  final ModelVendorsResponse data;
  final int vendorCount;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final overall = data.overall;
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: <Color>[
        Color.alphaBlend(palette.accent.withValues(alpha: isDark ? 0.22 : 0.11), palette.heroFill),
        Color.alphaBlend(palette.accentBright.withValues(alpha: isDark ? 0.06 : 0.04), palette.heroFill),
        palette.heroFill,
      ],
    );
    return GlassCard(
      key: const ValueKey<String>('vendor-overall-card'),
      tier: GlassTier.hero,
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      gradient: gradient,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              if (data.modelFamily != null && data.modelFamily!.isNotEmpty) InfoChip(label: data.modelFamily!, color: palette.accentSecondary, icon: Icons.category_rounded),
              InfoChip(label: '$vendorCount 家厂商', color: palette.accent, icon: Icons.storefront_rounded),
              InfoChip(label: '${formatInt(overall.eventCount)} 次调用', color: palette.chartSeries[1], icon: Icons.bolt_rounded),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('总 Token', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: TabularNumber(formatCompact(overall.totalTokens), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink, height: 1.15)),
                    ),
                    TabularNumber('${formatInt(overall.totalTokens)} tokens', style: TextStyle(fontSize: 10, color: palette.onMuted)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('估算花费', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: TabularNumber(formatUsd(overall.estimatedCostUsd), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: palette.accent, letterSpacing: -0.6, height: 1.15)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Cache 命中', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: TabularNumber(formatPercent(overall.cacheHitRate), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink, height: 1.15)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VendorComparisonCard extends StatelessWidget {
  const _VendorComparisonCard({required this.vendor, required this.color, required this.lowestCost});

  final ModelVendorCell vendor;
  final Color color;
  final bool lowestCost;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final share = vendor.tokenShare.clamp(0.0, 1.0);
    return GlassCard(
      key: ValueKey<String>('vendor-card-${vendor.providerVendor}'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(width: 4, height: 30, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 9),
              BrandLogo.vendor(vendor.providerVendor, size: 34),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(vendor.providerVendor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: palette.ink, height: 1.2)),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        ProviderTypeBadge(type: vendor.providerType),
                        if (lowestCost) ...<Widget>[
                          const SizedBox(width: 6),
                          InfoChip(label: '等效成本最低', color: palette.success, icon: Icons.verified_rounded),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TabularNumber(formatPercent(vendor.tokenShare), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink, height: 1.1)),
            ],
          ),
          const SizedBox(height: 10),
          ShareBar(fraction: share, color: color, height: 6, semanticsLabel: '${vendor.providerVendor} Token 占比 ${formatPercent(vendor.tokenShare)}'),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: _Metric(label: 'Token', value: formatCompact(vendor.totalTokens), hint: formatInt(vendor.totalTokens))),
              const SizedBox(width: 8),
              Expanded(child: _Metric(label: '估算成本', value: formatUsd(vendor.estimatedCostUsd))),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _Metric(label: 'Cache 命中率', value: formatPercent(vendor.cacheHitRate, decimals: 1)),
                    const SizedBox(height: 5),
                    ShareBar(fraction: vendor.cacheHitRate?.clamp(0.0, 1.0) ?? 0.0, color: palette.chartSeries[2], height: 4, semanticsLabel: 'Cache 命中率 ${formatPercent(vendor.cacheHitRate, decimals: 1)}'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: context.isDark ? 0.10 : 0.06),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: palette.accent.withValues(alpha: 0.20), width: 0.8),
            ),
            child: Row(
              children: <Widget>[
                Icon(Icons.speed_rounded, size: 15, color: palette.accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('等效每百万 Token 成本', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.2)),
                      const SizedBox(height: 2),
                      TabularNumber(
                        formatRatePerMtok(vendor.effectiveCostPerMtok),
                        key: ValueKey<String>('vendor-effective-cost-${vendor.providerVendor}'),
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: palette.accent, height: 1.15),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text('调用事件', style: TextStyle(fontSize: 10.5, color: palette.onMuted, height: 1.2)),
                    const SizedBox(height: 2),
                    TabularNumber('${formatInt(vendor.eventCount)} 次', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.ink, height: 1.15)),
                  ],
                ),
              ],
            ),
          ),
          if (vendor.harnesses.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(padding: const EdgeInsets.only(top: 4), child: Text('来源 Harness', style: TextStyle(fontSize: 11, color: palette.onMuted))),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final harness in vendor.harnesses) InfoChip(label: harnessDisplayName(harness), color: palette.accentSecondary, icon: Icons.memory_rounded),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.hint});

  final String label;
  final String value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.2)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: TabularNumber(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: palette.ink, height: 1.15)),
        ),
        if (hint != null) TabularNumber(hint!, style: TextStyle(fontSize: 9.5, color: palette.onMuted, height: 1.3)),
      ],
    );
  }
}
