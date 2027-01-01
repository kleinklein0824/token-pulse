import 'package:flutter/foundation.dart' show kIsWeb;

import 'local_backend.dart';
import 'local_backend_web.dart';

bool _isLoopbackHost(String host) {
  final normalized = host.toLowerCase();
  return normalized == 'localhost' || normalized == '127.0.0.1' || normalized == '::1' || normalized == '[::1]';
}

/// On web, only a page served from loopback can talk to the local launcher
/// helper. Remote web builds and mobile shells stay no-op.
LocalBackendSupervisor createLocalBackendSupervisor() {
  if (kIsWeb && _isLoopbackHost(Uri.base.host)) {
    return WebLocalBackendSupervisor();
  }
  return NoopLocalBackendSupervisor();
}
