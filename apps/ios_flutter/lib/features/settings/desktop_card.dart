import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../providers/tray_provider.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/section_header.dart';
import 'settings_cards.dart';

/// Windows-desktop-only settings card: close-to-tray and auto-start switches.
/// Renders nothing on iOS, Web and other platforms where the tray is absent.
class DesktopCard extends ConsumerWidget {
  const DesktopCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(trayControllerProvider);
    if (!state.supported) return const SizedBox.shrink();
    final palette = context.palette;
    final controller = ref.read(trayControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SectionHeader(
            title: '桌面常驻',
            subtitle: 'Windows 桌面版专属：关闭窗口后继续在系统托盘运行，并随 Windows 登录自动启动',
          ),
          GlassCard(
            key: const ValueKey<String>('settings-desktop-card'),
            tier: GlassTier.hero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _DesktopSwitchRow(
                  title: '关闭窗口时最小化到托盘',
                  subtitle: '点击右上角关闭按钮后隐藏到托盘，本机服务、混合同步与局域网模式继续运行',
                  switchKey: const ValueKey<String>('settings-minimize-to-tray'),
                  value: state.closeToTray,
                  onChanged: (bool value) =>
                      unawaited(controller.setCloseToTray(value)),
                ),
                Divider(height: 22, color: palette.hairline),
                _DesktopSwitchRow(
                  title: 'Windows 开机自动启动',
                  subtitle: '写入当前用户启动项（无需管理员权限），以 --minimized 静默启动到托盘',
                  switchKey: const ValueKey<String>('settings-auto-start'),
                  value: state.autoStart,
                  onChanged: (bool value) =>
                      _onAutoStartChanged(context, ref, value),
                ),
                if (state.initialized && !state.trayAvailable) ...<Widget>[
                  const SizedBox(height: 10),
                  SettingsConnectionStatusLine(
                    icon: Icons.warning_amber_rounded,
                    color: palette.warning,
                    text: '系统托盘暂不可用，关闭窗口将保持原有退出行为',
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onAutoStartChanged(
    BuildContext context,
    WidgetRef ref,
    bool value,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await ref.read(trayControllerProvider.notifier).setAutoStart(value);
    if (ok || messenger == null) return;
    messenger.showSnackBar(
      const SnackBar(
        content: Text('无法更新开机自动启动设置，请稍后重试'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class _DesktopSwitchRow extends StatelessWidget {
  const _DesktopSwitchRow({
    required this.title,
    required this.subtitle,
    required this.switchKey,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final Key switchKey;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: context.texts.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: context.texts.bodySmall?.copyWith(
                  color: palette.onMuted,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Switch.adaptive(
          key: switchKey,
          value: value,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
