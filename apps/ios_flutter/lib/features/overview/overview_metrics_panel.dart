import 'package:flutter/material.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/common.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/tabular_number.dart';

/// Four-metric token panel: 总输入 / 总输出 / Cache 读取 / Cache 写入.
/// Added as a standalone panel below the existing composition card so the
/// dashboard keeps its current visual language while showing the exact
/// breakdown and reconciliation against 总 Token.
class OverviewMetricQuartetCard extends StatelessWidget {
  const OverviewMetricQuartetCard({super.key, required this.totals});

  final Aggregates totals;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final total = totals.totalTokens;
    final specs = <_MetricSpec>[
      _MetricSpec(
        id: 'input',
        label: '总输入 Tokens',
        value: totals.inputTokens,
        color: palette.chartSeries[0],
        definition: '按未命中缓存的输入 Token 统计（input_tokens），不包含 Cache 读取与 Cache 写入，避免重复计算。\n\n总 Token = 总输入 + 总输出 + Cache 读取 + Cache 写入（未分类事件以 total 为准，可能在下方出现差额）。\n\n提示侧 Token = 总输入 + Cache 读取 + Cache 写入，是 Cache 命中率的分母。',
      ),
      _MetricSpec(
        id: 'output',
        label: '总输出 Tokens',
        value: totals.outputTokens,
        color: palette.chartSeries[1],
        definition: '输出 Token（output_tokens）包含推理 Token（reasoning_tokens）。\n\n输出不计入输入，也不与 Cache 读取 / 写入重复。',
      ),
      _MetricSpec(
        id: 'cacheRead',
        label: 'Cache 读取 Tokens',
        value: totals.cacheReadTokens,
        color: palette.chartSeries[2],
        definition: '从提示缓存读取的 Token（cache_read_tokens），通常按缓存读取价计费。\n\nCache 命中率 = Cache 读取 ÷ 提示侧 Token（总输入 + Cache 读取 + Cache 写入）。',
      ),
      _MetricSpec(
        id: 'cacheWrite',
        label: 'Cache 写入 Tokens',
        value: totals.cacheWriteTokens,
        color: palette.chartSeries[3],
        definition: '写入提示缓存的 Token（cache_write_tokens），按缓存写入价计费。\n\n部分厂商不单独报告缓存写入，日志未提供时记为 0。',
      ),
    ];
    final fourSum = specs.fold<int>(0, (sum, spec) => sum + spec.value);
    final promptSide = totals.promptSideTokens;
    final difference = total - fourSum;
    return GlassCard(
      key: const ValueKey<String>('overview-metrics-quartet'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(width: 3, height: 14, decoration: BoxDecoration(color: palette.accent, borderRadius: BorderRadius.circular(2))),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  '用量四指标',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '总输入 / 总输出 / Cache 读取 / Cache 写入 · 点击卡片内 ⓘ 查看口径',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3),
          ),
          const SizedBox(height: 10),
          Table(
            columnWidths: const <int, TableColumnWidth>{0: FlexColumnWidth(), 1: FlexColumnWidth()},
            defaultVerticalAlignment: TableCellVerticalAlignment.top,
            children: <TableRow>[
              TableRow(
                children: <Widget>[
                  Padding(padding: const EdgeInsets.only(right: 4), child: _MetricTile(spec: specs[0], total: total, onInfo: () => _openDefinition(context, specs[0]))),
                  Padding(padding: const EdgeInsets.only(left: 4), child: _MetricTile(spec: specs[1], total: total, onInfo: () => _openDefinition(context, specs[1]))),
                ],
              ),
              TableRow(
                children: <Widget>[
                  Padding(padding: const EdgeInsets.only(top: 8, right: 4), child: _MetricTile(spec: specs[2], total: total, onInfo: () => _openDefinition(context, specs[2]))),
                  Padding(padding: const EdgeInsets.only(top: 8, left: 4), child: _MetricTile(spec: specs[3], total: total, onInfo: () => _openDefinition(context, specs[3]))),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            key: const ValueKey<String>('overview-metric-reconciliation'),
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
            decoration: BoxDecoration(
              color: palette.insetFill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.hairline, width: 0.8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _ReconcileRow(label: '四项合计', value: formatInt(fourSum), emphasize: true),
                const SizedBox(height: 4),
                _ReconcileRow(label: '总 Token（含未分类）', value: formatInt(total)),
                const SizedBox(height: 5),
                if (difference == 0)
                  Text(
                    '四项合计与总 Token 一致',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: palette.success, height: 1.25),
                  )
                else
                  Text(
                    difference > 0
                        ? '差额 ${formatInt(difference)} tokens（未分类 / 未细分部分）'
                        : '四项合计高于总 Token ${formatInt(-difference)} tokens',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: palette.warning, height: 1.25),
                  ),
                const SizedBox(height: 4),
                Text(
                  '提示侧（输入含缓存读写）${formatInt(promptSide)} tokens',
                  key: const ValueKey<String>('overview-metric-prompt-side'),
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openDefinition(BuildContext context, _MetricSpec spec) {
    final palette = context.palette;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: ValueKey<String>('overview-metric-dialog-${spec.id}'),
        backgroundColor: palette.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: <Widget>[
            Container(width: 8, height: 8, decoration: BoxDecoration(color: spec.color, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                spec.label,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: palette.ink, height: 1.25),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Text(
            spec.definition,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: palette.inkSecondary, height: 1.45),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('overview-metric-info-close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}

class _MetricSpec {
  const _MetricSpec({required this.id, required this.label, required this.value, required this.color, required this.definition});

  final String id;
  final String label;
  final int value;
  final Color color;
  final String definition;
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.spec, required this.total, required this.onInfo});

  final _MetricSpec spec;
  final int total;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final share = total > 0 ? spec.value / total : 0.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 10),
      decoration: BoxDecoration(
        color: spec.color.withValues(alpha: isDark ? 0.10 : 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: spec.color.withValues(alpha: isDark ? 0.28 : 0.22), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(width: 7, height: 7, decoration: BoxDecoration(color: spec.color, borderRadius: BorderRadius.circular(2.5))),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  spec.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.ink, height: 1.2),
                ),
              ),
              Semantics(
                button: true,
                label: '查看${spec.label}口径',
                child: GestureDetector(
                  key: ValueKey<String>('overview-metric-info-${spec.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onInfo,
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(Icons.info_outline_rounded, size: 14, color: palette.onMuted),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: TabularNumber(
                    formatCompact(spec.value),
                    key: ValueKey<String>('overview-metric-${spec.id}'),
                    semanticsLabel: '${spec.label} ${formatInt(spec.value)} tokens',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink, height: 1.08),
                  ),
                ),
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: TabularNumber(
                    '${formatInt(spec.value)} tokens',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.25),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '占总量 ${total > 0 ? formatPercent(share, decimals: 1) : '—'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: spec.color, height: 1.2),
                ),
                const SizedBox(height: 6),
                ShareBar(fraction: share, color: spec.color, height: 4),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReconcileRow extends StatelessWidget {
  const _ReconcileRow({required this.label, required this.value, this.emphasize = false});

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500, color: emphasize ? palette.ink : palette.onMuted, height: 1.25),
          ),
        ),
        const SizedBox(width: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: TabularNumber(
            value,
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: emphasize ? palette.accent : palette.ink, height: 1.25),
          ),
        ),
        const SizedBox(width: 3),
        Text(' tokens', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.25)),
      ],
    );
  }
}
