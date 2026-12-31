import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/theme_presets.dart';
import 'router/app_router.dart';
import 'providers/theme_provider.dart';

/// Root widget: Material 3 with the TokenPulse built-in palettes and the
/// user's selected preset or custom palette. Defaults to [ThemeMode.system]
/// (Porcelain Frost / Obsidian Glass) so iOS 16+ follows the system appearance.
class TokenPulseApp extends ConsumerWidget {
  const TokenPulseApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
