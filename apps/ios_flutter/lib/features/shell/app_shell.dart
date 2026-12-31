import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/glass_card.dart';

/// Root scaffold of the four tabs: keeps each branch state alive and renders a
/// floating glass capsule tab bar (58pt tall, 18pt side margins, hairline border
/// and inner highlight). The selected tab becomes a soft accent-tinted pill.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const List<({IconData icon, IconData activeIcon, String label})> _tabs = <({IconData icon, IconData activeIcon, String label})>[
    (icon: Icons.space_dashboard_outlined, activeIcon: Icons.space_dashboard_rounded, label: '概览'),
    (icon: Icons.memory_outlined, activeIcon: Icons.memory_rounded, label: 'Harnesses'),
    (icon: Icons.hub_outlined, activeIcon: Icons.hub_rounded, label: 'Models'),
    (icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded, label: '设置'),
  ];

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
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        body: navigationShell,
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: <BoxShadow>[
                  BoxShadow(color: palette.glassShadow, blurRadius: 28, offset: const Offset(0, 12)),
                  BoxShadow(color: palette.accent.withValues(alpha: isDark ? 0.10 : 0.06), blurRadius: 24, offset: const Offset(0, 4)),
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
                      border: Border.all(color: palette.glassBorder, width: 1),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            Colors.white.withValues(alpha: isDark ? 0.08 : 0.26),
                            Colors.white.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                      child: SizedBox(
                        height: 58,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                          child: Row(
                            children: <Widget>[
                              for (var i = 0; i < _tabs.length; i++)
                                _TabButton(
                                  key: ValueKey<String>('tab-$i'),
                                  icon: _tabs[i].icon,
                                  activeIcon: _tabs[i].activeIcon,
                                  label: _tabs[i].label,
                                  selected: navigationShell.currentIndex == i,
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
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({super.key, required this.icon, required this.activeIcon, required this.label, required this.selected, required this.onTap});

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
    final duration = reduceMotion ? Duration.zero : const Duration(milliseconds: 240);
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
              color: selected ? palette.accent.withValues(alpha: isDark ? 0.20 : 0.13) : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: selected ? palette.accent.withValues(alpha: 0.34) : Colors.transparent, width: 0.8),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                AnimatedScale(
                  duration: duration,
                  scale: selected ? 1.06 : 1.0,
                  child: Icon(selected ? activeIcon : icon, size: 19, color: foreground),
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
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}