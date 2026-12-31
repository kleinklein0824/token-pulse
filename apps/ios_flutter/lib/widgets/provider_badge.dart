import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../data/models/model_vendors.dart';

/// Colored badge for `provider_type` (official / cloud_platform / aggregator /
/// relay / local / unknown).
class ProviderTypeBadge extends StatelessWidget {
  const ProviderTypeBadge({super.key, required this.type});

  final ProviderType type;

  static Color colorFor(BuildContext context, ProviderType type) {
    final palette = context.palette;
    switch (type) {
      case ProviderType.official:
        return palette.accent;
      case ProviderType.cloudPlatform:
        return palette.accentSecondary;
      case ProviderType.aggregator:
        return palette.chartSeries[1];
      case ProviderType.relay:
        return palette.warning;
      case ProviderType.local:
        return palette.success;
      case ProviderType.unknown:
        return palette.muted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(context, type);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.isDark ? 0.20 : 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Text(type.label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color, height: 1.2)),
    );
  }
}
