import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/model_overview.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/tabular_number.dart';

/// Top models ranking on the Overview page, appended after the trend/cache panels.
/// Watches the existing model overview provider; hides itself when unavailable
/// so it never adds an error state or an extra request.
class OverviewTopModelsCard extends ConsumerWidget {
  const OverviewTopModelsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final value = ref.watch(modelOverviewProvider);
    final result = value.value;
    if (result == null) return const SizedBox.shrink();
    final data = result.data;
    final sorted = List<ModelOverviewItem>.of(data.models)
      ..sort((a, b) {
        final byTokens = b.totalTokens.compareTo(a.totalTokens);
        return byTokens != 0 ? byTokens : a.canonicalModel.compareTo(b.canonicalModel);
      });
    final top = sorted.take(5).toList(growable: false);
    final overall = data.overall.totalTokens;
    final colors = palette.vendorColors;
    return GlassCard(
      key: const ValueKey<String>('overview-top-models-card'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '模型用量排行',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '按归一化模型 Token 总量 · ${rangeLabel(range)} · 点击查看详情',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${sorted.length} 个模型',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: palette.accent, height: 1.3),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (top.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text(
                  '当前时间范围内还没有模型调用记录',
                  style: TextStyle(fontSize: 12, color: palette.onMuted, height: 1.4),
                ),
              ),
            )
          else
            for (var i = 0; i < top.length; i++)
              Padding(
                padding: EdgeInsets.only(bottom: i == top.length - 1 ? 0 : 9),
                child: _TopModelRow(
                  index: i,
                  item: top[i],
                  overallTokens: overall,
                  color: colors.isEmpty ? palette.accent : colors[i % colors.length],
                  onTap: () => context.push('/models/${Uri.encodeComponent(top[i].canonicalModel)}'),
                ),
              ),
        ],
      ),
    );
  }
}

class _TopModelRow extends StatelessWidget {
  const _TopModelRow({required this.index, required this.item, required this.overallTokens, required this.color, required this.onTap});

  final int index;
  final ModelOverviewItem item;
  final int overallTokens;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final share = overallTokens > 0 ? item.totalTokens / overallTokens : item.tokenShare;
    return GestureDetector(
      key: ValueKey<String>('overview-top-model-${item.canonicalModel}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: context.isDark ? 0.18 : 0.14),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: color.withValues(alpha: 0.35), width: 0.8),
            ),
            child: Text(
              '${index + 1}',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color, height: 1.1),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.canonicalModel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.ink, height: 1.25),
                ),
                const SizedBox(height: 4),
                ShareBar(fraction: share, color: color, height: 4, semanticsLabel: '${item.canonicalModel} 占比'),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              FittedBox(
                fit: BoxFit.scaleDown,
                child: TabularNumber(
                  '${formatCompact(item.totalTokens)} tokens',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: palette.ink, height: 1.25),
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: TabularNumber(
                  '${formatPercent(share, decimals: 1)} · ${formatUsd(item.estimatedCostUsd)}',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.25),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
