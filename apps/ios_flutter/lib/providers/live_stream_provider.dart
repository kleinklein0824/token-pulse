import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/errors/api_exception.dart';
import '../core/network/sse.dart';
import 'core_providers.dart';
import 'data_providers.dart';
import 'timezone_provider.dart';

/// Invalidates every dashboard provider whose values are bucketed by the
/// viewer's timezone or by a relative date window.
void refreshDashboardData(Ref ref) {
  ref.invalidate(todaySummaryProvider);
  ref.invalidate(summaryRangeProvider);
  ref.invalidate(monthSummaryProvider);
  ref.invalidate(harnessOverviewProvider);
  ref.invalidate(modelOverviewProvider);
  ref.invalidate(vendorOverviewProvider);
  ref.invalidate(modelVendorsProvider);
  ref.invalidate(harnessSummaryProvider);
  ref.invalidate(todayHeatmapProvider);
  ref.invalidate(heatmapYearsProvider);
  ref.invalidate(heatmapForYearProvider);
  ref.invalidate(devicesProvider);
  ref.invalidate(budgetStatusProvider);
}

/// Tracks whether the app is in the foreground so the SSE stream can pause
/// while the app is backgrounded or inactive.
class AppLifecycleNotifier extends Notifier<AppLifecycleState> with WidgetsBindingObserver {
  @override
  AppLifecycleState build() {
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    ref.onDispose(() => binding.removeObserver(this));
    return binding.lifecycleState ?? AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    this.state = state;
    if (state == AppLifecycleState.resumed) {
      // Returning from background (or switching VPN/timezone) refreshes all
      // time-bucketed views with the current offset.
      ref.read(timezoneOffsetProvider.notifier).checkNow();
      refreshDashboardData(ref);
    }
  }
}

final appLifecycleProvider = NotifierProvider<AppLifecycleNotifier, AppLifecycleState>(AppLifecycleNotifier.new);

/// Live SSE stream. Emits nothing (and closes the socket) unless the app is
/// in the foreground and a server URL + Read Token are configured.
final liveEventsProvider = StreamProvider<LiveEvent>((ref) {
  final lifecycle = ref.watch(appLifecycleProvider);
  final config = ref.watch(configProvider).value;
  if (lifecycle != AppLifecycleState.resumed || config == null || !config.isConfigured) {
    return const Stream<LiveEvent>.empty();
  }
  final client = ref.watch(liveStreamClientProvider);
  return client.watch(baseUrl: config.baseUrl, token: config.readToken);
});

class LiveStatus {
  const LiveStatus({this.connected = false, this.message, this.lastEventAt});

  final bool connected;
  final String? message;
  final DateTime? lastEventAt;

  LiveStatus copyWith({bool? connected, String? message, bool clearMessage = false, DateTime? lastEventAt}) => LiveStatus(
        connected: connected ?? this.connected,
        message: clearMessage ? null : (message ?? this.message),
        lastEventAt: lastEventAt ?? this.lastEventAt,
      );
}

/// Listens to [liveEventsProvider], debounces `usage` events into a refresh of
/// the dashboard providers and exposes connection state to the Overview tab.
class LiveRefreshController extends Notifier<LiveStatus> {
  Timer? _debounce;

  @override
  LiveStatus build() {
    ref.onDispose(() => _debounce?.cancel());
    final lifecycle = ref.watch(appLifecycleProvider);
    final config = ref.watch(configProvider).value;
    final active = lifecycle == AppLifecycleState.resumed && config != null && config.isConfigured;
    if (!active) {
      _debounce?.cancel();
      return const LiveStatus();
    }
    ref.listen<AsyncValue<LiveEvent>>(liveEventsProvider, (previous, next) {
      final event = next.value;
      if (event == null) {
        if (next.hasError) {
          final error = next.error;
          state = LiveStatus(connected: false, message: error is ApiException ? error.userMessage : '实时连接不可用');
        } else if (next.isLoading) {
          state = state.copyWith(connected: false, clearMessage: true);
        }
        return;
      }
      switch (event.kind) {
        case LiveEventKind.hello:
        case LiveEventKind.heartbeat:
          ref.read(timezoneOffsetProvider.notifier).checkNow();
          state = state.copyWith(connected: true, clearMessage: true);
        case LiveEventKind.usage:
          ref.read(timezoneOffsetProvider.notifier).checkNow();
          state = state.copyWith(connected: true, clearMessage: true, lastEventAt: DateTime.now());
          _scheduleRefresh();
        case LiveEventKind.budget:
          state = state.copyWith(connected: true, clearMessage: true, lastEventAt: DateTime.now());
          ref.invalidate(budgetStatusProvider);
        case LiveEventKind.reconnecting:
          final seconds = event.retryIn?.inSeconds ?? 1;
          state = LiveStatus(connected: false, message: '实时连接中断，$seconds 秒后重连');
        case LiveEventKind.unauthorized:
          state = LiveStatus(connected: false, message: event.error?.userMessage ?? '实时连接鉴权失败');
        case LiveEventKind.error:
          state = LiveStatus(connected: false, message: event.error?.userMessage ?? '实时连接异常');
      }
    });
    return const LiveStatus();
  }

  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(AppConstants.sseDebounce, () {
      ref.read(timezoneOffsetProvider.notifier).checkNow();
      refreshDashboardData(ref);
    });
  }
}

final liveRefreshProvider = NotifierProvider<LiveRefreshController, LiveStatus>(LiveRefreshController.new);
