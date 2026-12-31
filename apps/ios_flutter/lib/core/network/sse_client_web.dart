import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../errors/api_exception.dart';
import 'sse_core.dart';

/// Browser SSE client for `/stream/live`.
///
/// Browsers' [EventSource] cannot attach an Authorization header, so this
/// implementation uses the server-supported `?token=` query parameter for
/// this single endpoint (DESIGN §9.5.9). The server's access log must never
/// record the query token. Reconnects are managed here (not by EventSource)
/// so the UI receives the same `reconnecting` events with exponential backoff.
class LiveStreamClient {
  const LiveStreamClient();

  /// 1s, 2s, 4s ... capped at [AppConstants.sseMaxBackoff].
  static Duration backoffDelay(int attempt) => liveBackoffDelay(attempt);

  /// Convert a raw SSE frame into a [LiveEvent]; unknown names return null.
  static LiveEvent? parseEvent(SseEvent raw) => parseLiveSseFrame(raw);

  Stream<LiveEvent> watch({required String baseUrl, required String token}) async* {
    var attempt = 0;
    while (true) {
      var receivedAny = false;
      web.EventSource? source;
      final controller = StreamController<LiveEvent>();
      var failed = false;
      try {
        final base = Uri.parse('$baseUrl/stream/live');
        final params = <String, String>{...base.queryParameters};
        if (token.isNotEmpty) params['token'] = token;
        final uri = base.replace(queryParameters: params);
        source = web.EventSource(uri.toString());
        void listen(String name) {
          source!.addEventListener(
            name,
            ((web.Event event) {
              final raw = (event as web.MessageEvent).data;
              final data = raw == null ? '' : (raw.dartify() as String? ?? raw.toString());
              final live = parseLiveSseFrame(SseEvent(event: name, data: data));
              if (live == null || controller.isClosed) return;
              receivedAny = true;
              attempt = 0;
              controller.add(live);
            }).toJS,
          );
        }

        for (final name in const <String>['hello', 'usage', 'heartbeat']) {
          listen(name);
        }
        source.addEventListener(
          'error',
          ((web.Event _) {
            if (failed || controller.isClosed) return;
            failed = true;
            controller.addError(const ApiException(code: 'stream_error', message: 'SSE connection failed', kind: ApiErrorKind.network));
          }).toJS,
        );
        await for (final event in controller.stream) {
          yield event;
        }
      } on ApiException catch (error) {
        yield LiveEvent(LiveEventKind.error, error: error);
      } catch (error) {
        yield LiveEvent(LiveEventKind.error, error: ApiException(code: 'stream_error', message: '$error', kind: ApiErrorKind.network));
      } finally {
        source?.close();
        await controller.close();
      }
      if (receivedAny) attempt = 0;
      final delay = liveBackoffDelay(attempt);
      attempt += 1;
      yield LiveEvent(LiveEventKind.reconnecting, retryIn: delay);
      await Future<void>.delayed(delay);
    }
  }
}
