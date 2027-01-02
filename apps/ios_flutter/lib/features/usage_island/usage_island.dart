import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters/formatters.dart';
import '../../core/feedback/feedback_events.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liuli_style.dart';
import '../../data/models/harness_overview.dart';
import '../../data/models/model_overview.dart';
import '../../data/models/common.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../providers/core_providers.dart';
import '../../providers/data_providers.dart';
import '../../providers/liuli_provider.dart';
import '../../providers/feedback_provider.dart';
import '../../services/card_exporter.dart';
import '../../widgets/pulse_trace.dart';
import '../../widgets/rim_wave.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/tabular_number.dart';
import '../budget/budget_widgets.dart';

/// Which usage card the island currently shows.
enum UsageIslandTab { day, week, month }

/// Which export layout the usage card currently uses: the original clean
/// receipt (today / this month) or the poster summary (weekly / monthly).
enum UsageIslandPosterTemplate { receipt, summary }

/// A dark, metallic 'dynamic island' pill that sits at the top of the app shell
/// and acts as the trigger for the usage receipt. Tapping it opens the
/// [UsageIslandOverlay] — a full-screen, blurred, top-pinned modal card.
///
/// Visual language (original implementation, inspired by the dynamic-island
/// receipt cards of Sharkode): a chrome-gradient rim, a radial vignette inside
/// the dark glass, a coloured glow and a one-shot diagonal highlight sweep
/// whenever the compact pill receives fresh numbers. No infinite animations are
/// used, so reduced-motion and widget tests stay deterministic.
class UsageIsland extends StatefulWidget {
  const UsageIsland({
    super.key,
    required this.daySummary,
    required this.monthSummary,
    required this.weekSummary,
    required this.tab,
    required this.onOpen,
    required this.onInteraction,
  });

  final AsyncValue<RepositoryResult<SummaryResponse>> daySummary;
  final AsyncValue<RepositoryResult<SummaryResponse>> monthSummary;
  final AsyncValue<RepositoryResult<SummaryResponse>> weekSummary;
  final UsageIslandTab tab;
  final VoidCallback onOpen;
  final VoidCallback onInteraction;

  @override
  State<UsageIsland> createState() => _UsageIslandState();
}

class _UsageIslandState extends State<UsageIsland>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep;

  @override
  void initState() {
    super.initState();
    _sweep = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    );
    _sweep.forward();
  }

  @override
  void didUpdateWidget(covariant UsageIsland oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dayChanged =
        _tokenCount(oldWidget.daySummary) != _tokenCount(widget.daySummary);
    final monthChanged =
        _tokenCount(oldWidget.monthSummary) != _tokenCount(widget.monthSummary);
    final weekChanged =
        _tokenCount(oldWidget.weekSummary) != _tokenCount(widget.weekSummary);
    if (oldWidget.tab != widget.tab ||
        dayChanged ||
        weekChanged ||
        monthChanged) {
      _sweep.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  int? _tokenCount(AsyncValue<RepositoryResult<SummaryResponse>> value) =>
      value.value?.data.totals.totalTokens;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final activeAsync = switch (widget.tab) {
      UsageIslandTab.day => widget.daySummary,
      UsageIslandTab.week => widget.weekSummary,
      UsageIslandTab.month => widget.monthSummary,
    };
    final color = islandTabColor(palette, widget.tab);
    final totals = activeAsync.value?.data.totals;
    final label = switch (widget.tab) {
      UsageIslandTab.day => '日卡 · 今日',
      UsageIslandTab.week => '周卡 · 近 7 天',
      UsageIslandTab.month => '月卡 · 本月',
    };
    final value = totals == null ? '—' : formatCompact(totals.totalTokens);
    final cost = totals == null ? '' : formatUsd(totals.estimatedCostUsd);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Center(
        child: Semantics(
          button: true,
          label: '$label $value tokens $cost，轻点展开用量卡片',
          child: GestureDetector(
            key: const ValueKey<String>('usage-island-compact'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              widget.onInteraction();
              widget.onOpen();
            },
            child: Stack(
              children: <Widget>[
                _IslandChrome(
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
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xE6FFFFFF),
                          height: 1.1,
                          letterSpacing: 0.2,
                        ),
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
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: -0.2,
                                    height: 1.1,
                                  ),
                                ),
                                if (cost.isNotEmpty)
                                  TextSpan(
                                    text: ' · $cost',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: color,
                                      height: 1.1,
                                    ),
                                  ),
                              ],
                            ),
                            maxLines: 1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      const Icon(
                        Icons.expand_more_rounded,
                        size: 17,
                        color: Color(0xB3FFFFFF),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: ClipRRect(
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(22),
                    ),
                    child: BudgetCompactLine(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-screen, top-pinned modal receipt for today's (日卡) or this month's
/// (月卡) usage. The page behind it is blurred and dimmed; the card itself is
/// arranged vertically (header, two full-width tab rows, hero number, cost and
/// one metric per row) so narrow phones never squeeze numbers side by side.
///
/// When the overlay opens, [CenterRimWave] fires a one-shot light wave from
/// the centre of the screen out to the viewport border, where seven uneven
/// rim lights drift and breathe before settling into the static gradient rim.
class UsageIslandOverlay extends ConsumerStatefulWidget {
  const UsageIslandOverlay({
    super.key,
    required this.daySummary,
    required this.monthSummary,
    required this.weekSummary,
    required this.tab,
    required this.monthRangeLabel,
    required this.weekRangeLabel,
    required this.todayLabel,
    required this.onTabChanged,
    required this.onClose,
    required this.onRefresh,
    required this.onInteraction,
  });

  final AsyncValue<RepositoryResult<SummaryResponse>> daySummary;
  final AsyncValue<RepositoryResult<SummaryResponse>> monthSummary;
  final AsyncValue<RepositoryResult<SummaryResponse>> weekSummary;
  final UsageIslandTab tab;
  final String monthRangeLabel;
  final String weekRangeLabel;
  final String todayLabel;
  final ValueChanged<UsageIslandTab> onTabChanged;
  final VoidCallback onClose;
  final VoidCallback onRefresh;
  final VoidCallback onInteraction;

  @override
  ConsumerState<UsageIslandOverlay> createState() => _UsageIslandOverlayState();
}

class _UsageIslandOverlayState extends ConsumerState<UsageIslandOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _enter;
  late final AnimationController _wave;
  late final AnimationController _sweep;
  final GlobalKey _cardBoundaryKey = GlobalKey(
    debugLabel: 'usage-island-export',
  );
  bool _exporting = false;
  bool _snapshotMode = false;
  UsageIslandPosterTemplate _template = UsageIslandPosterTemplate.receipt;
  String? _exportNotice;
  Timer? _noticeTimer;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    )..forward();
    _wave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2300),
    )..forward();
    _sweep = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..forward();
  }

  @override
  void didUpdateWidget(covariant UsageIslandOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dayChanged =
        _tokenCount(oldWidget.daySummary) != _tokenCount(widget.daySummary);
    final monthChanged =
        _tokenCount(oldWidget.monthSummary) != _tokenCount(widget.monthSummary);
    final weekChanged =
        _tokenCount(oldWidget.weekSummary) != _tokenCount(widget.weekSummary);
    final tabChanged = oldWidget.tab != widget.tab;
    if (tabChanged || dayChanged || weekChanged || monthChanged) {
      _sweep.forward(from: 0);
    }
    if (tabChanged) {
      // Switching day/month re-fires the centre-to-rim wave so the new card
      // gets the same 'materialising' feedback as the automatic pop-up.
      _wave.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _enter.dispose();
    _wave.dispose();
    _sweep.dispose();
    super.dispose();
  }

  int? _tokenCount(AsyncValue<RepositoryResult<SummaryResponse>> value) =>
      value.value?.data.totals.totalTokens;

  void _showNotice(String message) {
    _noticeTimer?.cancel();
    if (!mounted) return;
    setState(() => _exportNotice = message);
    _noticeTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _exportNotice = null);
    });
  }

  String _cardFileName() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final String stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final String kind;
    if (_template == UsageIslandPosterTemplate.summary) {
      kind = widget.tab == UsageIslandTab.week ? 'poster-week' : 'poster-month';
    } else {
      kind = widget.tab == UsageIslandTab.day ? 'day' : 'month';
    }
    return 'tokenpulse-$kind-$stamp.png';
  }

  Future<void> _copyCardImage() async {
    if (_exporting) return;
    widget.onInteraction();
    setState(() => _exporting = true);
    try {
      await _enterSnapshotMode();
      final CardExporter exporter = ref.read(cardExporterProvider);
      final bytes = await exporter.capturePng(_cardBoundaryKey);
      final bool ok = await exporter.copyPng(bytes);
      _showNotice(ok ? '已复制卡片图片到剪贴板' : '当前环境无法复制图片，可改用下载 PNG');
      if (ok) {
        unawaited(
          ref
              .read(feedbackControllerProvider)
              .play(FeedbackEvent.exportSuccess),
        );
      }
    } catch (_) {
      _showNotice('导出图片失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _snapshotMode = false;
        });
      }
    }
  }

  /// Renders a clean receipt (no interactive controls) for one frame while
  /// the PNG is captured, then restores the interactive card.
  Future<void> _enterSnapshotMode() async {
    setState(() => _snapshotMode = true);
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> _downloadCardImage() async {
    if (_exporting) return;
    widget.onInteraction();
    setState(() => _exporting = true);
    try {
      await _enterSnapshotMode();
      final CardExporter exporter = ref.read(cardExporterProvider);
      final bytes = await exporter.capturePng(_cardBoundaryKey);
      final String? saved = await exporter.downloadPng(bytes, _cardFileName());
      _showNotice(saved == null ? '下载失败，请稍后重试' : '已保存卡片图片：$saved');
      if (saved != null) {
        unawaited(
          ref
              .read(feedbackControllerProvider)
              .play(FeedbackEvent.exportSuccess),
        );
      }
    } catch (_) {
      _showNotice('导出图片失败，请稍后重试');
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _snapshotMode = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final LiuliEffectStyle liuliStyle = ref.watch(liuliStyleProvider);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final activeAsync = switch (widget.tab) {
      UsageIslandTab.day => widget.daySummary,
      UsageIslandTab.week => widget.weekSummary,
      UsageIslandTab.month => widget.monthSummary,
    };
    final bool isSummary = _template == UsageIslandPosterTemplate.summary;
    final DateTime now = ref.watch(nowProvider)();
    final OverviewPeriodQuery periodQuery = widget.tab == UsageIslandTab.week
        ? const OverviewPeriodQuery(range: '7d')
        : OverviewPeriodQuery(
            range: 'custom',
            from: formatDate(DateTime(now.year, now.month, 1)),
            to: formatDate(now),
          );
    // Highlights and rankings are only requested while the summary poster
    // template is actually visible; the default receipt never watches them.
    final AsyncValue<RepositoryResult<HarnessOverviewResponse>>? harnessAsync =
        isSummary
        ? ref.watch(harnessOverviewForPeriodProvider(periodQuery))
        : null;
    final AsyncValue<RepositoryResult<ModelOverviewResponse>>? modelAsync =
        isSummary
        ? ref.watch(modelOverviewForPeriodProvider(periodQuery))
        : null;
    final color = islandTabColor(palette, widget.tab);
    final HSLColor hsl = HSLColor.fromColor(color);
    final Color cool = hsl
        .withHue((hsl.hue + 48) % 360)
        .withSaturation(math.max(hsl.saturation, 0.62))
        .withLightness(isDark ? 0.72 : 0.60)
        .toColor();
    final Color warm = hsl
        .withHue((hsl.hue - 44 + 360) % 360)
        .withSaturation(math.max(hsl.saturation, 0.60))
        .withLightness(isDark ? 0.78 : 0.62)
        .toColor();
    final Animation<double> enter = reduceMotion
        ? kAlwaysCompleteAnimation
        : _enter;
    // The overlay sits above the Scaffold, so give it its own transparent
    // Material ancestor: otherwise debug builds paint yellow text underlines
    // (text outside a Material) and ink feedback has no surface.
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        key: const ValueKey<String>('usage-island-overlay'),
        fit: StackFit.expand,
        children: <Widget>[
          GestureDetector(
            key: const ValueKey<String>('usage-island-barrier'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              widget.onInteraction();
              widget.onClose();
            },
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: AnimatedBuilder(
                animation: enter,
                builder: (context, _) => ColoredBox(
                  color: Colors.black.withValues(
                    alpha: (isDark ? 0.52 : 0.34) * enter.value,
                  ),
                ),
              ),
            ),
          ),
          if (!reduceMotion && liuliStyle.isEnabled)
            Positioned.fill(
              child: CenterRimWave(
                animation: _wave,
                color: color,
                secondaryColor: palette.accentSecondary,
                coolColor: cool,
                warmColor: warm,
                isDark: isDark,
                style: liuliStyle,
              ),
            ),
          SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 460,
                        maxHeight: math.max(120.0, constraints.maxHeight - 10),
                      ),
                      child: SingleChildScrollView(
                        key: const ValueKey<String>('usage-island-scroll'),
                        physics: const ClampingScrollPhysics(),
                        child: AnimatedBuilder(
                          animation: enter,
                          builder: (context, child) {
                            final t = Curves.easeOutCubic.transform(
                              enter.value,
                            );
                            return Opacity(
                              opacity: t,
                              child: Transform.translate(
                                offset: Offset(0, -26 * (1 - t)),
                                child: child,
                              ),
                            );
                          },
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {},
                            child: RepaintBoundary(
                              key: _cardBoundaryKey,
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: _buildCard(
                                  context,
                                  palette,
                                  activeAsync,
                                  color,
                                  reduceMotion,
                                  receipt: _snapshotMode,
                                  summaryPoster: isSummary,
                                  harnessAsync: harnessAsync,
                                  modelAsync: modelAsync,
                                  now: now,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_exportNotice != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 28,
              child: SafeArea(
                top: false,
                child: Center(
                  child: _ExportNotice(
                    key: const ValueKey<String>('usage-island-export-notice'),
                    text: _exportNotice!,
                    color: color,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCard(
    BuildContext context,
    AppPalette palette,
    AsyncValue<RepositoryResult<SummaryResponse>> activeAsync,
    Color color,
    bool reduceMotion, {
    bool receipt = false,
    bool summaryPoster = false,
    AsyncValue<RepositoryResult<HarnessOverviewResponse>>? harnessAsync,
    AsyncValue<RepositoryResult<ModelOverviewResponse>>? modelAsync,
    DateTime? now,
  }) {
    final totals = activeAsync.value?.data.totals;
    final hasError = activeAsync.hasError && !activeAsync.hasValue;
    final loading = activeAsync.isLoading && !activeAsync.hasValue;
    final value = totals == null
        ? (loading ? '…' : '—')
        : formatCompact(totals.totalTokens);
    final cost = totals == null ? '—' : formatUsd(totals.estimatedCostUsd);
    final calls = totals == null ? '—' : formatInt(totals.eventCount);
    final cacheRate = totals == null ? '—' : formatPercent(totals.cacheHitRate);
    final output = totals == null ? '—' : formatCompact(totals.outputTokens);
    final isDay = widget.tab == UsageIslandTab.day;
    final isWeek = widget.tab == UsageIslandTab.week;
    final dayColor = islandTabColor(palette, UsageIslandTab.day);
    final weekColor = islandTabColor(palette, UsageIslandTab.week);
    final monthColor = islandTabColor(palette, UsageIslandTab.month);
    final title = summaryPoster
        ? (isWeek ? '用量周报 · 近 7 天' : '用量月报 · 本月')
        : (isDay ? '用量日卡 · 今日' : (isWeek ? '用量周卡 · 近 7 天' : '用量月卡 · 本月'));
    final periodCaption = summaryPoster
        ? (isWeek ? '周报 · 近 7 天汇总' : '月报 · 本月汇总（1 日至今）')
        : (isDay ? '今日 · 实时累计' : (isWeek ? '近 7 天 · 周度汇总' : '本月 · 1 日至今'));
    final footer = isDay
        ? '${widget.todayLabel} · 今日实时累计'
        : (isWeek
              ? '${widget.weekRangeLabel} · 近 7 天累计'
              : '${widget.monthRangeLabel} · 本月累计（1 日至今）');
    return _IslandChrome(
      key: const ValueKey<String>('usage-island-card'),
      color: color,
      radius: 28,
      sweep: _sweep,
      sweepWidth: 96,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              _Orb(color: color, size: 8),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xE6FFFFFF),
                    letterSpacing: 0.3,
                    height: 1.2,
                  ),
                ),
              ),
              if (receipt)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'TOKEN PULSE',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: color.withValues(alpha: 0.82),
                        letterSpacing: 1.5,
                        height: 1.2,
                      ),
                    ),
                    if (!summaryPoster) ...<Widget>[
                      const SizedBox(width: 5),
                      _TokenPulseMark(
                        key: const ValueKey<String>('usage-island-logo'),
                        color: color,
                        size: 18,
                      ),
                    ],
                  ],
                )
              else ...[
                _IslandIconButton(
                  key: const ValueKey<String>('usage-island-copy'),
                  icon: Icons.copy_rounded,
                  tooltip: '复制卡片图片',
                  color: color,
                  onTap: _exporting ? null : _copyCardImage,
                ),
                const SizedBox(width: 6),
                _IslandIconButton(
                  key: const ValueKey<String>('usage-island-download'),
                  icon: Icons.download_rounded,
                  tooltip: '下载卡片 PNG',
                  color: color,
                  onTap: _exporting ? null : _downloadCardImage,
                ),
                const SizedBox(width: 6),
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
                const SizedBox(width: 6),
                _IslandIconButton(
                  key: const ValueKey<String>('usage-island-collapse'),
                  icon: Icons.close_rounded,
                  tooltip: '收起用量卡片',
                  color: color,
                  onTap: () {
                    widget.onInteraction();
                    widget.onClose();
                  },
                ),
              ],
            ],
          ),
          if (!receipt) ...[
            const SizedBox(height: 12),
            _TemplateSwitcher(
              template: _template,
              color: color,
              onChanged: (next) {
                if (_exporting) return;
                widget.onInteraction();
                setState(() => _template = next);
                if (next == UsageIslandPosterTemplate.summary &&
                    widget.tab == UsageIslandTab.day) {
                  widget.onTabChanged(UsageIslandTab.week);
                } else if (next == UsageIslandPosterTemplate.receipt &&
                    widget.tab == UsageIslandTab.week) {
                  widget.onTabChanged(UsageIslandTab.day);
                }
                _sweep.forward(from: 0);
              },
            ),
          ],
          if (receipt) ...[
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: color.withValues(alpha: 0.65),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  periodCaption,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: color.withValues(alpha: 0.92),
                    letterSpacing: 0.2,
                    height: 1.2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
          ] else if (!summaryPoster) ...[
            const SizedBox(height: 14),
            _IslandTabButton(
              key: const ValueKey<String>('usage-island-tab-day'),
              icon: Icons.today_rounded,
              label: '日卡',
              caption: '今日 · 实时累计',
              selected: isDay,
              color: dayColor,
              onTap: () {
                widget.onInteraction();
                widget.onTabChanged(UsageIslandTab.day);
              },
            ),
            const SizedBox(height: 8),
            _IslandTabButton(
              key: const ValueKey<String>('usage-island-tab-month'),
              icon: Icons.calendar_month_rounded,
              label: '月卡',
              caption: '本月 · 1 日至今',
              selected: !isDay,
              color: monthColor,
              onTap: () {
                widget.onInteraction();
                widget.onTabChanged(UsageIslandTab.month);
              },
            ),
            const SizedBox(height: 18),
          ] else ...[
            const SizedBox(height: 14),
            _IslandTabButton(
              key: const ValueKey<String>('usage-island-tab-week'),
              icon: Icons.auto_graph_rounded,
              label: '周报',
              caption: '近 7 天 · 周度汇总',
              selected: isWeek,
              color: weekColor,
              onTap: () {
                widget.onInteraction();
                widget.onTabChanged(UsageIslandTab.week);
              },
            ),
            const SizedBox(height: 8),
            _IslandTabButton(
              key: const ValueKey<String>('usage-island-tab-month'),
              icon: Icons.calendar_month_rounded,
              label: '月报',
              caption: '本月 · 1 日至今',
              selected: !isWeek,
              color: monthColor,
              onTap: () {
                widget.onInteraction();
                widget.onTabChanged(UsageIslandTab.month);
              },
            ),
            const SizedBox(height: 16),
          ],
          if (summaryPoster)
            _buildSummaryPoster(
              palette: palette,
              totals: totals,
              trend: activeAsync.value?.data.trend,
              harnessAsync: harnessAsync,
              modelAsync: modelAsync,
              color: color,
              now: now,
            )
          else ...[
            Text(
              isDay ? '今日已用 Token' : (isWeek ? '近 7 天已用 Token' : '本月已用 Token'),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0x8CFFFFFF),
                height: 1.2,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    value,
                    key: const ValueKey<String>('usage-island-tokens'),
                    style: const TextStyle(
                      fontSize: 42,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -1.2,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'tokens',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0x8CFFFFFF),
                      height: 1.1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const Text(
                  '估算花费',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: Color(0x8CFFFFFF),
                    height: 1.2,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      cost,
                      key: const ValueKey<String>('usage-island-cost'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: color,
                        height: 1.15,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const _IslandHairline(),
            const SizedBox(height: 8),
            _IslandStatRow(label: '调用次数', value: '$calls 次', color: color),
            _IslandStatRow(label: '缓存命中', value: cacheRate, color: color),
            _IslandStatRow(label: '输出 Token', value: output, color: color),
            const BudgetIslandSection(),
          ],
          const SizedBox(height: 6),
          const _IslandHairline(),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Icon(
                hasError ? Icons.cloud_off_rounded : Icons.sync_rounded,
                size: 12,
                color: hasError ? palette.warning : const Color(0x73FFFFFF),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  hasError ? '数据暂不可用 · 点刷新重试' : footer,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: hasError ? palette.warning : const Color(0x8CFFFFFF),
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryPoster({
    required AppPalette palette,
    required Aggregates? totals,
    required TrendData? trend,
    required AsyncValue<RepositoryResult<HarnessOverviewResponse>>?
    harnessAsync,
    required AsyncValue<RepositoryResult<ModelOverviewResponse>>? modelAsync,
    required Color color,
    required DateTime? now,
  }) {
    final bool isWeek = widget.tab == UsageIslandTab.week;
    final bool totalsLoading =
        totals == null &&
        (isWeek ? widget.weekSummary.isLoading : widget.monthSummary.isLoading);
    final String value = totals == null
        ? (totalsLoading ? '…' : '—')
        : formatCompact(totals.totalTokens);
    final String cost = totals == null
        ? '—'
        : formatUsd(totals.estimatedCostUsd);
    final String cacheRate = totals == null
        ? '—'
        : formatPercent(totals.cacheHitRate);
    final String savings = totals == null
        ? '—'
        : formatUsd(totals.cacheSavingsUsd);
    final String calls = totals == null
        ? '—'
        : '${formatInt(totals.eventCount)} 次';
    final String output = totals == null
        ? '—'
        : formatCompact(totals.outputTokens);
    final List<TrendPoint> points = (trend != null && trend.daily.isNotEmpty)
        ? trend.daily
        : (trend?.hourly ?? const <TrendPoint>[]);
    final List<double> trendValues = points
        .map((TrendPoint p) => p.totalTokens.toDouble())
        .toList(growable: false);
    final List<HarnessOverviewItem> harnesses = rankHarnessesFromOverview(
      harnessAsync?.value?.data,
    ).take(3).toList(growable: false);
    final List<ModelAggregate> models = aggregateModelsFromModelOverview(
      modelAsync?.value?.data,
    ).take(3).toList(growable: false);
    final bool harnessLoading = harnessAsync?.isLoading ?? false;
    final bool modelLoading = modelAsync?.isLoading ?? false;
    final List<Color> harnessColors = <Color>[
      color,
      palette.accentSecondary,
      palette.success,
    ];
    final List<Color> modelColors = <Color>[
      palette.accentBright,
      color,
      palette.accentSecondary,
    ];
    final int modelBase = modelAsync?.value?.data.overall.totalTokens ?? 0;
    final double modelDenom = modelBase > 0
        ? modelBase.toDouble()
        : (totals?.totalTokens ?? 0).toDouble();
    final List<_PosterRankingData> harnessRows = <_PosterRankingData>[
      for (int i = 0; i < harnesses.length; i++)
        _PosterRankingData(
          label: harnessDisplayName(harnesses[i].harnessId),
          share: harnesses[i].tokenShare,
          tokens: harnesses[i].totalTokens,
          color: harnessColors[i % harnessColors.length],
        ),
    ];
    final List<_PosterRankingData> modelRows = <_PosterRankingData>[
      for (int i = 0; i < models.length; i++)
        _PosterRankingData(
          label: models[i].canonicalModel,
          share: modelDenom > 0 ? models[i].totalTokens / modelDenom : 0,
          tokens: models[i].totalTokens,
          color: modelColors[i % modelColors.length],
        ),
    ];
    final String periodLabel = isWeek ? '近 7 天总 Token' : '本月总 Token';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    periodLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0x8CFFFFFF),
                      height: 1.2,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 5),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: <Widget>[
                        TabularNumber(
                          value,
                          key: const ValueKey<String>('usage-island-tokens'),
                          style: const TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -1.1,
                            height: 1.05,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'tokens',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0x8CFFFFFF),
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: <Widget>[
                      const Text(
                        '估算花费',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Color(0x8CFFFFFF),
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: TabularNumber(
                            cost,
                            key: const ValueKey<String>('usage-island-cost'),
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: color,
                              height: 1.15,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _TokenPulseMark(
              key: const ValueKey<String>('usage-island-logo'),
              color: color,
              size: 52,
              radius: 14,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          key: const ValueKey<String>('usage-island-poster-trend'),
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.08),
              width: 0.8,
            ),
          ),
          child: trendValues.isEmpty
              ? const Center(
                  child: Text(
                    '暂无趋势数据',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0x8CFFFFFF),
                    ),
                  ),
                )
              : PulseTrace(
                  values: trendValues,
                  height: 46,
                  strokeWidth: 1.6,
                  showGrid: false,
                  color: color,
                  colorEnd: palette.accentBright,
                  semanticsLabel: isWeek ? '近 7 天 Token 趋势' : '本月 Token 趋势',
                ),
        ),
        const SizedBox(height: 14),
        const _IslandHairline(),
        const SizedBox(height: 12),
        _PosterRankingBlock(
          key: const ValueKey<String>('usage-island-top-harness'),
          title: 'TOP HARNESS',
          rows: harnessRows,
          loading: harnessLoading,
          emptyText: '暂无 Harness 数据',
          color: color,
        ),
        const SizedBox(height: 4),
        _PosterRankingBlock(
          key: const ValueKey<String>('usage-island-top-model'),
          title: 'TOP MODEL',
          rows: modelRows,
          loading: modelLoading,
          emptyText: '暂无模型数据',
          color: palette.accentBright,
        ),
        const SizedBox(height: 4),
        Row(
          children: <Widget>[
            Expanded(
              child: _PosterMetricTile(
                key: const ValueKey<String>('usage-island-cache-hit'),
                label: '缓存命中率',
                value: cacheRate,
                color: color,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _PosterMetricTile(
                key: const ValueKey<String>('usage-island-cache-savings'),
                label: '缓存省钱',
                value: savings,
                color: palette.success,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _IslandStatRow(label: '调用次数', value: calls, color: color),
        _IslandStatRow(label: '输出 Token', value: output, color: color),
      ],
    );
  }
}

/// Small TokenPulse glazed-prism mark rendered from the bundled brand asset.
class _TokenPulseMark extends StatelessWidget {
  const _TokenPulseMark({
    super.key,
    required this.color,
    this.size = 22,
    this.radius,
  });

  final Color color;
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final double corner = radius ?? size * 0.28;
    final BorderRadius borderRadius = BorderRadius.circular(corner);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: color.withValues(alpha: 0.55), width: 0.8),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: color.withValues(alpha: 0.28),
            blurRadius: size * 0.45,
            spreadRadius: -size * 0.12,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(corner > 0.8 ? corner - 0.8 : 0),
        child: Image.asset(
          'assets/branding/logo-icon.png',
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
          errorBuilder: (context, error, stackTrace) => DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[color.withValues(alpha: 0.55), palette.surface],
              ),
            ),
            child: Center(
              child: Icon(
                Icons.monitor_heart_rounded,
                size: size * 0.55,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lightweight two-option switch between the receipt and summary poster
/// layouts. Hidden while a PNG snapshot is being captured.
class _TemplateSwitcher extends StatelessWidget {
  const _TemplateSwitcher({
    required this.template,
    required this.color,
    required this.onChanged,
  });

  final UsageIslandPosterTemplate template;
  final Color color;
  final ValueChanged<UsageIslandPosterTemplate> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _TemplateChip(
            key: const ValueKey<String>('usage-island-template-receipt'),
            icon: Icons.receipt_long_rounded,
            label: '回执',
            selected: template == UsageIslandPosterTemplate.receipt,
            color: color,
            onTap: () => onChanged(UsageIslandPosterTemplate.receipt),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _TemplateChip(
            key: const ValueKey<String>('usage-island-template-summary'),
            icon: Icons.auto_awesome_motion_rounded,
            label: '汇总海报',
            selected: template == UsageIslandPosterTemplate.summary,
            color: color,
            onTap: () => onChanged(UsageIslandPosterTemplate.summary),
          ),
        ),
      ],
    );
  }
}

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected
                  ? color.withValues(alpha: 0.80)
                  : Colors.white.withValues(alpha: 0.10),
              width: selected ? 1.0 : 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 13,
                color: selected ? color : const Color(0xB3FFFFFF),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : const Color(0xB3FFFFFF),
                      height: 1.15,
                      letterSpacing: 0.2,
                    ),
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

class _PosterRankingData {
  const _PosterRankingData({
    required this.label,
    required this.share,
    required this.tokens,
    required this.color,
  });

  final String label;
  final double share;
  final int tokens;
  final Color color;
}

/// Top-3 ranking block of the summary poster: label, share percentage,
/// compact token count and a thin gradient share bar.
class _PosterRankingBlock extends StatelessWidget {
  const _PosterRankingBlock({
    super.key,
    required this.title,
    required this.rows,
    required this.loading,
    required this.emptyText,
    required this.color,
  });

  final String title;
  final List<_PosterRankingData> rows;
  final bool loading;
  final String emptyText;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 3,
              height: 9,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0x8CFFFFFF),
                  letterSpacing: 1.2,
                  height: 1.2,
                ),
              ),
            ),
            const Text(
              'Top 3 · 占比',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: Color(0x73FFFFFF),
                letterSpacing: 0.3,
                height: 1.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(
              loading ? '加载中…' : emptyText,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: Color(0x73FFFFFF),
                height: 1.2,
              ),
            ),
          )
        else
          for (int i = 0; i < rows.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == rows.length - 1 ? 4 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: rows[i].color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          rows[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xF2FFFFFF),
                            height: 1.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TabularNumber(
                        '${formatPercent(rows[i].share)} · ${formatCompact(rows[i].tokens)}',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Color(0xB3FFFFFF),
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ShareBar(
                    fraction: rows[i].share,
                    color: rows[i].color,
                    height: 4,
                    trackColor: Colors.white.withValues(alpha: 0.10),
                    semanticsLabel:
                        '${rows[i].label} 占比 ${formatPercent(rows[i].share)}',
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// Compact glass tile for one headline metric of the summary poster.
class _PosterMetricTile extends StatelessWidget {
  const _PosterMetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: Color(0x8CFFFFFF),
              height: 1.2,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: TabularNumber(
              value,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: color,
                height: 1.15,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ],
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
              BoxShadow(
                color: color.withValues(alpha: 0.36),
                blurRadius: 22,
                spreadRadius: -3,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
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
                          colors: <Color>[
                            Color(0xFF101922),
                            Color(0xFF060A0F),
                            Color(0xFF0B1219),
                          ],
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
                                            Colors.white.withValues(
                                              alpha: 0.62,
                                            ),
                                            color.withValues(alpha: 0.30),
                                            Colors.transparent,
                                          ],
                                          stops: const <double>[
                                            0.0,
                                            0.35,
                                            0.52,
                                            0.68,
                                            1.0,
                                          ],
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

/// Shared accent colour for a day (teal), week (rose-violet) or month
/// (blue-violet) card, always derived from the active theme palette.
Color islandTabColor(AppPalette palette, UsageIslandTab tab) {
  if (tab == UsageIslandTab.day) return palette.accentBright;
  final hsl = HSLColor.fromColor(palette.accentBright);
  final hue = tab == UsageIslandTab.week
      ? (hsl.hue - 52 + 360) % 360
      : (hsl.hue + 68) % 360;
  return hsl
      .withHue(hue)
      .withSaturation(math.max(hsl.saturation, 0.68))
      .withLightness(0.68)
      .toColor();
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
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: color.withValues(alpha: 0.9),
            blurRadius: 9,
            spreadRadius: 1,
          ),
        ],
      ),
    );
  }
}

class _IslandIconButton extends StatelessWidget {
  const _IslandIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: 0.08),
            border: Border.all(
              color: color.withValues(alpha: 0.34),
              width: 0.8,
            ),
          ),
          child: Icon(icon, size: 16, color: const Color(0xD9FFFFFF)),
        ),
      ),
    );
  }
}

/// Small floating confirmation pill shown inside the overlay after an export
/// attempt (copy or download).
class _ExportNotice extends StatelessWidget {
  const _ExportNotice({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xF00B1219),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.55), width: 0.9),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: color.withValues(alpha: 0.28),
            blurRadius: 18,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.check_circle_rounded, size: 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-width vertical tab row (icon + title/caption + selection mark).
class _IslandTabButton extends StatelessWidget {
  const _IslandTabButton({
    super.key,
    required this.icon,
    required this.label,
    required this.caption,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: selected ? null : Colors.white.withValues(alpha: 0.04),
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      color.withValues(alpha: 0.28),
                      color.withValues(alpha: 0.08),
                    ],
                  )
                : null,
            border: Border.all(
              color: selected
                  ? color.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.10),
              width: selected ? 1.1 : 0.8,
            ),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: color.withValues(alpha: 0.34),
                      blurRadius: 14,
                      spreadRadius: -2,
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: selected
                      ? color.withValues(alpha: 0.26)
                      : Colors.white.withValues(alpha: 0.06),
                  border: Border.all(
                    color: selected
                        ? color.withValues(alpha: 0.62)
                        : Colors.white.withValues(alpha: 0.08),
                    width: 0.8,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 16,
                  color: selected ? Colors.white : const Color(0x99FFFFFF),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: selected
                            ? Colors.white
                            : const Color(0xB3FFFFFF),
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: selected
                            ? color.withValues(alpha: 0.92)
                            : const Color(0x66FFFFFF),
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 18,
                color: selected ? color : const Color(0x40FFFFFF),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One vertical metric row: label on the left, value right-aligned.
class _IslandStatRow extends StatelessWidget {
  const _IslandStatRow({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: <Widget>[
          Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Color(0x99FFFFFF),
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.2,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IslandHairline extends StatelessWidget {
  const _IslandHairline();

  @override
  Widget build(BuildContext context) {
    return Container(height: 0.8, color: Colors.white.withValues(alpha: 0.10));
  }
}
