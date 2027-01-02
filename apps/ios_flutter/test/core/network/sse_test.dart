import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/network/sse.dart';
import 'package:token_pulse/data/models/budget.dart';

void main() {
  group('SseParser', () {
    test('parses a simple event: / data: frame', () {
      final parser = SseParser();
      expect(parser.addLine('event: hello'), isNull);
      expect(parser.addLine('data: {"ok":true}'), isNull);
      final event = parser.addLine('');
      expect(event, isNotNull);
      expect(event!.event, 'hello');
      expect(event.data, '{"ok":true}');
      expect(event.id, isNull);
    });

    test('joins multiple data lines with newline and strips one leading space', () {
      final parser = SseParser();
      parser.addLine('event: usage');
      parser.addLine('data: line1');
      parser.addLine('data:  line2');
      parser.addLine('data:line3');
      final event = parser.addLine('');
      expect(event!.data, 'line1\n line2\nline3');
    });

    test('ignores comments, retry and unknown fields', () {
      final parser = SseParser();
      expect(parser.addLine(': keep-alive comment'), isNull);
      expect(parser.addLine('retry: 5000'), isNull);
      expect(parser.addLine('foo: bar'), isNull);
      expect(parser.addLine(''), isNull, reason: 'nothing pending');
      parser.addLine('data: payload');
      final event = parser.addLine('');
      expect(event!.event, 'message', reason: 'default event name');
      expect(event.data, 'payload');
    });

    test('captures id and drops ids containing NUL', () {
      final parser = SseParser();
      parser.addLine('id: 42');
      parser.addLine('event: heartbeat');
      parser.addLine('data: {}');
      expect(parser.addLine('')!.id, '42');

      parser.addLine('id: bad\u0000id');
      parser.addLine('event: heartbeat');
      parser.addLine('data: {}');
      expect(parser.addLine('')!.id, '42', reason: 'last valid id is kept');
    });

    test('dispatches several events from one stream and flushes a trailing frame', () {
      final parser = SseParser();
      final events = <SseEvent>[];
      for (final line in <String>[
        'event: hello',
        'data: {}',
        '',
        'event: usage',
        'data: {"a":1}',
        '',
        'event: heartbeat',
        'data: {}',
      ]) {
        final event = parser.addLine(line);
        if (event != null) events.add(event);
      }
      final tail = parser.flush();
      if (tail != null) events.add(tail);
      expect(events.map((e) => e.event), <String>['hello', 'usage', 'heartbeat']);
      expect(events[1].data, '{"a":1}');
    });
  });

  group('LiveStreamClient.parseEvent', () {
    test('maps known events', () {
      expect(LiveStreamClient.parseEvent(const SseEvent(event: 'hello')), isA<LiveEvent>().having((e) => e.kind, 'kind', LiveEventKind.hello));
      expect(LiveStreamClient.parseEvent(const SseEvent(event: 'heartbeat', data: '{}'))!.kind, LiveEventKind.heartbeat);
      final usage = LiveStreamClient.parseEvent(SseEvent(event: 'usage', data: jsonEncode(<String, dynamic>{
        'at': '2026-03-15T02:00:00.000Z',
        'date': '2026-03-15',
        'device_id': 'dev-macbook',
        'device_name': 'MacBook Pro 16',
        'inserted': 2,
        'deduplicated': 1,
        'harness_ids': <String>['claude-code', 'codex'],
        'summary': <String, dynamic>{
          'today_total_tokens': 128000,
          'today_estimated_cost_usd': 1.23,
          'today_event_count': 42,
        },
      })));
      expect(usage, isNotNull);
      expect(usage!.kind, LiveEventKind.usage);
      expect(usage.usage!.deviceId, 'dev-macbook');
      expect(usage.usage!.inserted, 2);
      expect(usage.usage!.deduplicated, 1);
      expect(usage.usage!.harnessIds, <String>['claude-code', 'codex']);
      expect(usage.usage!.summary!.todayTotalTokens, 128000);
      expect(usage.usage!.summary!.todayEstimatedCostUsd, 1.23);
      expect(usage.usage!.summary!.todayEventCount, 42);
    });

    test('usage events with an explicit non-usage type are ignored', () {
      expect(LiveStreamClient.parseEvent(SseEvent(event: 'usage', data: jsonEncode(<String, dynamic>{'type': 'other'}))), isNull);
      final typed = LiveStreamClient.parseEvent(SseEvent(event: 'usage', data: jsonEncode(<String, dynamic>{'type': 'usage', 'inserted': 1})));
      expect(typed!.kind, LiveEventKind.usage);
    });

    test('budget events carry the sanitized status and reject malformed payloads', () {
      final event = LiveStreamClient.parseEvent(SseEvent(event: 'budget', data: jsonEncode(<String, dynamic>{
        'type': 'budget',
        'at': '2026-03-15T02:00:00.000Z',
        'status': <String, dynamic>{
          'configured': true,
          'has_limits': true,
          'tz_offset_minutes': -420,
          'day': <String, dynamic>{
            'period': 'day',
            'spent_tokens': 320000,
            'spent_usd': 3.2,
            'token_limit': 1000000,
            'cost_limit_usd': 10,
            'used_pct': 32,
            'level': 'ok',
            'projected_tokens': 500000,
            'projected_usd': 5,
          },
          'month': <String, dynamic>{
            'period': 'month',
            'spent_tokens': 640000,
            'spent_usd': 6.4,
            'token_limit': 1000000,
            'cost_limit_usd': 10,
            'used_pct': 64,
            'level': 'warning',
          },
          'burn_rate': <String, dynamic>{
            'window_15m_tokens': 18000,
            'window_15m_tokens_per_min': 1200,
            'window_15m_usd_per_hour': 2.4,
            'window_60m_tokens': 54000,
            'window_60m_tokens_per_min': 900,
            'window_60m_usd_per_hour': 1.8,
          },
          'spike': <String, dynamic>{
            'enabled': true,
            'multiplier': 3,
            'active': false,
            'current_tokens_per_min': 1200,
            'baseline_tokens_per_min': 400,
            'ratio': 3,
          },
        },
      })));
      expect(event, isNotNull);
      expect(event!.kind, LiveEventKind.budget);
      final status = event.budgetStatus!;
      expect(status.configured, isTrue);
      expect(status.hasLimits, isTrue);
      expect(status.tzOffsetMinutes, -420);
      expect(status.day.usedPct, 32);
      expect(status.day.level, BudgetLevel.ok);
      expect(status.day.spentTokens, 320000);
      expect(status.day.costLimitUsd, 10);
      expect(status.month.usedPct, 64);
      expect(status.month.level, BudgetLevel.warning);
      expect(status.burnRate.window15mTokensPerMin, 1200);
      expect(status.burnRate.window60mUsdPerHour, 1.8);
      expect(status.spike.enabled, isTrue);
      expect(status.spike.multiplier, 3);
      expect(status.spike.active, isFalse);

      // Non-budget types, missing status and malformed JSON are dropped.
      expect(
        LiveStreamClient.parseEvent(SseEvent(event: 'budget', data: jsonEncode(<String, dynamic>{'type': 'other', 'status': <String, dynamic>{}}))),
        isNull,
      );
      expect(LiveStreamClient.parseEvent(SseEvent(event: 'budget', data: jsonEncode(<String, dynamic>{'type': 'budget'}))), isNull);
      expect(LiveStreamClient.parseEvent(const SseEvent(event: 'budget', data: 'not json')), isNull);
    });

    test('unknown event names and malformed payloads are dropped', () {
      expect(LiveStreamClient.parseEvent(const SseEvent(event: 'mystery', data: '{}')), isNull);
      expect(LiveStreamClient.parseEvent(const SseEvent(event: 'usage', data: 'not json')), isNull);
      expect(LiveStreamClient.parseEvent(const SseEvent(event: 'usage', data: '[1,2,3]')), isNull);
      expect(LiveStreamClient.parseEvent(const SseEvent(event: 'message', data: '{}')), isNull);
    });
  });

  group('LiveStreamClient.backoffDelay', () {
    test('exponential from 1s capped at 30s', () {
      expect(LiveStreamClient.backoffDelay(0), const Duration(seconds: 1));
      expect(LiveStreamClient.backoffDelay(1), const Duration(seconds: 2));
      expect(LiveStreamClient.backoffDelay(2), const Duration(seconds: 4));
      expect(LiveStreamClient.backoffDelay(3), const Duration(seconds: 8));
      expect(LiveStreamClient.backoffDelay(4), const Duration(seconds: 16));
      expect(LiveStreamClient.backoffDelay(5), const Duration(seconds: 30));
      expect(LiveStreamClient.backoffDelay(50), const Duration(seconds: 30));
    });
  });

  group('LiveStreamClient.watch (local HttpServer)', () {
    test('streams hello/usage/heartbeat, ignores unknown events and sends Bearer auth', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? auth;
      String? path;
      String? accept;
      server.listen((request) async {
        auth = request.headers.value(HttpHeaders.authorizationHeader);
        accept = request.headers.value(HttpHeaders.acceptHeader);
        path = request.uri.path;
        final response = request.response;
        response.headers.set(HttpHeaders.contentTypeHeader, 'text/event-stream');
        response.write('event: hello\n');
        response.write('data: {"status":"ok"}\n\n');
        response.write('event: usage\n');
        response.write('data: {"device_id":"dev-macbook","inserted":1,"harness_ids":["claude-code"],"summary":{"today_total_tokens":120,"today_estimated_cost_usd":0.01,"today_event_count":1}}\n\n');
        response.write('event: unknown-future-event\n');
        response.write('data: {"whatever":true}\n\n');
        response.write('event: heartbeat\n');
        response.write('data: {}\n\n');
        await response.close();
      });
      addTearDown(() => server.close(force: true));

      final client = LiveStreamClient();
      final events = await client
          .watch(baseUrl: 'http://127.0.0.1:${server.port}/api/v1', token: 'read-token')
          .take(3)
          .toList()
          .timeout(const Duration(seconds: 10));

      expect(events.map((e) => e.kind).toList(), <LiveEventKind>[LiveEventKind.hello, LiveEventKind.usage, LiveEventKind.heartbeat]);
      expect(events[1].usage!.summary!.todayTotalTokens, 120);
      expect(auth, 'Bearer read-token');
      expect(accept, 'text/event-stream');
      expect(path, '/api/v1/stream/live');
    });

    test('401 yields an unauthorized event and stops reconnecting', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        request.response.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
        request.response.write(jsonEncode(<String, dynamic>{
          'error': <String, dynamic>{'code': 'unauthorized', 'message': 'invalid read token'},
        }));
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));

      final client = LiveStreamClient();
      final events = await client
          .watch(baseUrl: 'http://127.0.0.1:${server.port}/api/v1', token: 'bad-token')
          .toList()
          .timeout(const Duration(seconds: 10));
      expect(events, hasLength(1));
      expect(events.single.kind, LiveEventKind.unauthorized);
      expect(events.single.error!.isUnauthorized, isTrue);
      expect(events.single.error!.statusCode, 401);
    });
  });
}
