import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';

/// Which usage card the island currently shows.
enum UsageIslandTab { day, month }

/// A dark, metallic 'dynamic island' style usage card that sits at the top of
/// the app shell. It shows today's usage (日卡) or this month's usage (月卡),
/// pops open automatically on launch, and can be collapsed into a slim pill.
///
/// Visual language (original implementation, inspired by the dynamic-island
/// receipt cards of Sharkode): a slowly rotating chrome-gradient rim, a radial
/// vignette inside the dark glass, a coloured glow and a one-shot diagonal
/// highlight sweep whenever the card expands, switches tab or receives fresh
/// numbers. No infinite animations are used, so reduced-motion and widget tests
/// stay deterministic.
class UsageIsland extends StatefulWidget {
  const UsageIsland({
    super.key,
    required this.daySummary,
    required this.monthSummary,
    required this.expanded,
    required this.tab,
    required this.monthRangeLabel,
    required this.todayLabel,
    required this.onTabChanged,
    required this.onExpandedChanged,
    required this.onRefresh,
    required this.onInteraction,
  });

  final AsyncValue<RepositoryResult<SummaryResponse>> daySummary;
  final AsyncValue<RepositoryResult<SummaryResponse>> monthSummary;
  final bool expanded;
  final UsageIslandTab tab;
  final String monthRangeLabel;
  final String todayLabel;
  final ValueChanged<UsageIslandTab> onTabChanged;
  final ValueChanged<bool> onExpandedChanged;
  final VoidCallback onRefresh;
  final VoidCallback onInteraction;

  @override
  State<UsageIsland> createState() => _UsageIslandState();
}

class _UsageIslandState extends State<UsageIsland> with TickerProviderStateMixin {
  late final AnimationController _sweep;

  @override
  void initState() {
    super.initState();
    _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));
    _sweep.forward();
  }

  @override
  void didUpdateWidget(covariant UsageIsland oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dayChanged = _tokenCount(oldWidget.daySummary) != _tokenCount(widget.daySummary);
    final monthChanged = _tokenCount(oldWidget.monthSummary) != _tokenCount(widget.monthSummary);
    if (oldWidget.expanded != widget.expanded ||
        oldWidget.tab != widget.tab ||
        dayChanged ||
        monthChanged) {
      _sweep.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  int? _tokenCount(AsyncValue<RepositoryResult<SummaryResponse>> value) => value.value?.data.totals.totalTokens;

  Color _tabColor(AppPalette palette, UsageIslandTab tab) {
    if (tab == UsageIslandTab.day) return palette.accentBright;
    final hsl = HSLColor.fromColor(palette.accentBright);
    final hue = (hsl.hue + 68) % 360;
    return hsl.withHue(hue).withSaturation(math.max(hsl.saturation, 0.68)).withLightness(0.68).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final activeAsync = widget.tab == UsageIslandTab.day ? widget.daySummary : widget.monthSummary;
    final color = _tabColor(palette, widget.tab);
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 320);
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: widget.expanded
          ? _buildExpanded(context, palette, activeAsync, color)
          : _buildCompact(context, palette, activeAsync, color),
    );
  }

  Widget _buildCompact(
    BuildContext context,
    AppPalette palette,
    AsyncValue<RepositoryResult<SummaryResponse>> activeAsync,
    Color color,
  ) {
    final totals = activeAsync.value?.data.totals;
    final label = widget.tab == UsageIslandTab.day ? '日卡 · 今日' : '月卡 · 本月';
    final value = totals == null ? '—' : formatCompact(totals.totalTokens);
    final cost = totals == null ? '' : formatUsd(totals.estimatedCostUsd);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Center(
        child: Semantics(
          button: true,
          label: '$label $value tokens $cost，轻点展开',
          child: GestureDetector(
            key: const ValueKey<String>('usage-island-compact'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              widget.onInteraction();
              widget.onExpandedChanged(true);
            },
            child: _IslandChrome(
              color: color,
              radius: 22,
              sweep: _sweep,
              sweepWidth: 48,
              padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
              height: 38,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _Orb(color: color, size: 7),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    maxLines: 1,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xE6FFFFFF), height: 1.1, letterSpacing: 0.2),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          children: <InlineSpan>[
                            TextSpan(
                              text: value,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -0.2, height: 1.1),
                            ),
                            if (cost.isNotEmpty)
                              TextSpan(
                                text: ' · $cost',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color, height: 1.1),
                              ),
                          ],
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.expand_more_rounded, size: 17, color: Color(0xB3FFFFFF)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpanded(
    BuildContext context,
    AppPalette palette,
    AsyncValue<RepositoryResult<SummaryResponse>> activeAsync,
    Color color,
  ) {
    final totals = activeAsync.value?.data.totals;
    final hasError = activeAsync.hasError && !activeAsync.hasValue;
    final loading = activeAsync.isLoading && !activeAsync.hasValue;
    final value = totals == null ? (loading ? '…' : '—') : formatCompact(totals.totalTokens);
    final cost = totals == null ? '—' : formatUsd(totals.estimatedCostUsd);
    final calls = totals == null ? '—' : formatInt(totals.eventCount);
    final cacheRate = totals == null ? '—' : formatPercent(totals.cacheHitRate);
    final output = totals == null ? '—' : formatCompact(totals.outputTokens);
    final dayColor = _tabColor(palette, UsageIslandTab.day);
    final monthColor = _tabColor(palette, UsageIslandTab.month);
    final footer = widget.tab == UsageIslandTab.day
        ? '${widget.todayLabel} · 今日实时累计'
        : '${widget.monthRangeLabel} · 本月累计（1 日至今）';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: _IslandChrome(
        key: const ValueKey<String>('usage-island-card'),
        color: color,
        radius: 26,
        sweep: _sweep,
        sweepWidth: 84,
        padding: const EdgeInsets.fromLTRB(15, 10, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                _Orb(color: color, size: 8),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    widget.tab == UsageIslandTab.day ? '用量日卡 · 今日' : '用量月卡 · 本月',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xD9FFFFFF), letterSpacing: 0.3, height: 1.2),
                  ),
                ),
                _IslandIconButton(
                  key: const ValueKey<String>('usage-island-refresh'),
                  icon: Icons.refresh_rounded,
                  tooltip: '刷新用量',
                  color: color,
                  onTap: () {
                    widget.onInteraction();
                    widget.onRefresh();
                  },
                ),
                const SizedBox(width: 4),
                _IslandIconButton(
                  key: const ValueKey<String>('usage-island-collapse'),
                  icon: Icons.expand_less_rounded,
                  tooltip: '收起用量卡片',
                  color: color,
                  onTap: () {
                    widget.onInteraction();
                    widget.onExpandedChanged(false);
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: _IslandTabButton(
                    key: const ValueKey<String>('usage-island-tab-day'),
                    label: '日卡',
                    caption: '今日',
                    selected: widget.tab == UsageIslandTab.day,
                    color: dayColor,
                    onTap: () {
                      widget.onInteraction();
                      widget.onTabChanged(UsageIslandTab.day);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _IslandTabButton(
                    key: const ValueKey<String>('usage-island-tab-month'),
                    label: '月卡',
                    caption: '本月',
                    selected: widget.tab == UsageIslandTab.month,
                    color: monthColor,
                    onTap: () {
                      widget.onInteraction();
                      widget.onTabChanged(UsageIslandTab.month);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        Text(
                          value,
                          key: const ValueKey<String>('usage-island-tokens'),
                          style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -1.0, height: 1.05),
                        ),
                        const SizedBox(width: 5),
                        const Text(
                          'tokens',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0x8CFFFFFF), height: 1.1),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      cost,
                      key: const ValueKey<String>('usage-island-cost'),
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color, height: 1.15, letterSpacing: -0.3),
                    ),
                    const SizedBox(height: 1),
                    const Text('估算花费', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w500, color: Color(0x8CFFFFFF), height: 1.1)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 9),
            Row(
              children: <Widget>[
                Expanded(child: _IslandStat(value: calls, label: '次调用', color: color)),
                const _IslandDivider(),
                Expanded(child: _IslandStat(value: cacheRate, label: '缓存命中', color: color)),
                const _IslandDivider(),
                Expanded(child: _IslandStat(value: output, label: '输出 Token', color: color)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Icon(hasError ? Icons.cloud_off_rounded : Icons.sync_rounded, size: 11, color: hasError ? palette.warning : const Color(0x73FFFFFF)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    hasError ? '数据暂不可用 · 点刷新重试' : footer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w500, color: hasError ? palette.warning : const Color(0x8CFFFFFF), height: 1.2),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Chrome-rimmed dark glass container with vignette and diagonal sweep.
class _IslandChrome extends StatelessWidget {
  const _IslandChrome({
    super.key,
    required this.color,
    required this.radius,
    required this.sweep,
    required this.sweepWidth,
    required this.padding,
    required this.child,
    this.height,
  });

  final Color color;
  final double radius;
  final Animation<double> sweep;
  final double sweepWidth;
  final EdgeInsets padding;
  final Widget child;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final border = BorderRadius.circular(radius);
    final inner = BorderRadius.circular(radius - 1.2);
    return AnimatedBuilder(
      animation: sweep,
      builder: (context, _) {
        final angle = reduceMotion ? 0.6 : 0.6 + sweep.value * 1.3;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: border,
            boxShadow: <BoxShadow>[
              BoxShadow(color: color.withValues(alpha: 0.34), blurRadius: 20, spreadRadius: -3, offset: const Offset(0, 7)),
              BoxShadow(color: Colors.black.withValues(alpha: 0.30), blurRadius: 16, offset: const Offset(0, 6)),
            ],
          ),
          child: Container(
            height: height,
            decoration: BoxDecoration(
              borderRadius: border,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                transform: GradientRotation(angle),
                colors: <Color>[
                  color.withValues(alpha: 0.72),
                  Colors.white.withValues(alpha: 0.94),
                  color.withValues(alpha: 0.55),
                  color,
                  Colors.white.withValues(alpha: 0.86),
                  color.withValues(alpha: 0.80),
                ],
                stops: const <double>[0.0, 0.18, 0.38, 0.58, 0.80, 1.0],
              ),
            ),
            padding: const EdgeInsets.all(1.2),
            child: ClipRRect(
              borderRadius: inner,
              child: Stack(
                children: <Widget>[
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[Color(0xFF101922), Color(0xFF060A0F), Color(0xFF0B1219)],
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(-0.55, -0.75),
                            radius: 1.35,
                            colors: <Color>[
                              Colors.black.withValues(alpha: 0.55),
                              Colors.black.withValues(alpha: 0.20),
                              Colors.transparent,
                            ],
                            stops: const <double>[0.0, 0.52, 1.0],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!reduceMotion)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final width = constraints.maxWidth;
                            final travel = width + sweepWidth * 2;
                            final left = sweep.value * travel - sweepWidth;
                            return Stack(
                              clipBehavior: Clip.none,
                              children: <Widget>[
                                Positioned(
                                  top: -40,
                                  bottom: -40,
                                  left: left,
                                  width: sweepWidth,
                                  child: Transform.rotate(
                                    angle: 0.34,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.centerLeft,
                                          end: Alignment.centerRight,
                                          colors: <Color>[
                                            Colors.transparent,
                                            color.withValues(alpha: 0.42),
                                            Colors.white.withValues(alpha: 0.62),
                                            color.withValues(alpha: 0.30),
                                            Colors.transparent,
                                          ],
                                          stops: const <double>[0.0, 0.35, 0.52, 0.68, 1.0],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  Padding(padding: padding, child: child),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Orb extends StatelessWidget {
  const _Orb({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        boxShadow: <BoxShadow>[BoxShadow(color: color.withValues(alpha: 0.9), blurRadius: 9, spreadRadius: 1)],
      ),
    );
  }
}

class _IslandIconButton extends StatelessWidget {
  const _IslandIconButton({super.key, required this.icon, required this.tooltip, required this.color, required this.onTap});

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.08),
            border: Border.all(color: color.withValues(alpha: 0.30), width: 0.8),
          ),
          child: Icon(icon, size: 16, color: const Color(0xD9FFFFFF)),
        ),
      ),
    );
  }
}

class _IslandTabButton extends StatelessWidget {
  const _IslandTabButton({super.key, required this.label, required this.caption, required this.selected, required this.color, required this.onTap});

  final String label;
  final String caption;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label $caption',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: selected ? color.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.05),
            border: Border.all(color: selected ? color.withValues(alpha: 0.85) : Colors.white.withValues(alpha: 0.10), width: selected ? 1.1 : 0.8),
            boxShadow: selected ? <BoxShadow>[BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 10, spreadRadius: -2)] : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: selected ? Colors.white : const Color(0xA6FFFFFF), height: 1.1),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    caption,
                    maxLines: 1,
                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: selected ? color : const Color(0x73FFFFFF), height: 1.1),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IslandStat extends StatelessWidget {
  const _IslandStat({required this.value, required this.label, required this.color});

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value, maxLines: 1, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white, height: 1.15, letterSpacing: -0.2)),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w500, color: color.withValues(alpha: 0.85), height: 1.1)),
        ),
      ],
    );
  }
}

class _IslandDivider extends StatelessWidget {
  const _IslandDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 0.8, height: 24, margin: const EdgeInsets.symmetric(horizontal: 6), color: Colors.white.withValues(alpha: 0.10));
  }
}