import 'package:flutter/material.dart';

import '../../core/formatters/formatters.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models/harness_overview.dart';
import '../../data/models/model_vendors.dart';
import '../../widgets/provider_badge.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/share_bar.dart';
import '../../widgets/state_views.dart';
import '../../widgets/tabular_number.dart';

/// Distribution rows for the Harness detail page (models, vendors and the
/// per-harness cross-vendor comparison). Extracted from harness_detail_page.dart.

class HarnessModelRow extends StatelessWidget {
  const HarnessModelRow({super.key, required this.model, required this.selected, required this.onTap});

  final HarnessModelSummary model;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final share = model.tokenShare.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? palette.accent.withValues(alpha: context.isDark ? 0.16 : 0.09) : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? palette.accent.withValues(alpha: 0.45) : Colors.transparent, width: 0.9),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(model.canonicalModel, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.1)),
                    ),
                    if (model.modelFamily != null && model.modelFamily!.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 6),
                      InfoChip(label: model.modelFamily!, color: palette.accentSecondary),
                    ],
                    const SizedBox(width: 8),
                    TabularNumber(formatPercent(model.tokenShare), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: palette.accent)),
                  ],
                ),
                const SizedBox(height: 4),
                TabularNumber('${formatInt(model.totalTokens)} tokens · ${formatUsd(model.estimatedCostUsd)}', style: TextStyle(fontSize: 11.5, color: palette.onMuted, fontWeight: FontWeight.w500)),
                const SizedBox(height: 6),
                ShareBar(fraction: share, color: selected ? palette.accent : palette.accent.withValues(alpha: 0.55), height: 4, semanticsLabel: '${model.canonicalModel} 占比 ${formatPercent(model.tokenShare)}'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HarnessVendorRow extends StatelessWidget {
  const HarnessVendorRow({super.key, required this.vendor});

  final HarnessVendorSummary vendor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final type = ProviderType.parse(vendor.providerType);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              BrandLogo.vendor(vendor.providerVendor, size: 20),
              const SizedBox(width: 7),
              Flexible(child: Text(vendor.providerVendor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.1))),
              const SizedBox(width: 6),
              ProviderTypeBadge(type: type),
              const Spacer(),
              TabularNumber(formatPercent(vendor.tokenShare), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: palette.accent)),
            ],
          ),
          const SizedBox(height: 5),
          ShareBar(fraction: vendor.tokenShare.clamp(0.0, 1.0), color: ProviderTypeBadge.colorFor(context, type), height: 4, semanticsLabel: '${vendor.providerVendor} 占比 ${formatPercent(vendor.tokenShare)}'),
          const SizedBox(height: 5),
          TabularNumber('${formatInt(vendor.totalTokens)} tokens · ${formatUsd(vendor.estimatedCostUsd)} · ${formatInt(vendor.eventCount)} 次', style: TextStyle(fontSize: 11.5, color: palette.onMuted, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class HarnessCrossVendorRow extends StatelessWidget {
  const HarnessCrossVendorRow({super.key, required this.vendor});

  final ModelVendorCell vendor;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    BrandLogo.vendor(vendor.providerVendor, size: 20),
                    const SizedBox(width: 7),
                    Flexible(child: Text(vendor.providerVendor, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: palette.ink))),
                    const SizedBox(width: 6),
                    ProviderTypeBadge(type: vendor.providerType),
                  ],
                ),
                const SizedBox(height: 3),
                TabularNumber('${formatInt(vendor.totalTokens)} tokens · Cache ${formatPercent(vendor.cacheHitRate)} · ${formatRatePerMtok(vendor.effectiveCostPerMtok)}', style: TextStyle(fontSize: 11.5, color: palette.onMuted, fontWeight: FontWeight.w500)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TabularNumber(formatPercent(vendor.tokenShare), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: palette.accent)),
        ],
      ),
    );
  }
}
