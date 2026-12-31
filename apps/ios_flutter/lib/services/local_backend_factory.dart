import 'local_backend.dart';
import 'local_backend_stub.dart' if (dart.library.io) 'local_backend_io_factory.dart' as impl;

/// Creates the desktop backend supervisor where a process can be spawned;
/// returns a no-op supervisor on web. On iOS/Android it is also a no-op.
LocalBackendSupervisor createLocalBackendSupervisor() => impl.createLocalBackendSupervisor();
