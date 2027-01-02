import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/catalog.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../providers/data_providers.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/tabular_number.dart';
import 'whatif_model.dart';

/// Opens the What-If repricing simulator as a bottom sheet.
Future<void> showWhatIfSheet(BuildContext context, {String? initialModel}) {
  final barrier = Colors.black.withValues(alpha: 0.58);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: barrier,
    builder: (sheetContext) {
      final size = MediaQuery.sizeOf(sheetContext);
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * 0.92),
          child: _WhatIfSheetBody(initialModel: initialModel),
        ),
      );
    },
  );
}

String _trimRate(double value) {
  if (!value.isFinite) return '—';
  var text = value.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  text = text.replaceFirst(RegExp(r'\.$'), '');
  return text;
}

String _ratesSummary(ModelRates rates) =>
    '入 ${_trimRate(rates.inputPerMtok)} · 出 ${_trimRate(rates.outputPerMtok)} · 缓存读 ${_trimRate(rates.cacheReadPerMtok)} · 缓存写 ${_trimRate(rates.cacheWritePerMtok)} /M';

String _deltaPercentLabel(double? percent) {
  if (percent == null || !percent.isFinite) return '—';
  final sign = percent > 0 ? '+' : (percent < 0 ? '-' : '');
  return '$sign${percent.abs().toStringAsFixed(1)}%';
}

String _deltaUsdLabel(WhatIfSimulation simulation) {
  if (simulation.isSaving) return '预计节省 ${formatUsd(simulation.deltaUsd.abs())}';
  if (simulation.isIncrease) return '预计增支 ${formatUsd(simulation.deltaUsd)}';
  return '费用持平';
}

Color _deltaColor(WhatIfSimulation simulation, AppPalette palette) {
  if (simulation.isSaving) return palette.success;
  if (simulation.isIncrease) {
    final percent = simulation.deltaPercent ?? 0;
    return percent >= 50 ? palette.danger : palette.warning;
  }
  return palette.onMuted;
}

WhatIfOption? _defaultOption(List<WhatIfOption> options, String? initialModel) {
  if (options.isEmpty) return null;
  final target = initialModel?.trim().toLowerCase();
  if (target != null && target.isNotEmpty) {
    for (final option in options) {
      if (option.vendor == null && option.canonicalModel.toLowerCase() == target) return option;
    }
    for (final option in options) {
      if (option.canonicalModel.toLowerCase() == target) return option;
    }
  }
  return options.first;
}

class _WhatIfSheetBody extends ConsumerStatefulWidget {
  const _WhatIfSheetBody({this.initialModel});

  final String? initialModel;

  @override
  ConsumerState<_WhatIfSheetBody> createState() => _WhatIfSheetBodyState();
}

class _WhatIfSheetBodyState extends ConsumerState<_WhatIfSheetBody> {
  WhatIfOption? _selected;

  Future<void> _pickOption(List<WhatIfOption> options, WhatIfOption selected) async {
    final picked = await showModalBottomSheet<WhatIfOption>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.58),
      builder: (pickerContext) {
        final size = MediaQuery.sizeOf(pickerContext);
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: size.height * 0.78),
          child: _OptionPickerSheet(options: options, selected: selected),
        );
      },
    );
    if (picked != null && mounted) setState(() => _selected = picked);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final range = ref.watch(rangeProvider);
    final isToday = range == AppConstants.defaultRange;
    final AsyncValue<RepositoryResult<SummaryResponse>> summaryAsync =
        isToday ? ref.watch(todaySummaryProvider) : ref.watch(summaryRangeProvider(range));
    final catalogAsync = ref.watch(catalogProvider);
    final summaryResult = summaryAsync.value;
    final catalogResult = catalogAsync.value;
    final loading = (summaryResult == null && summaryAsync.isLoading) || (catalogResult == null && catalogAsync.isLoading);

    final panel = Color.alphaBlend(palette.accent.withValues(alpha: 0.04), Color.alphaBlend(palette.ink.withValues(alpha: 0.02), palette.surface));
    return Material(
      key: const ValueKey<String>('whatif-sheet'),
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          color: panel.withValues(alpha: 0.985),
          border: Border.all(color: palette.glassBorder, width: 1),
          boxShadow: <BoxShadow>[BoxShadow(color: palette.glassShadow, blurRadius: 30, offset: const Offset(0, -10))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Container(width: 38, height: 4, decoration: BoxDecoration(color: palette.hairline, borderRadius: BorderRadius.circular(2))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 10, 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: palette.accent.withValues(alpha: context.isDark ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(Icons.swap_horiz_rounded, size: 19, color: palette.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('费率换算模拟 · What-If', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: palette.ink, height: 1.2)),
                        const SizedBox(height: 2),
                        Text('当前周期分项 Token × Catalog 费率 · ${rangeLabel(range)}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3)),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('whatif-close'),
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(Icons.close_rounded, size: 20, color: palette.onMuted),
                  ),
                ],
              ),
            ),
            Flexible(child: _buildBody(context, summaryResult, catalogResult, loading, summaryAsync, catalogAsync, range)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    RepositoryResult<SummaryResponse>? summaryResult,
    RepositoryResult<CatalogConfig>? catalogResult,
    bool loading,
    AsyncValue<RepositoryResult<SummaryResponse>> summaryAsync,
    AsyncValue<RepositoryResult<CatalogConfig>> catalogAsync,
    String range,
  ) {
    final palette = context.palette;
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (summaryResult == null || catalogResult == null) {
      final message = summaryAsync.hasError ? '无法加载当前周期的用量汇总' : '无法加载 Catalog 定价表';
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_rounded, size: 30, color: palette.onMuted),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: palette.ink)),
            const SizedBox(height: 4),
            Text('模拟器需要已拉取的 Catalog 定价表与当前周期汇总数据', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: palette.onMuted, height: 1.4)),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () {
                ref.invalidate(catalogProvider);
                ref.invalidate(todaySummaryProvider);
                ref.invalidate(summaryRangeProvider);
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('重试'),
            ),
          ],
        ),
      );
    }
    final summary = summaryResult.data;
    final catalog = catalogResult.data;
    final options = buildWhatIfOptions(catalog);
    if (options.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
        child: Text('Catalog 中还没有可用的费率配置', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: palette.onMuted)),
      );
    }
    var selected = _selected;
    if (selected == null || !options.any((option) => option.id == selected!.id)) {
      selected = _defaultOption(options, widget.initialModel);
    }
    final option = selected!;
    final tokens = WhatIfTokens.fromAggregates(summary.totals);
    final simulation = simulateWhatIf(originalUsd: summary.totals.estimatedCostUsd, tokens: tokens, option: option);
    final alternatives = topWhatIfAlternatives(originalUsd: summary.totals.estimatedCostUsd, tokens: tokens, selected: option, options: options);
    final deltaColor = _deltaColor(simulation, palette);
    final stale = summaryResult.stale || catalogResult.stale;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (stale)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: <Widget>[
                  Icon(Icons.history_rounded, size: 13, color: palette.warning),
                  const SizedBox(width: 5),
                  Expanded(child: Text('当前显示离线快照数据', style: TextStyle(fontSize: 11, color: palette.onMuted))),
                ],
              ),
            ),
          GlassCard(
            key: const ValueKey<String>('whatif-original-card'),
            tier: GlassTier.inset,
            borderRadius: 16,
            padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('原等效费用', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.2)),
                          const SizedBox(height: 3),
                          TabularNumber(formatUsd(simulation.originalUsd), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.6, color: palette.ink, height: 1.15)),
                        ],
                      ),
                    ),
                    Text('${formatInt(summary.totals.eventCount)} 次调用 · ${formatCompact(summary.totals.totalTokens)} tokens', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.2)),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '输入 ${formatCompact(tokens.inputTokens)} · 输出 ${formatCompact(tokens.outputTokens)} · 缓存读 ${formatCompact(tokens.cacheReadTokens)} · 缓存写 ${formatCompact(tokens.cacheWriteTokens)}${tokens.unclassifiedTokens > 0 ? ' · 未分类 ${formatCompact(tokens.unclassifiedTokens)}' : ''}',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.35),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          GlassCard(
            key: const ValueKey<String>('whatif-option-card'),
            tier: GlassTier.inset,
            borderRadius: 16,
            padding: EdgeInsets.zero,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey<String>('whatif-option-picker'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => _pickOption(options, option),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 11, 8, 11),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text('参考模型 / 厂商费率', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.2)),
                            const SizedBox(height: 4),
                            Text(option.label, key: const ValueKey<String>('whatif-selected-label'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: palette.ink, height: 1.25)),
                            const SizedBox(height: 3),
                            Text(_ratesSummary(option.rates), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3)),
                            const SizedBox(height: 5),
                            Wrap(
                              spacing: 5,
                              runSpacing: 4,
                              children: <Widget>[
                                _MiniTag(label: option.isVendorOverride ? '厂商覆盖费率' : '模型默认费率', color: option.isVendorOverride ? palette.accentSecondary : palette.accent),
                                if (option.isVendorOverride && option.vendor != null) _MiniTag(label: option.vendor!, color: palette.accent),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.expand_more_rounded, size: 22, color: palette.onMuted),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          GlassCard(
            key: const ValueKey<String>('whatif-result-card'),
            tier: GlassTier.inset,
            borderRadius: 18,
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('原等效费用', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.2)),
                          const SizedBox(height: 3),
                          TabularNumber(formatUsd(simulation.originalUsd), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: palette.ink, height: 1.2)),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_rounded, size: 16, color: palette.onMuted),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: <Widget>[
                          Text('模拟等效费用', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.onMuted, height: 1.2)),
                          const SizedBox(height: 3),
                          TabularNumber(formatUsd(simulation.simulatedUsd), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: deltaColor, height: 1.2)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  decoration: BoxDecoration(
                    color: deltaColor.withValues(alpha: context.isDark ? 0.14 : 0.09),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: deltaColor.withValues(alpha: 0.30), width: 0.8),
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(simulation.isSaving ? Icons.trending_down_rounded : (simulation.isIncrease ? Icons.trending_up_rounded : Icons.trending_flat_rounded), size: 17, color: deltaColor),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          _deltaUsdLabel(simulation),
                          key: const ValueKey<String>('whatif-delta'),
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: deltaColor, height: 1.2),
                        ),
                      ),
                      TabularNumber(
                        _deltaPercentLabel(simulation.deltaPercent),
                        key: const ValueKey<String>('whatif-delta-percent'),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: deltaColor, height: 1.2),
                      ),
                    ],
                  ),
                ),
                if (simulation.deltaPercent == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('原等效费用为 0，无法计算变化百分比', style: TextStyle(fontSize: 10.5, color: palette.onMuted, height: 1.3)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Icon(Icons.auto_awesome_rounded, size: 14, color: palette.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text('最划算替代方案 Top 3', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: palette.ink, height: 1.2)),
              ),
              Text('同族优先 · 点击切换', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.2)),
            ],
          ),
          const SizedBox(height: 8),
          if (alternatives.isEmpty)
            GlassCard(
              tier: GlassTier.inset,
              borderRadius: 14,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
              child: Text('Catalog 中没有其他可选费率', style: TextStyle(fontSize: 12, color: palette.onMuted)),
            )
          else
            GlassCard(
              key: const ValueKey<String>('whatif-alternatives-card'),
              tier: GlassTier.inset,
              borderRadius: 16,
              padding: EdgeInsets.zero,
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < alternatives.length; i++) ...<Widget>[
                    if (i > 0) Divider(height: 1, thickness: 0.8, indent: 12, endIndent: 12, color: palette.hairline),
                    _AlternativeRow(
                      key: ValueKey<String>('whatif-alt-$i'),
                      index: i,
                      simulation: alternatives[i],
                      onTap: () => setState(() => _selected = alternatives[i].option),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(
            '模拟按当前周期全部分项 Token 与所选费率重算，未分类 Token 按输入价计；未包含时间分档、倍率与未定价事件差异，仅供费率对比参考。',
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.28), width: 0.7),
      ),
      child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color, height: 1.2)),
    );
  }
}

class _AlternativeRow extends StatelessWidget {
  const _AlternativeRow({super.key, required this.index, required this.simulation, required this.onTap});

  final int index;
  final WhatIfSimulation simulation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = _deltaColor(simulation, palette);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: context.isDark ? 0.16 : 0.10),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: TabularNumber('${index + 1}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: palette.accent, height: 1.1)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(simulation.option.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.ink, height: 1.2)),
                    const SizedBox(height: 2),
                    Text(_ratesSummary(simulation.option.rates), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.25)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  TabularNumber(formatUsd(simulation.simulatedUsd), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: palette.ink, height: 1.2)),
                  const SizedBox(height: 2),
                  Text(
                    '${_deltaUsdLabel(simulation)} · ${_deltaPercentLabel(simulation.deltaPercent)}',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color, height: 1.2),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionPickerSheet extends StatefulWidget {
  const _OptionPickerSheet({required this.options, required this.selected});

  final List<WhatIfOption> options;
  final WhatIfOption selected;

  @override
  State<_OptionPickerSheet> createState() => _OptionPickerSheetState();
}

class _OptionPickerSheetState extends State<_OptionPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final panel = Color.alphaBlend(palette.accent.withValues(alpha: 0.04), Color.alphaBlend(palette.ink.withValues(alpha: 0.02), palette.surface));
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty ? widget.options : widget.options.where((option) => option.label.toLowerCase().contains(query) || option.canonicalModel.toLowerCase().contains(query)).toList(growable: false);
    return Material(
      key: const ValueKey<String>('whatif-option-picker-sheet'),
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          color: panel.withValues(alpha: 0.985),
          border: Border.all(color: palette.glassBorder, width: 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Container(width: 38, height: 4, decoration: BoxDecoration(color: palette.hairline, borderRadius: BorderRadius.circular(2))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Row(
                children: <Widget>[
                  Expanded(child: Text('选择参考模型 / 厂商费率', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: palette.ink, height: 1.2))),
                  Text('${filtered.length} / ${widget.options.length}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.onMuted)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                key: const ValueKey<String>('whatif-option-search'),
                autofocus: false,
                style: TextStyle(fontSize: 13, color: palette.ink),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '搜索模型或厂商，如 Claude / DeepSeek / GPT',
                  hintStyle: TextStyle(fontSize: 12.5, color: palette.onMuted),
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: palette.onMuted),
                  filled: true,
                  fillColor: palette.insetFill,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: palette.hairline, width: 0.8)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: palette.hairline, width: 0.8)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: palette.accent, width: 1)),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 30),
                      child: Text('没有匹配的费率方案', style: TextStyle(fontSize: 12.5, color: palette.onMuted)),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                      itemCount: filtered.length,
                      separatorBuilder: (context, index) => Divider(height: 1, thickness: 0.6, indent: 10, endIndent: 10, color: palette.hairline.withValues(alpha: 0.7)),
                      itemBuilder: (context, index) {
                        final option = filtered[index];
                        final selected = option.id == widget.selected.id;
                        return Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: ValueKey<String>('whatif-option-${option.id}'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.of(context).pop(option),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              child: Row(
                                children: <Widget>[
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(option.label, style: TextStyle(fontSize: 13.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w700, color: selected ? palette.accent : palette.ink, height: 1.2)),
                                        const SizedBox(height: 2),
                                        Text(_ratesSummary(option.rates), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.25)),
                                      ],
                                    ),
                                  ),
                                  if (selected) Icon(Icons.check_circle_rounded, size: 18, color: palette.accent),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
