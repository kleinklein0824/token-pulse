// Platform-neutral live stream API. IO platforms (iOS, Windows) use the
// `dart:io` HttpClient client; web builds use the browser EventSource client.
export 'sse_client_io.dart' if (dart.library.js_interop) 'sse_client_web.dart';
export 'sse_core.dart';
