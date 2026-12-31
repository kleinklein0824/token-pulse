import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/harness_overview.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';
import '../../widgets/theme_button.dart';

/// Tab 3 — canonical models aggregated (deduplicated) from
/// `/matrix/harness-overview`. The backend exposes no models list endpoint, so
/// the list is derived from each harness's `models` array.
class ModelsPage extends ConsumerWidget {
  const ModelsPage({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(harnessOverviewProvider);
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
    final models = ref.watch(modelAggregatesProvider);
    final range = ref.watch(rangeProvider);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () => _refresh(ref),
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
                      Text('归一化模型 · 跨厂商对比 · ${rangeLabel(range)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const ThemeButton(key: ValueKey<String>('theme-button-models')),
              ],
            ),
            const SizedBox(height: 10),
            const Align(alignment: Alignment.centerLeft, child: RangeSelector()),
            const SizedBox(height: 14),
            SnapshotView<HarnessOverviewResponse>(
              value: async,
              onRetry: () => _refresh(ref),
              skeleton: const SkeletonList(count: 5, height: 76),
              builder: (context, result) {
                final data = result.data;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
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
                              _ModelIndexRow(model: models[i]),
                            ],
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ModelIndexRow extends StatelessWidget {
  const _ModelIndexRow({required this.model});

  final ModelAggregate model;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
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
                        InfoChip(label: '${model.harnessCount} 个 Harness', color: palette.chartSeries[1], icon: Icons.memory_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TabularNumber(formatUsd(model.estimatedCostUsd), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: palette.accent, height: 1.2)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
