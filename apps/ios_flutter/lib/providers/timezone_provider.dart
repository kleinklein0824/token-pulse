import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core_providers.dart';

/// Tracks the device's current UTC offset. Whenever the offset changes
/// (travel, manual timezone switch, VPN re-routing with automatic timezone), the
/// state updates and every time-bucketed data provider watching it refetches
/// with the new `tz_offset_minutes`. Stored events use absolute UTC timestamps,
/// so no records are lost — only their natural-day grouping shifts.
class TimezoneOffsetNotifier extends Notifier<int> with WidgetsBindingObserver {
  @override
  int build() {
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    ref.onDispose(() => binding.removeObserver(this));
    return _resolveOffset();
  }

  int _resolveOffset() {
    final now = ref.read(nowProvider);
    final resolver = ref.read(timezoneOffsetResolverProvider);
    return resolver(now());
  }

  /// Re-reads the device offset and notifies listeners only when it changed.
  void checkNow() {
    final next = _resolveOffset();
    if (next != state) state = next;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) checkNow();
  }
}

final timezoneOffsetProvider = NotifierProvider<TimezoneOffsetNotifier, int>(TimezoneOffsetNotifier.new);
