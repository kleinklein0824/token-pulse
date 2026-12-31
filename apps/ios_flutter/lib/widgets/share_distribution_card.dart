import 'package:flutter/material.dart';

import '../core/formatters/formatters.dart';
import '../core/theme/app_theme.dart';
import 'glass_card.dart';
import 'share_bar.dart';

/// One legend entry of a distribution panel.
class ShareDistributionItem {
  const ShareDistributionItem({required this.label, required this.value, required this.color});

  final String label;
  final int value;
  final Color color;
}

/// VibeBar-style stacked share panel appended to the Harnesses and Models pages.
/// Existing ranking cards stay untouched; this only adds a compact composition view.
class ShareDistributionCard extends StatelessWidget {
  const ShareDistributionCard({
    super.key,
    required this.cardKey,
    required this.title,
    required this.subtitle,
    required this.items,
    this.maxLegendItems = 8,
  });

  final String cardKey;
  final String title;
  final String subtitle;
  final List<ShareDistributionItem> items;
  final int maxLegendItems;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final positive = items.where((item) => item.value > 0).toList(growable: false);
    if (positive.isEmpty) return const SizedBox.shrink();
    final total = positive.fold<int>(0, (sum, item) => sum + item.value);
    if (total <= 0) return const SizedBox.shrink();
    final head = positive.length <= maxLegendItems ? positive : positive.sublist(0, maxLegendItems - 1);
    final restValue = positive.length <= maxLegendItems
        ? 0
        : positive.skip(maxLegendItems - 1).fold<int>(0, (sum, item) => sum + item.value);
    final legend = <ShareDistributionItem>[
      ...head,
      if (restValue > 0) ShareDistributionItem(label: '其他', value: restValue, color: palette.muted),
    ];
    final segments = <ShareSegment>[
      for (final item in legend) ShareSegment(label: item.label, value: item.value.toDouble(), color: item.color),
    ];
    return GlassCard(
      key: ValueKey<String>(cardKey),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: palette.ink, letterSpacing: -0.2, height: 1.2),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w500, color: palette.onMuted, height: 1.3),
          ),
          const SizedBox(height: 10),
          StackedShareBar(segments: segments, height: 10, radius: 5, gap: 2, semanticsLabel: title),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: <Widget>[
              for (var i = 0; i < legend.length; i++)
                _LegendEntry(
                  key: ValueKey<String>('$cardKey-item-$i'),
                  item: legend[i],
                  share: legend[i].value / total,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendEntry extends StatelessWidget {
  const _LegendEntry({super.key, required this.item, required this.share});

  final ShareDistributionItem item;
  final double share;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(width: 7, height: 7, decoration: BoxDecoration(color: item.color, borderRadius: BorderRadius.circular(2.5))),
        const SizedBox(width: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 134),
          child: Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: palette.ink, height: 1.2),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          formatPercent(share, decimals: 1),
          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: palette.onMuted, height: 1.2),
        ),
      ],
    );
  }
}
