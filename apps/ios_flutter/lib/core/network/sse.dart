import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../constants/app_constants.dart';
import '../errors/api_exception.dart';

/// One Server-Sent Event frame (`event:` + `data:` lines, dispatched on a blank line).
class SseEvent {
  const SseEvent({this.event = 'message', this.data = '', this.id});

  final String event;
  final String data;
  final String? id;
}

/// Incremental SSE parser following the event-stream grammar closely enough
/// for the TokenPulse live stream: comments are ignored, multiple `data:`
/// lines are joined with `\n`, unknown fields are ignored.
class SseParser {
  String? _event;
  String? _id;
  final List<String> _data = <String>[];

  /// Feed one line (without line terminator). Returns a completed event when
  /// the line is blank and at least one field is pending.
  SseEvent? addLine(String line) {
    if (line.isEmpty) return _dispatch();
    if (line.startsWith(':')) return null;
    final colon = line.indexOf(':');
    final field = colon == -1 ? line : line.substring(0, colon);
    var value = colon == -1 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    switch (field) {
      case 'event':
        _event = value;
      case 'data':
        _data.add(value);
      case 'id':
        if (!value.contains('\u0000')) _id = value;
      case 'retry':
        break;
      default:
        break;
    }
    return null;
  }

  /// Flush a trailing frame at end of stream.
  SseEvent? flush() => _dispatch();

  SseEvent? _dispatch() {
    if (_data.isEmpty && _event == null) return null;
    final event = SseEvent(event: _event ?? 'message', data: _data.join('\n'), id: _id);
    _event = null;
    _data.clear();
    return event;
  }
}

/// Summary block attached to a `usage` SSE event.
class LiveUsageSummary {
  const LiveUsageSummary({
    required this.todayTotalTokens,
    required this.todayEstimatedCostUsd,
    required this.todayEventCount,
  });

  final int todayTotalTokens;
  final double todayEstimatedCostUsd;
  final int todayEventCount;

  factory LiveUsageSummary.fromJson(Map<String, dynamic> json) => LiveUsageSummary(
      todayTotalTokens: (json['today_total_tokens'] as num?)?.toInt() ?? 0,
      todayEstimatedCostUsd: (json['today_estimated_cost_usd'] as num?)?.toDouble() ?? 0,
      todayEventCount: (json['today_event_count'] as num?)?.toInt() ?? 0,
    );
}

/// Payload of the server `usage` event.
class LiveUsageEvent {
  const LiveUsageEvent({
    this.at,
    this.date,
    this.deviceId,
    this.deviceName,
    this.inserted = 0,
    this.deduplicated = 0,
    this.harnessIds = const <String>[],
    this.summary,
  });

  final DateTime? at;
  final String? date;
  final String? deviceId;
  final String? deviceName;
  final int inserted;
  final int deduplicated;
  final List<String> harnessIds;
  final LiveUsageSummary? summary;

  factory LiveUsageEvent.fromJson(Map<String, dynamic> json) {
    final rawAt = json['at'];
    final summary = json['summary'];
    return LiveUsageEvent(
      at: rawAt is String ? DateTime.tryParse(rawAt)?.toLocal() : null,
      date: json['date'] as String?,
      deviceId: json['device_id'] as String?,
      deviceName: json['device_name'] as String?,
      inserted: (json['inserted'] as num?)?.toInt() ?? 0,
      deduplicated: (json['deduplicated'] as num?)?.toInt() ?? 0,
      harnessIds: (json['harness_ids'] as List<dynamic>?)?.whereType<String>().toList(growable: false) ?? const <String>[],
      summary: summary is Map<String, dynamic> ? LiveUsageSummary.fromJson(summary) : null,
    );
  }
}

enum LiveEventKind { hello, usage, heartbeat, reconnecting, unauthorized, error }

/// Event surfaced to the UI layer. Unknown SSE event names are dropped.
class LiveEvent {
  const LiveEvent(this.kind, {this.usage, this.error, this.retryIn});

  final LiveEventKind kind;
  final LiveUsageEvent? usage;
  final ApiException? error;
  final Duration? retryIn;
}

/// Long-lived SSE client for `/stream/live` with exponential backoff reconnect.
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
      final delay = backoffDelay(attempt);
      attempt += 1;
      yield LiveEvent(LiveEventKind.reconnecting, retryIn: delay);
      await Future<void>.delayed(delay);
    }
  }

  /// 1s, 2s, 4s ... capped at [AppConstants.sseMaxBackoff].
  static Duration backoffDelay(int attempt) {
    final factor = 1 << attempt.clamp(0, 10);
    final ms = AppConstants.sseInitialBackoff.inMilliseconds * factor;
    final capped = ms > AppConstants.sseMaxBackoff.inMilliseconds ? AppConstants.sseMaxBackoff.inMilliseconds : ms;
    return Duration(milliseconds: capped);
  }

  /// Convert a raw SSE frame into a [LiveEvent]; unknown names return null.
  static LiveEvent? parseEvent(SseEvent raw) {
    switch (raw.event) {
      case 'hello':
        return const LiveEvent(LiveEventKind.hello);
      case 'heartbeat':
        return const LiveEvent(LiveEventKind.heartbeat);
      case 'usage':
        try {
          final decoded = jsonDecode(raw.data);
          if (decoded is! Map<String, dynamic>) return null;
          if (decoded['type'] != null && decoded['type'] != 'usage') return null;
          return LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent.fromJson(decoded));
        } catch (_) {
          return null;
        }
      default:
        return null;
    }
  }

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
        throw _errorFromBody(response.statusCode, body);
      }
      final parser = SseParser();
      await for (final line in response.transform(utf8.decoder).transform(const LineSplitter())) {
        final frame = parser.addLine(line);
        if (frame == null) continue;
        final event = parseEvent(frame);
        if (event != null) yield event;
      }
      final tail = parser.flush();
      if (tail != null) {
        final event = parseEvent(tail);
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

  static ApiException _errorFromBody(int status, String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is Map) {
        final err = decoded['error'] as Map;
        final code = err['code'];
        final message = err['message'];
        return ApiException(
          code: code is String ? code : 'http_error',
          message: message is String ? message : 'HTTP $status',
          statusCode: status,
          kind: ApiErrorKind.http,
        );
      }
    } catch (_) {
      // Non-JSON body.
    }
    return ApiException(code: status == 401 ? 'unauthorized' : 'http_error', message: 'HTTP $status', statusCode: status, kind: ApiErrorKind.http);
  }
}
