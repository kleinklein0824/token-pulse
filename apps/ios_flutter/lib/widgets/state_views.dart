import 'package:flutter/material.dart';

import '../core/errors/api_exception.dart';
import '../core/formatters/formatters.dart';
import '../core/theme/app_theme.dart';
import 'glass_card.dart';
import 'pulse_trace.dart';
import 'tabular_number.dart';

/// Static glass skeleton block (no infinite animation so tests can settle).
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({super.key, this.width, this.height = 14, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[palette.skeleton.withValues(alpha: 0.95), palette.skeleton.withValues(alpha: 0.55)],
        ),
      ),
    );
  }
}

/// Placeholder card shown while a snapshot loads for the first time.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, this.height = 118, this.lines = 3});

  final double height;
  final int lines;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: GlassCard(
        tier: GlassTier.standard,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final rows = lines < 2 ? 0 : lines - 2;
            final needed = 12.0 + 26.0 + rows * 10.0;
            final available = constraints.maxHeight;
            // Compact skeletons shrink their bars instead of overflowing when a
            // caller asks for a short placeholder card.
            final scale = available.isFinite && available > 0 && needed > available ? available / needed : 1.0;
            final smallRadius = (6 * scale).clamp(4.0, 8.0);
            final bigRadius = (10 * scale).clamp(6.0, 10.0);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                SkeletonBlock(width: 96, height: 12 * scale, radius: smallRadius),
                SkeletonBlock(width: 168, height: 26 * scale, radius: bigRadius),
                for (var i = 0; i < rows; i++) SkeletonBlock(width: double.infinity, height: 10 * scale, radius: smallRadius),
              ],
            );
          },
        ),
      ),
    );
  }
}

class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 3, this.height = 118});

  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (var i = 0; i < count; i++) Padding(padding: const EdgeInsets.only(bottom: 12), child: SkeletonCard(height: height)),
      ],
    );
  }
}

/// Designed empty state: a quiet pulse line (no signal yet), title, optional
/// message and optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, this.message, this.icon = Icons.inbox_outlined, this.actionLabel, this.onAction});

  final String title;
  final String? message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 120,
            child: PulseTrace(
              values: const <double>[0, 0, 0.22, 0.82, 0.34, 0.12, 0],
              height: 30,
              strokeWidth: 1.6,
              showGrid: false,
              color: palette.muted.withValues(alpha: 0.75),
              colorEnd: palette.accent.withValues(alpha: 0.85),
              semanticsLabel: '空状态：$title',
            ),
          ),
          const SizedBox(height: 8),
          Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2), textAlign: TextAlign.center),
          if (message != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(message!, style: TextStyle(fontSize: 12.5, height: 1.4, color: palette.onMuted), textAlign: TextAlign.center),
          ],
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: 14),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.title = '加载失败', this.onRetry, this.icon = Icons.error_outline});

  final String title;
  final String message;
  final Future<void> Function()? onRetry;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      tier: GlassTier.standard,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: palette.danger.withValues(alpha: context.isDark ? 0.18 : 0.10), borderRadius: BorderRadius.circular(15), border: Border.all(color: palette.danger.withValues(alpha: 0.28), width: 0.8)),
            child: Icon(icon, color: palette.danger, size: 24),
          ),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: palette.ink)),
          const SizedBox(height: 6),
          Text(message, style: TextStyle(fontSize: 12.5, height: 1.4, color: palette.onMuted), textAlign: TextAlign.center),
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: 14),
            OutlinedButton.icon(onPressed: () { onRetry!(); }, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('重试')),
          ],
        ],
      ),
    );
  }
}

/// Shown instead of the error state when the app has no server URL / token yet.
class ConfigurationNeededView extends StatelessWidget {
  const ConfigurationNeededView({super.key, required this.message, required this.onOpenSettings, this.title = '尚未连接云端服务'});

  final String message;
  final VoidCallback onOpenSettings;
  final String title;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      tier: GlassTier.standard,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(color: palette.accent.withValues(alpha: context.isDark ? 0.16 : 0.10), borderRadius: BorderRadius.circular(17), border: Border.all(color: palette.accent.withValues(alpha: 0.26), width: 0.8)),
            child: Icon(Icons.cloud_off_outlined, color: palette.accent, size: 25),
          ),
          const SizedBox(height: 12),
          Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: palette.ink)),
          const SizedBox(height: 6),
          Text(message, style: TextStyle(fontSize: 12.5, height: 1.4, color: palette.onMuted), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: onOpenSettings, icon: const Icon(Icons.settings_outlined, size: 18), label: const Text('前往设置')),
        ],
      ),
    );
  }
}

/// Compact warning pill shown above cached content when the network request
/// failed and the last local snapshot is being displayed.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key, required this.lastSyncedAt, this.message});

  final DateTime? lastSyncedAt;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GlassCard(
      tier: GlassTier.inset,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      margin: const EdgeInsets.only(bottom: 12),
      borderRadius: 16,
      borderColor: palette.warning.withValues(alpha: 0.42),
      tint: palette.warning.withValues(alpha: context.isDark ? 0.12 : 0.09),
      child: Row(
        children: <Widget>[
          Icon(Icons.cloud_off_rounded, size: 17, color: palette.warning),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(message ?? '离线模式 · 正在显示本地缓存数据', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: palette.ink, height: 1.25)),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Text('最后同步：', style: TextStyle(fontSize: 11, color: palette.onMuted)),
                    TabularNumber(formatDateTime(lastSyncedAt), style: TextStyle(fontSize: 11, color: palette.onMuted, fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small inline chip used for statuses, families and tags.
class InfoChip extends StatelessWidget {
  const InfoChip({super.key, required this.label, this.color, this.icon, this.dense = true});

  final String label;
  final Color? color;
  final IconData? icon;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final effective = color ?? palette.accent;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 3.5 : 5),
      decoration: BoxDecoration(
        color: effective.withValues(alpha: context.isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: effective.withValues(alpha: 0.26), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[Icon(icon, size: dense ? 11 : 13, color: effective), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: dense ? 11 : 12, fontWeight: FontWeight.w600, color: effective, height: 1.25),
            ),
          ),
        ],
      ),
    );
  }
}

/// Converts any thrown object into an [ApiException] for display.
ApiException asApiException(Object? error) {
  if (error is ApiException) return error;
  return ApiException(code: 'unknown_error', message: error?.toString() ?? '未知错误');
}