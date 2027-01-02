import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/projects.dart';
import '../../providers/data_providers.dart';
import '../../providers/project_alias_provider.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/tabular_number.dart';
import 'project_alias_dialog.dart';

/// Compact "高消耗项目 Top 5" glass card on the Harnesses page.
///
/// Shows anonymous project labels (`PRJ · a3f9c1`) or a local-only alias when
/// the user set one; aliases never leave SharedPreferences. Hides itself while
/// the project ranking is unavailable so it never adds an error state.
class ProjectRankingCard extends ConsumerWidget {
  const ProjectRankingCard({super.key, this.maxItems = 5});

  final int maxItems;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final aliases = ref.watch(projectAliasesProvider);
    final value = ref.watch(projectsProvider);
    final result = value.value;
    if (result == null) return const SizedBox.shrink();
    final data = result.data;
    final projects = List<ProjectUsageItem>.of(data.projects)
      ..sort((a, b) {
        final byTokens = b.totalTokens.compareTo(a.totalTokens);
        return byTokens != 0 ? byTokens : a.projectHash.compareTo(b.projectHash);
      });
    final top = projects.take(maxItems).toList(growable: false);
    final colors = palette.vendorColors;
    return GlassCard(
      key: const ValueKey<String>('project-ranking-card'),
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
                    Text('高消耗项目 Top $maxItems', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2)),
                    const SizedBox(height: 3),
                    Text('匿名项目哈希聚合 · 仅存本机别名 · ${rangeLabel(range)} · 点击设置备注', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (data.totalProjects > 0)
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    key: const ValueKey<String>('projects-view-all'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => context.push('/projects'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('查看全部', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: palette.accent, height: 1.3)),
                          Icon(Icons.chevron_right_rounded, size: 15, color: palette.accent),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (top.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text('当前时间范围内还没有项目调用记录', style: TextStyle(fontSize: 12, color: palette.onMuted, height: 1.4)),
              ),
            )
          else
            for (var i = 0; i < top.length; i++)
              Padding(
                padding: EdgeInsets.only(bottom: i == top.length - 1 ? 0 : 10),
                child: _ProjectRankRow(
                  index: i,
                  item: top[i],
                  alias: aliases[top[i].projectHash],
                  color: colors.isEmpty ? palette.accent : colors[i % colors.length],
                  onTap: () => showProjectAliasDialog(context, project: top[i]),
                ),
              ),
        ],
      ),
    );
  }
}

class _ProjectRankRow extends StatelessWidget {
  const _ProjectRankRow({required this.index, required this.item, required this.alias, required this.color, required this.onTap});

  final int index;
  final ProjectUsageItem item;
  final String? alias;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final share = item.tokenShare.clamp(0.0, 1.0);
    final hasAlias = alias != null && alias!.trim().isNotEmpty;
    final display = hasAlias ? alias!.trim() : item.anonymousLabel;
    return GestureDetector(
      key: ValueKey<String>('project-row-${item.projectHash}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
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
            child: Text('${index + 1}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color, height: 1.1)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(display, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: palette.ink, height: 1.25)),
                    ),
                    if (hasAlias) ...<Widget>[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: palette.accent.withValues(alpha: context.isDark ? 0.16 : 0.10),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: palette.accent.withValues(alpha: 0.26), width: 0.7),
                        ),
                        child: Text('本机备注', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: palette.accent, height: 1.15)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${item.primaryHarness.isEmpty ? '未知 Harness' : harnessDisplayName(item.primaryHarness)} · ${item.primaryModel.isEmpty ? '未知模型' : item.primaryModel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.25),
                ),
                const SizedBox(height: 4),
                ShareBar(fraction: share, color: color, height: 4, semanticsLabel: '$display 占比'),
                const SizedBox(height: 4),
                Text(
                  'Cache ${formatPercent(item.cacheHitRate)} · 节省 ${formatUsd(item.cacheSavingsUsd)} · ${formatInt(item.eventCount)} 次调用',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.25),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              FittedBox(
                fit: BoxFit.scaleDown,
                child: TabularNumber('${formatCompact(item.totalTokens)} tokens', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: palette.ink, height: 1.25)),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: TabularNumber('${formatPercent(share, decimals: 1)} · ${formatUsd(item.estimatedCostUsd)}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.25)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
