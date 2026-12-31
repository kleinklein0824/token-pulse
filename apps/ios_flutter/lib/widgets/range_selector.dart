import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/formatters/formatters.dart';
import '../providers/ui_state_providers.dart';
import 'segmented_control.dart';

/// Glass capsule segmented control for the global range preset
/// (`today` / `7d` / `30d`).
class RangeSelector extends ConsumerWidget {
  const RangeSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(rangeProvider);
    return GlassSegmentedControl<String>(
      segments: <GlassSegment<String>>[
        for (final range in AppConstants.selectableRanges) GlassSegment<String>(value: range, label: rangeLabel(range)),
      ],
      selected: selected,
      keyBuilder: (range) => ValueKey<String>('range-$range'),
      onChanged: (range) => ref.read(rangeProvider.notifier).setRange(range),
      semanticsLabel: '时间范围',
    );
  }
}