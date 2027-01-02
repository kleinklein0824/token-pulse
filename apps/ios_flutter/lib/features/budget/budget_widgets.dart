import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/budget.dart';
import '../../providers/data_providers.dart';
import '../../widgets/tabular_number.dart';

/// Restrained budget palette: accent while healthy, warning near the threshold
/// and danger once exceeded.
Color budgetLevelColor(BuildContext context, BudgetLevel level) {
  final palette = context.palette;
  switch (level) {
    case BudgetLevel.ok:
      return palette.accent;
    case BudgetLevel.warning:
      return palette.warning;
    case BudgetLevel.exceeded:
      return palette.danger;
  }
}

/// Human-readable channel name for a webhook kind.
String budgetWebhookKindLabel(String kind) {
  switch (kind) {
    case 'generic':
      return '通用 Webhook';
    case 'feishu':
      return '飞书';
    case 'dingtalk':
      return '钉钉';
    case 'telegram':
      return 'Telegram';
    case 'bark':
      return 'Bark';
    default:
      return kind;
  }
}

/// Whole-percent text for badges; raw percentages above 999 are clamped visually.
String formatBudgetPct(double? pct) {
  if (pct == null || !pct.isFinite) return '—';
  return '${pct.round()}%';
}

/// Thin progress bar (no thumb, no gesture) used inside the Hero card and the
/// usage island. Values above 100% clamp the fill to the full width while the
/// badge still shows the raw percentage.
class BudgetProgressBar extends StatelessWidget {
  const BudgetProgressBar({
    super.key,
    required this.percent,
    required this.color,
    this.height = 4,
    this.onDark = false,
  });

  final double? percent;
  final Color color;
  final double height;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final raw = percent;
    final fraction = raw == null || !raw.isFinite ? 0.0 : (raw / 100).clamp(0.0, 1.0).toDouble();
    final radius = BorderRadius.circular(height);
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: ColoredBox(color: onDark ? Colors.white.withValues(alpha: 0.14) : color.withValues(alpha: 0.14)),
            ),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction,
              child: DecoratedBox(decoration: BoxDecoration(color: color, borderRadius: radius)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Small numeric pill showing the raw budget usage percentage.
class BudgetBadge extends StatelessWidget {
  const BudgetBadge({super.key, required this.text, required this.color, this.onDark = false});

  final String text;
  final Color color;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: onDark ? 0.20 : 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: onDark ? 0.45 : 0.32), width: 0.8),
      ),
      child: TabularNumber(
        text,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, height: 1.1, letterSpacing: 0.1, color: color),
      ),
    );
  }
}

/// Burn-rate chip: last-15-minute tokens/min plus the extrapolated USD/hour.
class BudgetBurnBadge extends StatelessWidget {
  const BudgetBurnBadge({super.key, required this.burn, this.onDark = false});

  final BurnRateStatus burn;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final base = onDark ? const Color(0xB3FFFFFF) : palette.onMuted;
    final accent = onDark ? const Color(0xFFF0EFFF) : palette.accent;
    final text = '${formatCompact(burn.window15mTokensPerMin)} tok/min · ${formatUsd(burn.window15mUsdPerHour)}/h';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(Icons.local_fire_department_rounded, size: 12, color: accent),
        const SizedBox(width: 3),
        Text('烧钱 ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: base, height: 1.2)),
        Flexible(
          child: TabularNumber(
            text,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: onDark ? Colors.white : palette.ink, height: 1.2),
          ),
        ),
      ],
    );
  }
}

/// One budget line: label + thin bar + numeric badge.
class BudgetPeriodRow extends StatelessWidget {
  const BudgetPeriodRow({
    super.key,
    required this.label,
    required this.period,
    this.barKey,
    this.badgeKey,
    this.onDark = false,
  });

  final String label;
  final BudgetPeriodStatus period;
  final Key? barKey;
  final Key? badgeKey;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final color = budgetLevelColor(context, period.level);
    final labelColor = onDark ? const Color(0x99FFFFFF) : palette.onMuted;
    final pct = period.usedPct;
    return Row(
      children: <Widget>[
        SizedBox(
          width: 30,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: labelColor, height: 1.2),
          ),
        ),
        Expanded(child: BudgetProgressBar(key: barKey, percent: pct, color: color, height: 3.5, onDark: onDark)),
        const SizedBox(width: 8),
        BudgetBadge(key: badgeKey, text: formatBudgetPct(pct), color: color, onDark: onDark),
      ],
    );
  }
}

/// Budget strip embedded at the bottom of the Overview Hero card. Renders
/// nothing at all unless the user configured at least one budget limit.
class BudgetHeroStrip extends ConsumerWidget {
  const BudgetHeroStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(budgetStatusProvider).value?.data;
    if (status == null || !status.showProgress) return const SizedBox.shrink();
    final palette = context.palette;
    return Column(
      key: const ValueKey<String>('overview-budget-strip'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 12),
        Divider(height: 1, color: palette.hairline),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Icon(Icons.shield_outlined, size: 13, color: palette.onMuted),
            const SizedBox(width: 5),
            Text(
              '预算守护',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: palette.onMuted, height: 1.2),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: BudgetBurnBadge(key: const ValueKey<String>('budget-hero-burn'), burn: status.burnRate),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        BudgetPeriodRow(
          label: '今日',
          period: status.day,
          barKey: const ValueKey<String>('budget-hero-day-bar'),
          badgeKey: const ValueKey<String>('budget-hero-day-badge'),
        ),
        const SizedBox(height: 7),
        BudgetPeriodRow(
          label: '本月',
          period: status.month,
          barKey: const ValueKey<String>('budget-hero-month-bar'),
          badgeKey: const ValueKey<String>('budget-hero-month-badge'),
        ),
      ],
    );
  }
}

/// Budget block inside the expanded usage island card (dark glass surface).
/// Returns an empty box unless a budget limit is configured.
class BudgetIslandSection extends ConsumerWidget {
  const BudgetIslandSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(budgetStatusProvider).value?.data;
    if (status == null || !status.showProgress) return const SizedBox.shrink();
    return Column(
      key: const ValueKey<String>('usage-island-budget'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 8),
        const _IslandDivider(),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            const Icon(Icons.shield_outlined, size: 12, color: Color(0x8CFFFFFF)),
            const SizedBox(width: 5),
            const Text(
              '预算守护',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: Color(0xB3FFFFFF), height: 1.2),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: BudgetBurnBadge(key: const ValueKey<String>('usage-island-burn'), burn: status.burnRate, onDark: true),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        BudgetPeriodRow(
          label: '今日',
          period: status.day,
          onDark: true,
          barKey: const ValueKey<String>('usage-island-budget-day-bar'),
          badgeKey: const ValueKey<String>('usage-island-budget-day-badge'),
        ),
        const SizedBox(height: 7),
        BudgetPeriodRow(
          label: '本月',
          period: status.month,
          onDark: true,
          barKey: const ValueKey<String>('usage-island-budget-month-bar'),
          badgeKey: const ValueKey<String>('usage-island-budget-month-badge'),
        ),
      ],
    );
  }
}

class _IslandDivider extends StatelessWidget {
  const _IslandDivider();

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, decoration: const BoxDecoration(gradient: LinearGradient(colors: <Color>[Color(0x00FFFFFF), Color(0x2EFFFFFF), Color(0x00FFFFFF)])));
  }
}

/// Very thin today-budget line pinned to the bottom edge of the compact island
/// capsule. Invisible when no limit is configured.
class BudgetCompactLine extends ConsumerWidget {
  const BudgetCompactLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(budgetStatusProvider).value?.data;
    if (status == null || !status.showProgress) return const SizedBox.shrink();
    final color = budgetLevelColor(context, status.day.level);
    final raw = status.day.usedPct;
    final fraction = raw == null || !raw.isFinite ? 0.0 : (raw / 100).clamp(0.0, 1.0).toDouble();
    return IgnorePointer(
      child: Align(
        alignment: Alignment.bottomLeft,
        child: FractionallySizedBox(
          key: const ValueKey<String>('usage-island-compact-budget'),
          widthFactor: fraction,
          heightFactor: 1,
          child: DecoratedBox(decoration: BoxDecoration(color: color)),
        ),
      ),
    );
  }
}
