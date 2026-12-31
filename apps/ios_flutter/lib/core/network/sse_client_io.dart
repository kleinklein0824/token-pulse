import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../constants/app_constants.dart';
import '../errors/api_exception.dart';
import 'sse_core.dart';

/// Long-lived SSE client for `/stream/live` with exponential backoff reconnect.
/// This IO implementation is used by iOS and Windows; the web build swaps in
/// `sse_client_web.dart` through a conditional export in `sse.dart`.
class LiveStreamClient {
  LiveStreamClient({HttpClient Function()? httpClientFactory}) : _factory = httpClientFactory ?? HttpClient.new;

  final HttpClient Function() _factory;

  /// Connects and reconnects forever until the subscription is cancelled.
  /// 401/403 stop the loop (the settings page must fix the token first).
  Stream<LiveEvent> watch({required String baseUrl, required String token}) async* {
    var attempt = 0;
    while (true) {
      var receivedAny = false;
      try {
        await for (final event in _connectOnce(baseUrl: baseUrl, token: token)) {
          receivedAny = true;
          attempt = 0;
          yield event;
        }
      } on ApiException catch (error) {
        if (error.isUnauthorized || error.statusCode == 403) {
          yield LiveEvent(LiveEventKind.unauthorized, error: error);
          return;
        }
        yield LiveEvent(LiveEventKind.error, error: error);
      } catch (error) {
        yield LiveEvent(LiveEventKind.error, error: ApiException(code: 'stream_error', message: '$error', kind: ApiErrorKind.network));
      }
      if (receivedAny) attempt = 0;
      final delay = liveBackoffDelay(attempt);
      attempt += 1;
      yield LiveEvent(LiveEventKind.reconnecting, retryIn: delay);
      await Future<void>.delayed(delay);
    }
  }

  /// 1s, 2s, 4s ... capped at [AppConstants.sseMaxBackoff].
  static Duration backoffDelay(int attempt) => liveBackoffDelay(attempt);

  /// Convert a raw SSE frame into a [LiveEvent]; unknown names return null.
  static LiveEvent? parseEvent(SseEvent raw) => parseLiveSseFrame(raw);

  Stream<LiveEvent> _connectOnce({required String baseUrl, required String token}) async* {
    final client = _factory();
    client.connectionTimeout = AppConstants.requestTimeout;
    try {
      final uri = Uri.parse('$baseUrl/stream/live');
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      if (token.isNotEmpty) request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close();
      if (response.statusCode != 200) {
        final body = await response.transform(utf8.decoder).join();
        throw liveErrorFromBody(response.statusCode, body);
      }
      final parser = SseParser();
      await for (final line in response.transform(utf8.decoder).transform(const LineSplitter())) {
        final frame = parser.addLine(line);
        if (frame == null) continue;
        final event = parseLiveSseFrame(frame);
        if (event != null) yield event;
      }
      final tail = parser.flush();
      if (tail != null) {
        final event = parseLiveSseFrame(tail);
        if (event != null) yield event;
      }
    } on SocketException catch (error) {
      throw ApiException(code: 'network_error', message: error.message, kind: ApiErrorKind.network);
    } on HttpException catch (error) {
      throw ApiException(code: 'network_error', message: error.message, kind: ApiErrorKind.network);
    } on TimeoutException catch (error) {
      throw ApiException(code: 'timeout', message: error.message ?? 'Request timed out', kind: ApiErrorKind.timeout);
    } finally {
      client.close(force: true);
    }
  }
}
