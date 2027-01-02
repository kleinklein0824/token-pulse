import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/update_provider.dart';
import '../../services/update_checker.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/tabular_number.dart';

/// 设置页底部的「关于 TokenPulse」卡片：展示品牌 Logo、当前版本与手动检查更新。
///
/// 只依赖 [updateCheckControllerProvider] 与 [externalLinkOpenerProvider]，
/// 不依赖 SettingsPage 的私有状态；所有颜色、文字与圆角都来自当前主题 token，
/// 在浅色 / 深色 / 霓虹黑曜与自定义主题下保持一致的可读性。
class AboutCard extends ConsumerWidget {
  const AboutCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppPalette palette = context.palette;
    final UpdateCheckState state = ref.watch(updateCheckControllerProvider);
    final AppRelease? latest = state.latest;
    final bool checking = state.status == UpdateCheckStatus.checking;
    // 浅色主题下 accent 直接叠在淡色胶囊上对比度不足 4.5:1，因此与 ink 混合加深；
    // 深色主题保持纯 accent。两种颜色都取自当前调色板 token，不硬编码色值。
    final Color badgeTextColor = context.isDark
        ? palette.accent
        : Color.lerp(palette.accent, palette.ink, 0.35) ?? palette.accent;

    return GlassCard(
      key: const ValueKey<String>('settings-about-card'),
      tier: GlassTier.inset,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  'assets/branding/logo-icon.png',
                  key: const ValueKey<String>('settings-about-logo'),
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) => SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(Icons.bolt_rounded, color: palette.accent),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '关于 TokenPulse',
                      style: context.texts.titleSmall?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: palette.ink,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    TabularNumber(
                      '当前版本 v${AppConstants.appVersion}',
                      key: const ValueKey<String>('settings-about-version'),
                      style: context.mono.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: palette.onMuted,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey<String>('settings-check-update'),
              onPressed: checking
                  ? null
                  : () {
                      unawaited(
                        ref
                            .read(updateCheckControllerProvider.notifier)
                            .checkForUpdates(manual: true),
                      );
                    },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(44, 46),
                foregroundColor: palette.accent,
                disabledForegroundColor: palette.onMuted,
                side: BorderSide(
                  color: checking
                      ? palette.hairline
                      : palette.accent.withValues(alpha: 0.40),
                ),
                textStyle: context.texts.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              icon: checking
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: palette.accent,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(checking ? '检查中…' : '检查更新'),
            ),
          ),
          if (state.status == UpdateCheckStatus.updateAvailable && latest != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey<String>('settings-update-badge'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: context.isDark ? 0.14 : 0.12),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: palette.accent.withValues(alpha: context.isDark ? 0.42 : 0.38),
                  width: 0.9,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.new_releases_rounded, size: 14, color: badgeTextColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '发现新版本 v${latest.version}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.texts.labelSmall?.copyWith(
                        color: badgeTextColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                        height: 1.25,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey<String>('settings-open-release'),
                onPressed: () => unawaited(_openRelease(context, ref, latest.htmlUrl)),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(44, 46),
                  backgroundColor: palette.accent,
                  foregroundColor: palette.onAccent,
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('查看 Release 页面'),
              ),
            ),
          ] else if (state.status == UpdateCheckStatus.upToDate) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              key: const ValueKey<String>('settings-update-status'),
              children: <Widget>[
                Icon(Icons.check_circle_rounded, size: 14, color: palette.success),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '已是最新版本',
                    style: context.texts.labelSmall?.copyWith(
                      color: palette.inkSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ] else if (state.status == UpdateCheckStatus.failed) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              key: const ValueKey<String>('settings-update-failed'),
              children: <Widget>[
                Icon(Icons.error_outline_rounded, size: 14, color: palette.warning),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    kUpdateCheckFailedMessage,
                    style: context.texts.labelSmall?.copyWith(
                      color: palette.onMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '仅匿名读取 GitHub Releases 的公开信息，不会上传任何本地数据。',
            style: context.texts.labelSmall?.copyWith(
              color: palette.onMuted,
              fontSize: 10.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

/// 打开 Release 页面；失败时给出不暴露异常的固定中文提示。
Future<void> _openRelease(BuildContext context, WidgetRef ref, String url) async {
  final Uri? uri = Uri.tryParse(url);
  bool opened = false;
  if (uri != null) {
    try {
      opened = await ref.read(externalLinkOpenerProvider)(uri);
    } catch (_) {
      opened = false;
    }
  }
  if (opened || !context.mounted) return;
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('无法打开浏览器，请手动访问 GitHub Releases'),
      ),
    );
}
