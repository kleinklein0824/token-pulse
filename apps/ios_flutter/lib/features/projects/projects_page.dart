import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/projects.dart';
import '../../data/repository.dart';
import '../../providers/data_providers.dart';
import '../../providers/project_alias_provider.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/range_selector.dart';
import '../../widgets/section_header.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/snapshot_view.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';
import 'project_alias_dialog.dart';

/// Full anonymized project efficiency ranking (up to 20 projects).
class ProjectsPage extends ConsumerWidget {
  const ProjectsPage({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(projectsProvider);
    try {
      await ref.read(projectsProvider.future);
    } catch (_) {
      // Surfaced through the AsyncValue error state.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final async = ref.watch(projectsProvider);
    final range = ref.watch(rangeProvider);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () => _refresh(ref),
            child: ListView(
              key: const ValueKey<String>('projects-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    IconButton(
                      key: const ValueKey<String>('projects-back'),
                      tooltip: '返回',
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/harnesses');
                        }
                      },
                      icon: Icon(Icons.arrow_back_rounded, size: 22, color: palette.ink),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('项目效率排行', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink, height: 1.15)),
                          const SizedBox(height: 2),
                          Text('匿名项目哈希聚合 · 仅存本机别名 · ${rangeLabel(range)}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Align(alignment: Alignment.centerLeft, child: RangeSelector()),
                const SizedBox(height: 14),
                SnapshotView<ProjectOverviewResponse>(
                  value: async,
                  onRetry: () => _refresh(ref),
                  skeleton: const SkeletonList(count: 4, height: 120),
                  builder: (context, result) => _ProjectsBody(result: result),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProjectsBody extends ConsumerWidget {
  const _ProjectsBody({required this.result});

  final RepositoryResult<ProjectOverviewResponse> result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final data = result.data;
    final aliases = ref.watch(projectAliasesProvider);
    final projects = List<ProjectUsageItem>.of(data.projects)
      ..sort((a, b) {
        final byTokens = b.totalTokens.compareTo(a.totalTokens);
        return byTokens != 0 ? byTokens : a.projectHash.compareTo(b.projectHash);
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (result.stale) OfflineBanner(lastSyncedAt: result.fetchedAt),
        GlassCard(
          key: const ValueKey<String>('projects-overall-card'),
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: _Stat(label: '总 Token', value: formatCompact(data.overall.totalTokens), hint: '${formatInt(data.overall.totalTokens)} tokens')),
              Expanded(child: _Stat(label: '估算花费', value: formatUsd(data.overall.estimatedCostUsd), accent: true)),
              Expanded(child: _Stat(label: '项目数', value: '${data.totalProjects}')),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionHeader(
          title: '项目排行',
          subtitle: '${projects.length} 个项目 · 按总 Token 降序 · 点击行设置本机备注',
        ),
        if (projects.isEmpty)
          const GlassCard(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: EmptyState(
              title: '暂无项目数据',
              message: '当前时间范围内没有可聚合的项目调用记录',
              icon: Icons.folder_open_rounded,
            ),
          )
        else
          GlassCard(
            key: const ValueKey<String>('projects-list-card'),
            padding: EdgeInsets.zero,
            child: Column(
              children: <Widget>[
                for (var i = 0; i < projects.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, thickness: 0.8, indent: 14, endIndent: 14, color: palette.hairline),
                  _ProjectDetailRow(
                    rank: i + 1,
                    item: projects[i],
                    alias: aliases[projects[i].projectHash],
                    onTap: () => showProjectAliasDialog(context, project: projects[i]),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(Icons.lock_outline_rounded, size: 13, color: palette.onMuted),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '项目仅以加盐 project_hash 的匿名短标签展示，不包含路径、会话明细或设备信息。备注别名仅保存在本机 SharedPreferences，永不上报服务器。',
                style: TextStyle(fontSize: 11, color: palette.onMuted, height: 1.4),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.hint, this.accent = false});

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

class _ProjectDetailRow extends StatelessWidget {
  const _ProjectDetailRow({required this.rank, required this.item, required this.alias, required this.onTap});

  final int rank;
  final ProjectUsageItem item;
  final String? alias;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final hasAlias = alias != null && alias!.trim().isNotEmpty;
    final display = hasAlias ? alias!.trim() : item.anonymousLabel;
    final share = item.tokenShare.clamp(0.0, 1.0);
    final harness = item.primaryHarness.isEmpty ? '未知 Harness' : harnessDisplayName(item.primaryHarness);
    final model = item.primaryModel.isEmpty ? '未知模型' : item.primaryModel;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: ValueKey<String>('project-detail-row-${item.projectHash}'),
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: rank == 1 ? palette.accent : palette.accent.withValues(alpha: context.isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: TabularNumber('$rank', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: rank == 1 ? palette.onAccent : palette.accent, height: 1.1)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(display, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2)),
                        ),
                        if (hasAlias) ...<Widget>[
                          const SizedBox(width: 6),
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
                  ),
                  const SizedBox(width: 8),
                  TabularNumber(formatCompact(item.totalTokens), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: palette.ink, height: 1.15)),
                  Icon(Icons.edit_outlined, size: 15, color: palette.onMuted),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '$harness · $model${item.primaryVendor.isEmpty ? '' : ' · ${item.primaryVendor}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.25),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TabularNumber(formatUsd(item.estimatedCostUsd), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: palette.accent, height: 1.2)),
                ],
              ),
              const SizedBox(height: 7),
              ShareBar(fraction: share, color: palette.accent, height: 4, semanticsLabel: '$display Token 占比 ${formatPercent(item.tokenShare)}'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  InfoChip(label: '${formatPercent(item.tokenShare, decimals: 1)} 占比', color: palette.accent, icon: Icons.pie_chart_rounded),
                  InfoChip(label: 'Cache 命中 ${formatPercent(item.cacheHitRate)}', color: palette.chartSeries[2], icon: Icons.cached_rounded),
                  InfoChip(label: '节省 ${formatUsd(item.cacheSavingsUsd)}', color: palette.success, icon: Icons.savings_outlined),
                  InfoChip(label: '${formatInt(item.eventCount)} 次调用', color: palette.chartSeries[1], icon: Icons.bolt_rounded),
                  InfoChip(label: '平均 ${formatCompact(item.avgTokensPerCall)} / 次', color: palette.accentSecondary, icon: Icons.functions_rounded),
                  InfoChip(label: '${formatInt(item.sessionCount)} 个会话', color: palette.chartSeries[0], icon: Icons.forum_outlined),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
