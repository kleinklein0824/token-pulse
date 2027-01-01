import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/constants/app_constants.dart';
import 'providers/core_providers.dart';
import 'services/local_backend.dart';
import 'services/local_backend_factory.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  final prefs = await SharedPreferences.getInstance();
  try {
    await HomeWidget.setAppGroupId(AppConstants.appGroupId);
  } catch (error) {
    if (kDebugMode) debugPrint('HomeWidget.setAppGroupId skipped: $error');
  }
  // Desktop shells start the local backend automatically (no-op on mobile).
  // On web the user starts it explicitly from Settings via the launcher helper.
  // The call is not awaited so the first frame does not wait for node to boot;
  // the Settings page shows the supervisor state while it comes up.
  final LocalBackendSupervisor localBackend = createLocalBackendSupervisor();
  if (localBackend.status.available && !kIsWeb) {
    unawaited(localBackend.ensureRunning());
  }
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        localBackendProvider.overrideWithValue(localBackend),
      ],
      child: const TokenPulseApp(),
    ),
  );
}
