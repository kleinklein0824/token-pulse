import 'dart:io' show Platform;

import 'tray_platform.dart';
import 'tray_platform_channel.dart';

/// Only the Windows desktop build has the native tray runner channel; iOS,
/// Android, macOS and Linux use the no-op platform.
TrayPlatform createTrayPlatform() {
  if (Platform.isWindows) return MethodChannelTrayPlatform();
  return const UnsupportedTrayPlatform();
}
