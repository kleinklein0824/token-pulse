import 'tray_platform.dart';

/// Web / non-IO fallback: the tray is never available.
TrayPlatform createTrayPlatform() => const UnsupportedTrayPlatform();
