import 'tray_platform.dart';
import 'tray_platform_stub.dart' if (dart.library.io) 'tray_platform_io.dart' as impl;

/// Creates the platform tray implementation. Conditional import keeps
/// `dart:io` out of the Web and iOS compilation units.
TrayPlatform createTrayPlatform() => impl.createTrayPlatform();
