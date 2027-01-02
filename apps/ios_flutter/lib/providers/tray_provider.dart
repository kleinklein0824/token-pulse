import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/formatters/formatters.dart';
import '../data/models/summary.dart';
import '../data/repository.dart';
import '../router/app_router.dart';
import '../services/local_backend.dart';
import '../services/tray_platform.dart';
import '../services/tray_platform_factory.dart';
import 'core_providers.dart';
import 'data_providers.dart';
import 'ui_state_providers.dart';

/// Platform tray implementation; tests override this with a fake.
final trayPlatformProvider = Provider<TrayPlatform>((ref) => createTrayPlatform());

/// Observable desktop-tray state. On non-Windows platforms [supported] is
/// false and the settings card stays hidden.
@immutable
class TrayState {
  const TrayState({
    required this.supported,
    this.initialized = false,
    this.trayAvailable = false,
    this.closeToTray = true,
    this.autoStart = false,
    this.lanAvailable = false,
    this.lanEnabled = false,
    this.lanBusy = false,
  });

  /// Windows desktop build with the native tray channel.
  final bool supported;

  /// True once [TrayController.initialize] finished talking to the native side.
  final bool initialized;

  /// True when the native tray icon was created successfully.
  final bool trayAvailable;

  /// Close button hides the window to the tray instead of exiting.
  final bool closeToTray;

  /// Per-user Windows auto-start entry (HKCU Run) is present.
  final bool autoStart;

  /// The local backend answered the LAN status endpoint.
  final bool lanAvailable;

  /// LAN access of the local backend is currently enabled.
  final bool lanEnabled;

  /// A LAN toggle request is in flight.
  final bool lanBusy;

  TrayState copyWith({
    bool? initialized,
    bool? trayAvailable,
    bool? closeToTray,
    bool? autoStart,
    bool? lanAvailable,
    bool? lanEnabled,
    bool? lanBusy,
  }) =>
      TrayState(
        supported: supported,
        initialized: initialized ?? this.initialized,
        trayAvailable: trayAvailable ?? this.trayAvailable,
        closeToTray: closeToTray ?? this.closeToTray,
        autoStart: autoStart ?? this.autoStart,
        lanAvailable: lanAvailable ?? this.lanAvailable,
        lanEnabled: lanEnabled ?? this.lanEnabled,
        lanBusy: lanBusy ?? this.lanBusy,
      );

  @override
  bool operator ==(Object other) =>
      other is TrayState &&
      other.supported == supported &&
      other.initialized == initialized &&
      other.trayAvailable == trayAvailable &&
      other.closeToTray == closeToTray &&
      other.autoStart == autoStart &&
      other.lanAvailable == lanAvailable &&
      other.lanEnabled == lanEnabled &&
      other.lanBusy == lanBusy;

  @override
  int get hashCode => Object.hash(supported, initialized, trayAvailable, closeToTray, autoStart, lanAvailable, lanEnabled, lanBusy);
}

/// Builds the tray tooltip text, e.g. `TokenPulse · 今日 12.4M tokens · $1.85`.
String buildTrayTooltip(int totalTokens, double estimatedCostUsd) {
  return 'TokenPulse · 今日 ${formatCompact(totalTokens)} tokens · ${formatUsd(estimatedCostUsd)}';
}

/// Builds the read-only today-usage line shown in the tray menu.
String buildTraySummary(int totalTokens, double estimatedCostUsd) {
  return '今日 ${formatCompact(totalTokens)} tokens · ${formatUsd(estimatedCostUsd)}';
}

/// Drives the Windows tray: mirrors settings to the native side, keeps the
/// tooltip in sync with today's usage, toggles LAN access and performs a clean
/// shutdown (local backend first) when the user chooses Exit.
class TrayController extends Notifier<TrayState> {
  bool _disposed = false;
  bool _initialized = false;
  bool _exiting = false;
  String _tooltip = 'TokenPulse';
  String _summary = '今日用量速览：暂无数据';

  @override
  TrayState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final platform = ref.watch(trayPlatformProvider);
    final supported = platform.isSupported;
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
      platform.setActionHandler(null);
    });
    ref.listen<AsyncValue<RepositoryResult<SummaryResponse>>>(todaySummaryProvider, (_, next) {
      _onSummary(next);
    });
    // The summary may already be resolved before the tray controller is first
    // built (e.g. a warm local backend), so hydrate from the current value too.
    _onSummary(ref.read(todaySummaryProvider));
    ref.listen<AsyncValue<Object?>>(configProvider, (_, _) {
      if (supported) unawaited(refreshLanState());
    });
    ref.listen<LocalBackendSupervisor>(localBackendProvider, (_, _) {
      if (supported) unawaited(refreshLanState());
    });
    return TrayState(
      supported: supported,
      closeToTray: prefs.getBool(AppConstants.uiMinimizeToTrayKey) ?? true,
    );
  }

  /// Wires up the native tray and hydrates state from the registry and
  /// preferences. Safe to call once at startup; no-op on other platforms.
  Future<void> initialize() async {
    if (!state.supported || _initialized || _disposed) return;
    _initialized = true;
    final platform = ref.read(trayPlatformProvider);
    platform.setActionHandler(_onAction);
    bool available = false;
    try {
      available = await platform.initialize();
    } catch (_) {
      available = false;
    }
    bool autoStart = false;
    try {
      autoStart = await platform.getAutoStart();
    } catch (_) {
      autoStart = false;
    }
    try {
      await platform.setCloseToTray(state.closeToTray);
    } catch (_) {}
    if (_disposed) return;
    state = state.copyWith(initialized: true, trayAvailable: available, autoStart: autoStart);
    await _applySummary();
    await refreshLanState();
  }

  /// Persists the close-to-tray preference and forwards it to the native
  /// window so the close button hides instead of exiting.
  Future<void> setCloseToTray(bool enabled) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(AppConstants.uiMinimizeToTrayKey, enabled);
    if (_disposed) return;
    state = state.copyWith(closeToTray: enabled);
    if (!state.supported) return;
    try {
      await ref.read(trayPlatformProvider).setCloseToTray(enabled);
    } catch (_) {}
  }

  /// Writes the per-user auto-start registry entry and mirrors the persisted
  /// value back into state. Returns true when the registry matches [enabled].
  Future<bool> setAutoStart(bool enabled) async {
    if (!state.supported) return false;
    final platform = ref.read(trayPlatformProvider);
    bool ok = false;
    try {
      ok = await platform.setAutoStart(enabled);
    } catch (_) {
      ok = false;
    }
    bool actual = false;
    try {
      actual = await platform.getAutoStart();
    } catch (_) {
      actual = ok && enabled;
    }
    if (!_disposed) state = state.copyWith(autoStart: actual);
    return ok && actual == enabled;
  }

  void _onSummary(AsyncValue<RepositoryResult<SummaryResponse>> value) {
    final RepositoryResult<SummaryResponse>? result = value.value;
    if (result == null) return;
    final totals = result.data.totals;
    _tooltip = buildTrayTooltip(totals.totalTokens, totals.estimatedCostUsd);
    _summary = buildTraySummary(totals.totalTokens, totals.estimatedCostUsd);
    unawaited(_applySummary());
  }

  Future<void> _applySummary() async {
    if (!state.supported || _disposed) return;
    try {
      final platform = ref.read(trayPlatformProvider);
      await platform.setTooltip(_tooltip);
      await platform.setSummary(_summary);
    } catch (_) {}
  }

  bool _canManageLan() {
    final config = ref.read(configProvider).value;
    final backend = ref.read(localBackendProvider);
    return config != null && config.isConfigured && config.isLocal && backend.status.available;
  }

  /// Refreshes the LAN state shown in the tray menu from the local backend.
  Future<void> refreshLanState() async {
    if (!state.supported || _disposed) return;
    if (!_canManageLan()) {
      if (!_disposed && (state.lanAvailable || state.lanEnabled)) {
        state = state.copyWith(lanAvailable: false, lanEnabled: false);
      }
      await _pushLanState();
      return;
    }
    try {
      final info = await ref.read(repositoryProvider).fetchLocalLanInfo();
      if (_disposed) return;
      state = state.copyWith(lanAvailable: true, lanEnabled: info.lanEnabled);
    } catch (_) {
      if (_disposed) return;
      state = state.copyWith(lanAvailable: false);
    }
    await _pushLanState();
  }

  Future<void> _pushLanState() async {
    if (!state.supported || _disposed) return;
    try {
      await ref.read(trayPlatformProvider).setLanState(available: state.lanAvailable, enabled: state.lanEnabled);
    } catch (_) {}
  }

  /// Toggles LAN access through the existing local-mode endpoint. Returns
  /// true when the backend confirmed the new state.
  Future<bool> toggleLan() async {
    if (!state.supported || state.lanBusy || _disposed) return false;
    if (!_canManageLan()) {
      await refreshLanState();
      return false;
    }
    final target = !state.lanEnabled;
    state = state.copyWith(lanBusy: true);
    try {
      final info = await ref.read(repositoryProvider).setLocalLanAccess(enabled: target);
      if (_disposed) return false;
      state = state.copyWith(lanBusy: false, lanAvailable: true, lanEnabled: info.lanEnabled);
      await _pushLanState();
      return true;
    } catch (_) {
      if (!_disposed) state = state.copyWith(lanBusy: false);
      await refreshLanState();
      return false;
    }
  }

  void _onAction(String action) {
    switch (action) {
      case 'show':
        unawaited(_showWindow());
        break;
      case 'openDashboard':
        unawaited(_openDashboard());
        break;
      case 'openIsland':
        unawaited(_openIsland());
        break;
      case 'toggleLan':
        unawaited(toggleLan());
        break;
      case 'exit':
        unawaited(exitApp());
        break;
    }
  }

  Future<void> _showWindow() async {
    if (!state.supported) return;
    try {
      await ref.read(trayPlatformProvider).showWindow();
    } catch (_) {}
  }

  Future<void> _openDashboard() async {
    await _showWindow();
    try {
      ref.read(routerProvider).go('/overview');
    } catch (_) {}
  }

  Future<void> _openIsland() async {
    await _showWindow();
    try {
      ref.read(routerProvider).go('/overview');
    } catch (_) {}
    if (!_disposed) ref.read(usageIslandOpenProvider.notifier).open();
  }

  /// Really exits: stops the owned local-backend process first so no zombie
  /// node.exe remains, then closes the native window and quits the app.
  Future<void> exitApp() async {
    if (_exiting) return;
    _exiting = true;
    try {
      try {
        await ref.read(localBackendProvider).shutdown().timeout(const Duration(seconds: 5));
      } catch (_) {}
      if (state.supported) {
        try {
          await ref.read(trayPlatformProvider).quit();
        } catch (_) {}
      }
    } finally {
      _exiting = false;
    }
  }
}

final trayControllerProvider = NotifierProvider<TrayController, TrayState>(TrayController.new);
