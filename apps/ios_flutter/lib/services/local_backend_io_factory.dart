import 'dart:io';

import 'local_backend.dart';
import 'local_backend_io.dart';

LocalBackendSupervisor createLocalBackendSupervisor() {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    return IoLocalBackendSupervisor();
  }
  return NoopLocalBackendSupervisor();
}
