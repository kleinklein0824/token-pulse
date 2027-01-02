import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formatters/formatters.dart';
import '../../core/feedback/feedback_events.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/liuli_style.dart';
import '../../data/models/summary.dart';
import '../../data/repository.dart';
import '../../providers/core_providers.dart';
import '../../providers/data_providers.dart';
import '../../providers/feedback_provider.dart';
import '../../providers/liuli_provider.dart';
import '../../providers/ui_state_providers.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/rim_wave.dart';
import '../usage_island/usage_island.dart';

/// Root scaffold of the four tabs: keeps each branch state alive and renders a
/// floating glass capsule tab bar (58pt tall, 18pt side margins, hairline border
/// and inner highlight). The selected tab becomes a soft accent-tinted pill.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const List<({IconData icon, IconData activeIcon, String label})>
  _tabs = <({IconData icon, IconData activeIcon, String label})>[
    (
      icon: Icons.space_dashboard_outlined,
      activeIcon: Icons.space_dashboard_rounded,
      label: '概览',
    ),
    (
      icon: Icons.memory_outlined,
      activeIcon: Icons.memory_rounded,
      label: 'Harnesses',
    ),
    (icon: Icons.hub_outlined, activeIcon: Icons.hub_rounded, label: 'Models'),
    (
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings_rounded,
      label: '设置',
    ),
  ];

  UsageIslandTab _tab = UsageIslandTab.day;
  LiuliEffectStyle? _previewStyle;
  int _previewToken = 0;
  int _previewTickSeen = 0;
  Timer? _previewTimer;

  StatefulNavigationShell get navigationShell => widget.navigationShell;

  @override
  void initState() {
    super.initState();
    // Warm the audio cache / haptic engine once the shell is mounted.
    unawaited(ref.read(feedbackControllerProvider).prepare());
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    super.dispose();
  }

  /// Replays the selected glazed-light effect over the whole shell so the user
  /// can judge it without opening the usage card first.
  void _playPreview(LiuliEffectStyle style) {
    _previewTimer?.cancel();
    if (!style.isEnabled) {
      if (_previewStyle != null && mounted) {
        setState(() => _previewStyle = null);
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _previewStyle = style;
      _previewToken++;
    });
    unawaited(ref.read(feedbackControllerProvider).playForLiuli(style));
    _previewTimer = Timer(const Duration(milliseconds: 3050), () {
      if (mounted && _previewStyle != null) {
        setState(() => _previewStyle = null);
      }
    });
  }

  /// The overlay stays open until the user closes it or taps the blurred
  /// backdrop, so reading the month card is never interrupted by a timer.
  void _onIslandInteraction() {}

  void _onExpandedChanged(bool expanded) {
    if (ref.read(usageIslandOpenProvider) == expanded) return;
    ref.read(usageIslandOpenProvider.notifier).setOpen(expanded);
    final FeedbackController feedback = ref.read(feedbackControllerProvider);
    if (expanded) {
      final LiuliEffectStyle style = ref.read(liuliStyleProvider);
      unawaited(
        feedback.play(
          style.isEnabled
              ? feedbackEventForLiuli(style)
              : FeedbackEvent.islandOpen,
        ),
      );
    } else {
      unawaited(feedback.play(FeedbackEvent.islandClose));
    }
  }

  void _onTabChanged(UsageIslandTab tab) {
    if (_tab == tab) return;
    setState(() => _tab = tab);
    unawaited(
      ref.read(feedbackControllerProvider).play(FeedbackEvent.tabSwitch),
    );
  }

  void _refreshUsage() {
    ref.invalidate(todaySummaryProvider);
    ref.invalidate(monthSummaryProvider);
    ref.invalidate(summaryRangeProvider('7d'));
    ref.invalidate(harnessOverviewForPeriodProvider);
    ref.invalidate(modelOverviewForPeriodProvider);
  }

  void _onTap(int index) {
    if (index == navigationShell.currentIndex) {
      navigationShell.goBranch(index, initialLocation: true);
      return;
    }
    HapticFeedback.selectionClick();
    navigationShell.goBranch(index);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final radius = BorderRadius.circular(31);
    final config = ref.watch(configProvider).value;
    final configured = config?.isConfigured ?? false;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final showIsland = configured && !keyboardOpen;
    const AsyncValue<RepositoryResult<SummaryResponse>> noData =
        AsyncValue<RepositoryResult<SummaryResponse>>.loading();
    final daySummary = showIsland ? ref.watch(todaySummaryProvider) : noData;
    final monthSummary = showIsland ? ref.watch(monthSummaryProvider) : noData;
    // The weekly summary is fetched lazily: only when the weekly card is
    // actually shown (summary poster template or the compact pill after
    // closing it on the week tab). The default day/month view issues no
    // extra request.
    final weekSummary = showIsland && _tab == UsageIslandTab.week
        ? ref.watch(summaryRangeProvider('7d'))
        : noData;
    final now = ref.watch(nowProvider)();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthRangeLabel = '${formatDate(monthStart)} 至 ${formatDate(now)}';
    final weekStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 6));
    final weekRangeLabel = '${formatDate(weekStart)} 至 ${formatDate(now)}';
    final todayLabel = formatDate(now);
    final expanded = ref.watch(usageIslandOpenProvider);
    final overlayOpen = showIsland && expanded;
    final LiuliEffectStyle liuliStyle = ref.watch(liuliStyleProvider);
    final int previewTick = ref.watch(liuliPreviewTickProvider);
    if (previewTick != _previewTickSeen) {
      _previewTickSeen = previewTick;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _playPreview(ref.read(liuliStyleProvider));
      });
    }
    ref.listen<LiuliEffectStyle>(liuliStyleProvider, (previous, next) {
      if (next.isEnabled && next != previous) _playPreview(next);
    });
    final LiuliEffectStyle? previewStyle = _previewStyle;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AppBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            body: Column(
              children: <Widget>[
                if (showIsland)
                  SafeArea(
                    bottom: false,
                    child: expanded
                        // Keep the compact pill's footprint while the modal is open so
                        // the page behind the blurred mask never jumps.
                        ? const SizedBox(height: 48)
                        : UsageIsland(
                            key: const ValueKey<String>('usage-island'),
                            daySummary: daySummary,
                            monthSummary: monthSummary,
                            weekSummary: weekSummary,
                            tab: _tab,
                            onOpen: () => _onExpandedChanged(true),
                            onInteraction: _onIslandInteraction,
                          ),
                  ),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: showIsland,
                    child: navigationShell,
                  ),
                ),
              ],
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: palette.glassShadow,
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                      BoxShadow(
                        color: palette.accent.withValues(
                          alpha: isDark ? 0.10 : 0.06,
                        ),
                        blurRadius: 24,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.heroFill,
                          borderRadius: radius,
                          border: Border.all(
                            color: palette.glassBorder,
                            width: 1,
                          ),
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: <Color>[
                                Colors.white.withValues(
                                  alpha: isDark ? 0.08 : 0.26,
                                ),
                                Colors.white.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                          child: SizedBox(
                            height: 58,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 7,
                              ),
                              child: Row(
                                children: <Widget>[
                                  for (var i = 0; i < _tabs.length; i++)
                                    _TabButton(
                                      key: ValueKey<String>('tab-$i'),
                                      icon: _tabs[i].icon,
                                      activeIcon: _tabs[i].activeIcon,
                                      label: _tabs[i].label,
                                      selected:
                                          navigationShell.currentIndex == i,
                                      onTap: () => _onTap(i),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (overlayOpen)
          Positioned.fill(
            child: UsageIslandOverlay(
              key: const ValueKey<String>('usage-island-overlay-host'),
              daySummary: daySummary,
              monthSummary: monthSummary,
              weekSummary: weekSummary,
              tab: _tab,
              monthRangeLabel: monthRangeLabel,
              weekRangeLabel: weekRangeLabel,
              todayLabel: todayLabel,
              onTabChanged: _onTabChanged,
              onClose: () => _onExpandedChanged(false),
              onRefresh: _refreshUsage,
              onInteraction: _onIslandInteraction,
            ),
          ),
        // 琉璃光映射：仅当用量卡片浮起到顶层展示时，整页最外圈边框亮起
        // 约 2.8 秒后自行淡出，页面与各模块恢复原样；再次点开卡片会重播。
        if (overlayOpen)
          Positioned.fill(child: AppScreenRim(style: liuliStyle)),
        if (previewStyle != null && previewStyle.isEnabled && !overlayOpen)
          Positioned.fill(
            child: LiuliPreview(
              key: ValueKey<String>('liuli-preview-$_previewToken'),
              style: previewStyle,
              onFinished: () {
                if (mounted) setState(() => _previewStyle = null);
              },
            ),
          ),
      ],
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    super.key,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isDark = context.isDark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 240);
    final foreground = selected ? palette.accent : palette.onMuted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            height: 44,
            decoration: BoxDecoration(
              color: selected
                  ? palette.accent.withValues(alpha: isDark ? 0.20 : 0.13)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: selected
                    ? palette.accent.withValues(alpha: 0.34)
                    : Colors.transparent,
                width: 0.8,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                AnimatedScale(
                  duration: duration,
                  scale: selected ? 1.06 : 1.0,
                  child: Icon(
                    selected ? activeIcon : icon,
                    size: 19,
                    color: foreground,
                  ),
                ),
                const SizedBox(height: 1),
                AnimatedDefaultTextStyle(
                  duration: duration,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: foreground,
                    height: 1.2,
                    letterSpacing: 0.1,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
