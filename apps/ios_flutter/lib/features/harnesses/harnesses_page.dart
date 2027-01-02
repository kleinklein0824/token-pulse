import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/harness_overview.dart';
import '../../data/models/model_vendors.dart';
import '../../data/repository.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/provider_badge.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/share_distribution_card.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';
import '../../widgets/theme_button.dart';
import '../projects/project_ranking_card.dart';

/// Tab 2 — harness consumption ranking for the selected global range.
class HarnessesPage extends ConsumerWidget {
  const HarnessesPage({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(harnessOverviewProvider);
    ref.invalidate(devicesProvider);
    ref.invalidate(projectsProvider);
    try {
      await ref.read(harnessOverviewProvider.future);
    } catch (_) {
      // Surfaced through the AsyncValue error state.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final async = ref.watch(harnessOverviewProvider);
    final range = ref.watch(rangeProvider);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () => _refresh(ref),
        child: ListView(
          key: const ValueKey<String>('harnesses-list'),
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
                      Text('Harnesses', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.7, color: palette.ink, height: 1.1)),
                      const SizedBox(height: 3),
                      Text('各 Harness 消耗排行 · ${rangeLabel(range)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const ThemeButton(key: ValueKey<String>('theme-button-harnesses')),
              ],
            ),
            const SizedBox(height: 10),
            const Align(alignment: Alignment.centerLeft, child: RangeSelector()),
            const SizedBox(height: 14),
            SnapshotView<HarnessOverviewResponse>(
              value: async,
              onRetry: () => _refresh(ref),
              skeleton: const SkeletonList(count: 4, height: 104),
              builder: (context, result) => _HarnessRanking(result: result),
            ),
            const SizedBox(height: 14),
            const ProjectRankingCard(),
          ],
        ),
      ),
    );
  }
}

class _HarnessRanking extends StatelessWidget {
  const _HarnessRanking({required this.result});

  final RepositoryResult<HarnessOverviewResponse> result;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final data = result.data;
    final items = List<HarnessOverviewItem>.of(data.harnesses)..sort((a, b) {
      final byTokens = b.totalTokens.compareTo(a.totalTokens);
      return byTokens != 0 ? byTokens : a.harnessId.compareTo(b.harnessId);
    });
    final overall = data.overall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
        GlassCard(
          key: const ValueKey<String>('harnesses-overall'),
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: _OverallStat(label: '总 Token', value: formatCompact(overall.totalTokens), hint: '${formatInt(overall.totalTokens)} tokens')),
              Expanded(child: _OverallStat(label: '估算花费', value: formatUsd(overall.estimatedCostUsd), accent: true)),
              Expanded(child: _OverallStat(label: '活跃 Harness', value: '${items.length}')),
            ],
          ),
        ),
        if (items.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          ShareDistributionCard(
            cardKey: 'harnesses-share-card',
            title: 'Harness 用量构成',
            subtitle: '按所选范围 Token 占比 · 展示前 ${items.length} 个',
            items: <ShareDistributionItem>[
              for (var i = 0; i < items.length; i++)
                ShareDistributionItem(
                  label: harnessDisplayName(items[i].harnessId),
                  value: items[i].totalTokens,
                  color: palette.vendorColors[i % palette.vendorColors.length],
                ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        const SectionHeader(title: '消耗排行', subtitle: '按 Token 总量降序 · 点击查看详情'),
        if (items.isEmpty)
          const GlassCard(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: EmptyState(
              title: '暂无 Harness 数据',
              message: '当前时间范围内还没有采集到任何调用记录',
              icon: Icons.memory_rounded,
            ),
          )
        else
          GlassCard(
            key: const ValueKey<String>('harness-ranking-card'),
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (var i = 0; i < items.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, thickness: 0.8, indent: 14, endIndent: 14, color: palette.hairline),
                  _HarnessRankRow(rank: i + 1, item: items[i]),
                ],
              ],
            ),
          ),
        if (items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: <Widget>[
                Icon(Icons.info_outline_rounded, size: 13, color: palette.onMuted),
                const SizedBox(width: 5),
                Expanded(child: Text('Token 占比 = 该 Harness 总量 / 所选范围整体总量', style: TextStyle(fontSize: 11, color: palette.onMuted, height: 1.3))),
              ],
            ),
          ),
      ],
    );
  }
}

class _OverallStat extends StatelessWidget {
  const _OverallStat({required this.label, required this.value, this.hint, this.accent = false});

  final String label;
  final String value;
  final String? hint;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: TabularNumber(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: accent ? palette.accent : palette.ink, height: 1.15)),
        ),
        if (hint != null) Text(hint!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: palette.onMuted, height: 1.3)),
      ],
    );
  }
}

class _HarnessRankRow extends StatelessWidget {
  const _HarnessRankRow({required this.rank, required this.item});

  final int rank;
  final HarnessOverviewItem item;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final name = harnessDisplayName(item.harnessId);
    final share = item.tokenShare.clamp(0.0, 1.0);
    final topModel = item.models.isEmpty ? null : (List<HarnessModelSummary>.of(item.models)..sort((a, b) => b.totalTokens.compareTo(a.totalTokens))).first;
    final topVendor = item.vendors.isEmpty ? null : (List<HarnessVendorSummary>.of(item.vendors)..sort((a, b) => b.totalTokens.compareTo(a.totalTokens))).first;
    final top = rank == 1;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey<String>('harness-rank-${item.harnessId}'),
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.push('/harnesses/${Uri.encodeComponent(item.harnessId)}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: top ? palette.accent : palette.accent.withValues(alpha: isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: TabularNumber(
                  '$rank',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: top ? palette.onAccent : palette.accent, height: 1.1),
                ),
              ),
              const SizedBox(width: 8),
              BrandLogo.harness(item.harnessId, size: 28),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2)),
                        ),
                        const SizedBox(width: 8),
                        TabularNumber(formatPercent(item.tokenShare), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: palette.accent, height: 1.2)),
                        Icon(Icons.chevron_right_rounded, size: 18, color: palette.onMuted),
                      ],
                    ),
                    const SizedBox(height: 7),
                    ShareBar(fraction: share, color: palette.accent, height: 5, semanticsLabel: '$name Token 占比 ${formatPercent(item.tokenShare)}'),
                    const SizedBox(height: 7),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: TabularNumber('${formatInt(item.totalTokens)} tokens · ${formatInt(item.eventCount)} 次调用', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.2)),
                        ),
                        const SizedBox(width: 8),
                        TabularNumber(formatUsd(item.estimatedCostUsd), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: palette.ink, height: 1.2)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        InfoChip(label: 'Cache 命中 ${formatPercent(item.cacheHitRate)}', color: palette.chartSeries[2], icon: Icons.cached_rounded),
                        if (topModel != null)
                          InfoChip(label: '${topModel.canonicalModel} ${formatCompact(topModel.totalTokens)}', color: palette.accent, icon: Icons.hub_rounded),
                        if (topVendor != null)
                          InfoChip(
                            label: '${topVendor.providerVendor} ${formatPercent(topVendor.tokenShare)}',
                            color: ProviderTypeBadge.colorFor(context, ProviderType.parse(topVendor.providerType)),
                            icon: Icons.storefront_rounded,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
