import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/theme_presets.dart';
import 'providers/core_providers.dart';
import 'providers/theme_provider.dart';
import 'providers/tray_provider.dart';
import 'providers/update_provider.dart';
import 'router/app_router.dart';

/// Root widget: Material 3 with the TokenPulse built-in palettes and the
/// user's selected preset or custom palette. Defaults to [ThemeMode.system]
/// (Porcelain Frost / Obsidian Glass) so iOS 16+ follows the system appearance.
///
/// On desktop platforms the shell also supervises the local backend process:
/// it is stopped when the window closes (only if this app spawned it).
class TokenPulseApp extends ConsumerStatefulWidget {
  const TokenPulseApp({super.key});

  @override
  ConsumerState<TokenPulseApp> createState() => _TokenPulseAppState();
}

class _TokenPulseAppState extends ConsumerState<TokenPulseApp> {
  AppLifecycleListener? _lifecycleListener;

  @override
  void initState() {
    super.initState();
    final backend = ref.read(localBackendProvider);
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: () async {
        await backend.shutdown();
        return AppExitResponse.exit;
      },
    );
    // After the first frame, wire up the Windows tray (no-op elsewhere) and
    // run the throttled daily update check without blocking startup.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(trayControllerProvider.notifier).initialize());
      unawaited(ref.read(updateCheckControllerProvider.notifier).maybeCheckOnStartup());
    });
  }

  @override
  void dispose() {
    _lifecycleListener?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeState = ref.watch(themeProvider);
    final bundle = resolveThemeBundle(themeState);
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: bundle.light,
      darkTheme: bundle.dark,
      themeMode: bundle.mode,
      routerConfig: router,
    );
  }
}
