import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/network/api_client.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/data/cache/snapshot_cache.dart';
import 'package:token_pulse/data/models/catalog.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/data/storage/project_alias_store.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';

typedef _Responder = Future<ResponseBody> Function(RequestOptions options, String? body);

class _RecordedRequest {
  _RecordedRequest(this.options, this.body);

  final RequestOptions options;
  final String? body;
}

/// Minimal [HttpClientAdapter] that records every request and replies with a
/// canned response — no real network is touched.
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.responder);

  _Responder responder;
  final List<_RecordedRequest> requests = <_RecordedRequest>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    String? body;
    if (requestStream != null) {
      final chunks = await requestStream.toList();
      body = utf8.decode(chunks.expand((chunk) => chunk).toList());
    }
    requests.add(_RecordedRequest(options, body));
    return responder(options, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? payload, {int status = 200}) => ResponseBody.fromString(
      payload == null ? '' : jsonEncode(payload),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );

class _Harness {
  _Harness._(this.adapter, this.repository, this.store, this.cache, this.prefs);

  final _FakeAdapter adapter;
  final Repository repository;
  final InMemoryConfigStore store;
  final SnapshotCache cache;
  final SharedPreferences prefs;

  List<_RecordedRequest> get requests => adapter.requests;
  _RecordedRequest get last => adapter.requests.last;
}

Future<_Harness> _buildHarness({
  AppConfig config = const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'read-token'),
  DateTime? start,
  _Responder? responder,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final now = start ?? DateTime(2026, 3, 15, 10, 0);
  final adapter = _FakeAdapter(responder ?? (options, body) async => _json(summaryJson()));
  final dio = Dio();
  dio.httpClientAdapter = adapter;
  final store = InMemoryConfigStore(config);
  final cache = SnapshotCache(prefs);
  final repository = Repository(client: ApiClient(dio: dio), configStore: store, cache: cache, clock: () => now);
  return _Harness._(adapter, repository, store, cache, prefs);
}

void main() {
  group('Repository request shape', () {
    test('fetchSummary sends GET /summary with range, tz offset, filters and Bearer token', () async {
      final h = await _buildHarness();
      final result = await h.repository.fetchSummary(
        range: '7d',
        harness: 'claude-code',
        model: 'claude-sonnet-4',
        vendor: 'anthropic',
        device: 'dev-macbook',
      );

      expect(h.requests, hasLength(1));
      final request = h.last.options;
      expect(request.method, 'GET');
      expect(request.baseUrl, 'https://example.test/api/v1');
      expect(request.path, '/summary');
      expect(request.uri.path, '/api/v1/summary');
      final tz = DateTime(2026, 3, 15, 10, 0).timeZoneOffset.inMinutes;
      expect(request.uri.queryParameters, <String, String>{
        'range': '7d',
        'tz_offset_minutes': '$tz',
        'harness': 'claude-code',
        'model': 'claude-sonnet-4',
        'vendor': 'anthropic',
        'device': 'dev-macbook',
      });
      expect(request.headers['Authorization'], 'Bearer read-token');
      expect(request.headers['Accept'], 'application/json');

      expect(result.stale, isFalse);
      expect(result.error, isNull);
      expect(result.fetchedAt, DateTime(2026, 3, 15, 10, 0));
      expect(result.data.range.preset, 'today');
      expect(result.data.totals.totalTokens, 128000);
      expect(result.data.totals.estimatedCostUsd, 1.23);
      expect(result.data.trend.hourly, hasLength(4));
    });

    test('fetchSummary omits empty filters from the query string', () async {
      final h = await _buildHarness();
      await h.repository.fetchSummary();
      final query = h.last.options.uri.queryParameters;
      expect(query.keys, unorderedEquals(<String>['range', 'tz_offset_minutes']));
      expect(query['range'], 'today');
    });

    test('fetchHarnessOverview hits /matrix/harness-overview with range and optional device', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(harnessOverviewJson(preset: '30d')));
      final result = await h.repository.fetchHarnessOverview(range: '30d', device: 'dev-macbook');
      final request = h.last.options;
      expect(request.path, '/matrix/harness-overview');
      expect(request.uri.path, '/api/v1/matrix/harness-overview');
      expect(request.uri.queryParameters['range'], '30d');
      expect(request.uri.queryParameters['device'], 'dev-macbook');
      expect(request.uri.queryParameters.containsKey('tz_offset_minutes'), isTrue);
      expect(result.data.harnesses, hasLength(3));
      expect(result.data.harnesses.first.harnessId, 'claude-code');
    });

    test('fetchModelVendors sends canonical_model, range and optional harness', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(modelVendorsJson(canonicalModel: 'claude-sonnet-4')));
      final result = await h.repository.fetchModelVendors(canonicalModel: 'claude-sonnet-4', range: '7d', harness: 'codex');
      final request = h.last.options;
      expect(request.path, '/matrix/model-vendors');
      expect(request.uri.path, '/api/v1/matrix/model-vendors');
      expect(request.uri.queryParameters['canonical_model'], 'claude-sonnet-4');
      expect(request.uri.queryParameters['range'], '7d');
      expect(request.uri.queryParameters['harness'], 'codex');
      expect(result.data.vendors, hasLength(3));
      expect(result.data.vendors[1].effectiveCostPerMtok, isNull);
    });

    test('fetchHeatmap sends year and the viewer tz offset (no range)', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(heatmapJson(year: 2026)));
      final result = await h.repository.fetchHeatmap(year: 2026);
      final request = h.last.options;
      expect(request.path, '/heatmap');
      expect(request.uri.queryParameters.keys, unorderedEquals(<String>['year', 'tz_offset_minutes']));
      expect(request.uri.queryParameters['year'], '2026');
      expect(request.uri.queryParameters['tz_offset_minutes'], isNotNull);
      expect(result.data.days, hasLength(5));
    });

    test('fetchHeatmapYears hits /heatmap/years with only the tz offset and sorts newest first', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(<String, dynamic>{'years': <int>[2023, 2024, 2026]}));
      final result = await h.repository.fetchHeatmapYears();
      final request = h.last.options;
      expect(request.method, 'GET');
      expect(request.path, '/heatmap/years');
      expect(request.baseUrl, 'https://example.test/api/v1');
      expect(request.uri.queryParameters.keys, unorderedEquals(<String>['tz_offset_minutes']));
      expect(request.uri.queryParameters['tz_offset_minutes'], '${DateTime(2026, 3, 15, 10, 0).timeZoneOffset.inMinutes}');
      expect(result.stale, isFalse);
      expect(result.data.years, <int>[2026, 2024, 2023]);
    });

    test('fetchHeatmapYears returns an empty list on unsupported endpoints without caching', () async {
      for (final status in <int>[404, 405, 501]) {
        final h = await _buildHarness(responder: (options, body) async => _json(<String, dynamic>{'error': 'unsupported'}, status: status));
        final result = await h.repository.fetchHeatmapYears();
        expect(result.data.years, isEmpty, reason: 'status $status');
        expect(result.stale, isFalse, reason: 'status $status');
        expect(result.error, isNull, reason: 'status $status');
        expect(h.cache.entryCount, 0, reason: 'status $status');
      }
    });

    test('fetchHeatmapYears isolates snapshots per timezone and rethrows supported errors', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(<String, dynamic>{'years': <int>[2024, 2026]}));
      Repository shifted() => Repository(
            client: ApiClient(dio: Dio()..httpClientAdapter = h.adapter),
            configStore: h.store,
            cache: h.cache,
            clock: () => DateTime(2026, 3, 15, 10, 0),
            timezoneOffsetMinutes: () => 480,
          );
      final online = await shifted().fetchHeatmapYears();
      expect(online.data.years, <int>[2026, 2024]);
      expect(h.last.options.uri.queryParameters['tz_offset_minutes'], '480');

      h.adapter.responder = (options, body) async => throw DioException.connectionError(requestOptions: options, reason: 'offline');
      final cached = await shifted().fetchHeatmapYears();
      expect(cached.stale, isTrue);
      expect(cached.data.years, <int>[2026, 2024]);
      final otherTz = Repository(
        client: ApiClient(dio: Dio()..httpClientAdapter = h.adapter),
        configStore: h.store,
        cache: h.cache,
        clock: () => DateTime(2026, 3, 15, 10, 0),
        timezoneOffsetMinutes: () => 60,
      );
      await expectLater(otherTz.fetchHeatmapYears(), throwsA(isA<ApiException>()));

      h.adapter.responder = (options, body) async => _json(<String, dynamic>{'error': 'unauthorized'}, status: 401);
      await expectLater(
        otherTz.fetchHeatmapYears(),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)),
      );
    });

    test('fetchSummary sends from/to only for custom ranges and keys snapshots by date window', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(summaryJson(preset: 'custom')));
      final first = await h.repository.fetchSummary(
        range: 'custom',
        from: '2026-03-01',
        to: '2026-03-15',
        harness: 'codex',
      );
      expect(h.last.options.uri.queryParameters.keys, unorderedEquals(<String>['range', 'tz_offset_minutes', 'from', 'to', 'harness']));
      expect(h.last.options.uri.queryParameters['range'], 'custom');
      expect(h.last.options.uri.queryParameters['from'], '2026-03-01');
      expect(h.last.options.uri.queryParameters['to'], '2026-03-15');
      expect(first.stale, isFalse);

      await h.repository.fetchSummary(
        range: 'custom',
        from: '2026-03-01',
        to: '2026-03-16',
        harness: 'codex',
      );
      expect(h.cache.entryCount, 2, reason: 'different date windows must not share a snapshot');

      final preset = await h.repository.fetchSummary(range: '7d', from: '2026-03-01', to: '2026-03-15');
      expect(h.last.options.uri.queryParameters.keys, unorderedEquals(<String>['range', 'tz_offset_minutes']));
      expect(preset.stale, isFalse);
    });

    test('custom summary snapshots stay isolated when offline', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(summaryJson(preset: 'custom')));
      await h.repository.fetchSummary(range: 'custom', from: '2026-03-01', to: '2026-03-15');
      h.adapter.responder = (options, body) async => throw DioException.connectionError(requestOptions: options, reason: 'offline');

      final cached = await h.repository.fetchSummary(range: 'custom', from: '2026-03-01', to: '2026-03-15');
      expect(cached.stale, isTrue);
      await expectLater(
        h.repository.fetchSummary(range: 'custom', from: '2026-03-02', to: '2026-03-15'),
        throwsA(isA<ApiException>()),
        reason: 'a different date window must not reuse the cached snapshot',
      );
    });

    test('timezone-bucketed snapshots are isolated per offset so stale data never crosses timezones', () async {
      final h = await _buildHarness();
      await h.repository.fetchSummary(range: 'today');
      final shifted = Repository(
        client: ApiClient(dio: Dio()..httpClientAdapter = h.adapter),
        configStore: h.store,
        cache: h.cache,
        clock: () => DateTime(2026, 3, 15, 10, 0),
        timezoneOffsetMinutes: () => 480,
      );
      final result = await shifted.fetchSummary(range: 'today');
      expect(result.stale, isFalse);
      expect(h.last.options.uri.queryParameters['tz_offset_minutes'], '480');
      expect(h.cache.entryCount, 2, reason: 'one snapshot per timezone offset');

      // Offline at +08:00 must only use the +08:00 snapshot, not the -07/-08 one.
      h.adapter.responder = (options, body) async => throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
      final offlineShifted = Repository(
        client: ApiClient(dio: Dio()..httpClientAdapter = h.adapter),
        configStore: h.store,
        cache: h.cache,
        clock: () => DateTime(2026, 3, 15, 10, 0),
        timezoneOffsetMinutes: () => 480,
      );
      final cached = await offlineShifted.fetchSummary(range: 'today');
      expect(cached.stale, isTrue);
      final offlineUnknown = Repository(
        client: ApiClient(dio: Dio()..httpClientAdapter = h.adapter),
        configStore: h.store,
        cache: h.cache,
        clock: () => DateTime(2026, 3, 15, 10, 0),
        timezoneOffsetMinutes: () => 60,
      );
      await expectLater(offlineUnknown.fetchSummary(range: 'today'), throwsA(isA<ApiException>()));
    });

    test('fetchModelOverview sends range, tz offset and filters to /matrix/model-overview', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(modelOverviewJson(preset: '7d')));
      final result = await h.repository.fetchModelOverview(
        range: '7d',
        harness: 'claude-code',
        model: 'claude-sonnet-4',
        vendor: 'anthropic',
        device: 'dev-macbook',
      );
      final request = h.last.options;
      final tz = DateTime(2026, 3, 15, 10, 0).timeZoneOffset.inMinutes;
      expect(request.method, 'GET');
      expect(request.path, '/matrix/model-overview');
      expect(request.uri.path, '/api/v1/matrix/model-overview');
      expect(request.uri.queryParameters, <String, String>{
        'range': '7d',
        'tz_offset_minutes': '$tz',
        'harness': 'claude-code',
        'model': 'claude-sonnet-4',
        'vendor': 'anthropic',
        'device': 'dev-macbook',
      });
      expect(result.data.models, hasLength(4));
      expect(result.data.models.first.canonicalModel, 'claude-sonnet-4');
      expect(result.data.models.first.vendorCount, 2);
      expect(result.data.models.first.vendors.map((v) => v.providerVendor).toList(), <String>['anthropic', 'openrouter']);
      expect(result.data.models.first.vendors.first.totalTokens, 50000);
      expect(result.data.models.first.harnesses, <String>{'claude-code', 'codex'});
      expect(result.data.overall.totalTokens, 128000);
    });

    test('fetchVendorOverview sends range, tz offset and filters to /matrix/vendor-overview', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(vendorOverviewJson(preset: '30d')));
      final result = await h.repository.fetchVendorOverview(
        range: '30d',
        harness: 'codex',
        model: 'gpt-5.2',
        vendor: 'openai',
        device: 'dev-win',
      );
      final request = h.last.options;
      final tz = DateTime(2026, 3, 15, 10, 0).timeZoneOffset.inMinutes;
      expect(request.method, 'GET');
      expect(request.path, '/matrix/vendor-overview');
      expect(request.uri.path, '/api/v1/matrix/vendor-overview');
      expect(request.uri.queryParameters, <String, String>{
        'range': '30d',
        'tz_offset_minutes': '$tz',
        'harness': 'codex',
        'model': 'gpt-5.2',
        'vendor': 'openai',
        'device': 'dev-win',
      });
      expect(result.data.vendors, hasLength(4));
      expect(result.data.vendors.first.providerVendor, 'anthropic');
      expect(result.data.vendors.first.modelCount, 2);
      expect(result.data.vendors.first.models.map((m) => m.canonicalModel).toList(), <String>['claude-sonnet-4', 'claude-opus-4']);
      expect(result.data.vendors.first.models.first.totalTokens, 50000);
      expect(result.data.vendors.first.harnesses, <String>{'claude-code'});
      expect(result.data.overall.totalTokens, 128000);
    });

    test('fetchDevices and fetchCatalog send no query parameters', () async {
      final h = await _buildHarness(responder: (options, body) async {
        if (options.path == '/devices') return _json(devicesJson());
        if (options.path == '/config/catalog') return _json(catalogJson(version: 5));
        return _json(<String, dynamic>{}, status: 404);
      });
      final devices = await h.repository.fetchDevices();
      expect(h.last.options.path, '/devices');
      expect(h.last.options.uri.hasQuery, isFalse);
      expect(devices.data.devices, hasLength(2));

      final catalog = await h.repository.fetchCatalog();
      expect(h.last.options.path, '/config/catalog');
      expect(h.last.options.uri.hasQuery, isFalse);
      expect(catalog.data.version, 5);
      expect(catalog.data.pricing.keys, contains('claude-sonnet-4'));
    });
  });

  group('Offline cache fallback', () {
    test('successful fetch is cached and served as stale with last sync time when offline', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _FakeAdapter((options, body) async => _json(summaryJson(totalTokens: 128000, estimatedCostUsd: 1.23)));
      final dio = Dio()..httpClientAdapter = adapter;
      final store = InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'read-token'));
      final cache = SnapshotCache(prefs);
      final firstFetch = DateTime(2026, 3, 15, 10, 0);
      final online = Repository(client: ApiClient(dio: dio), configStore: store, cache: cache, clock: () => firstFetch);

      final fresh = await online.fetchSummary(range: 'today');
      expect(fresh.stale, isFalse);
      expect(fresh.fetchedAt, firstFetch);
      expect(cache.entryCount, 1);

      // Go offline: connection error.
      adapter.responder = (options, body) async => throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
      final secondFetch = DateTime(2026, 3, 15, 11, 30);
      final offline = Repository(client: ApiClient(dio: dio), configStore: store, cache: cache, clock: () => secondFetch);
      final stale = await offline.fetchSummary(range: 'today');

      expect(stale.stale, isTrue);
      expect(stale.data.totals.totalTokens, 128000);
      expect(stale.data.totals.estimatedCostUsd, 1.23);
      expect(stale.fetchedAt, firstFetch, reason: 'last successful sync time, not the failed attempt');
      expect(stale.error, isNotNull);
      expect(stale.error!.kind, ApiErrorKind.network);
      expect(stale.error!.isFallbackEligible, isTrue);
    });

    test('5xx falls back to cache, 4xx does not', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _FakeAdapter((options, body) async => _json(summaryJson()));
      final dio = Dio()..httpClientAdapter = adapter;
      final store = InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'read-token'));
      final cache = SnapshotCache(prefs);
      final repository = Repository(client: ApiClient(dio: dio), configStore: store, cache: cache, clock: () => DateTime(2026, 3, 15, 10));
      await repository.fetchSummary();

      adapter.responder = (options, body) async => _json(<String, dynamic>{
            'error': <String, dynamic>{'code': 'internal_error', 'message': 'boom'},
          }, status: 500);
      final stale = await repository.fetchSummary();
      expect(stale.stale, isTrue);
      expect(stale.error!.statusCode, 500);
      expect(stale.error!.isFallbackEligible, isTrue);

      adapter.responder = (options, body) async => _json(<String, dynamic>{
            'error': <String, dynamic>{'code': 'unauthorized', 'message': 'invalid read token'},
          }, status: 401);
      await expectLater(
        repository.fetchSummary(),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
            .having((e) => e.isFallbackEligible, 'isFallbackEligible', isFalse)
            .having((e) => e.code, 'code', 'unauthorized')),
      );
    });

    test('timeouts map to ApiErrorKind.timeout and fall back to cache when available', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _FakeAdapter((options, body) async => _json(summaryJson()));
      final dio = Dio()..httpClientAdapter = adapter;
      final store = InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'read-token'));
      final cache = SnapshotCache(prefs);
      final repository = Repository(client: ApiClient(dio: dio), configStore: store, cache: cache);

      // No cache yet: the timeout surfaces.
      adapter.responder = (options, body) async => throw DioException.receiveTimeout(
            timeout: const Duration(seconds: 15),
            requestOptions: options,
          );
      await expectLater(
        repository.fetchSummary(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.timeout)
            .having((e) => e.isFallbackEligible, 'isFallbackEligible', isTrue)
            .having((e) => e.userMessage, 'userMessage', contains('请求超时'))),
      );

      // Online again → cache primed.
      adapter.responder = (options, body) async => _json(summaryJson());
      await repository.fetchSummary();

      // Send timeout now falls back to the cached snapshot.
      adapter.responder = (options, body) async => throw DioException.sendTimeout(
            timeout: const Duration(seconds: 15),
            requestOptions: options,
          );
      final stale = await repository.fetchSummary();
      expect(stale.stale, isTrue);
      expect(stale.data.totals.totalTokens, 128000);
      expect(stale.error!.kind, ApiErrorKind.timeout);
    });

    test('500 without a cached snapshot is rethrown as an http ApiException', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(<String, dynamic>{
            'error': <String, dynamic>{'code': 'internal_error', 'message': 'database unavailable'},
          }, status: 500));
      await expectLater(
        h.repository.fetchDevices(),
        throwsA(isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.http)
            .having((e) => e.statusCode, 'statusCode', 500)
            .having((e) => e.code, 'code', 'internal_error')
            .having((e) => e.message, 'message', 'database unavailable')),
      );
    });

    test('401 without cache is thrown with a helpful user message', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(<String, dynamic>{
            'error': <String, dynamic>{'code': 'unauthorized', 'message': 'missing bearer token'},
          }, status: 401));
      await expectLater(
        h.repository.fetchHarnessOverview(),
        throwsA(isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
            .having((e) => e.userMessage, 'userMessage', contains('Read Token'))),
      );
    });

    test('empty 200 body maps to a parse_error ApiException', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(null));
      await expectLater(
        h.repository.fetchSummary(),
        throwsA(isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.parse)),
      );
    });

    test('unconfigured repository throws not_configured without issuing a request', () async {
      final h = await _buildHarness(config: const AppConfig());
      await expectLater(
        h.repository.fetchSummary(),
        throwsA(isA<ApiException>()
            .having((e) => e.code, 'code', 'not_configured')
            .having((e) => e.kind, 'kind', ApiErrorKind.configuration)),
      );
      expect(h.requests, isEmpty);
    });

    test('cache snapshots never contain the Read Token', () async {
      final h = await _buildHarness();
      await h.repository.fetchSummary();
      await h.repository.fetchDevices();
      for (final key in h.prefs.getKeys()) {
        final value = h.prefs.get(key);
        expect(value.toString(), isNot(contains('read-token')));
        expect(key, isNot(contains('token')));
      }
    });
  });

  group('Catalog write + validation', () {
    test('saveCatalog sends PUT /config/catalog with If-Match and strict {normalization, pricing} body', () async {
      final h = await _buildHarness(responder: (options, body) async {
        if (options.method == 'PUT') {
          final updated = catalogJson(version: 4);
          return _json(updated);
        }
        return _json(catalogJson());
      });
      final catalog = (await h.repository.fetchCatalog()).data;
      final request = CatalogUpdateRequest(normalization: catalog.normalization, pricing: catalog.pricing);
      final saved = await h.repository.saveCatalog(request: request, expectedVersion: 3);

      expect(h.last.options.method, 'PUT');
      expect(h.last.options.path, '/config/catalog');
      expect(h.last.options.headers['Authorization'], 'Bearer read-token');
      expect(h.last.options.headers['If-Match'], '"3"');
      expect(h.last.options.headers['Content-Type'], startsWith('application/json'));
      final decodedBody = jsonDecode(h.last.body!) as Map<String, dynamic>;
      expect(decodedBody.keys, unorderedEquals(<String>['normalization', 'pricing']));
      expect(decodedBody['normalization']['exact']['claude-sonnet-4-20250514']['canonical_model'], 'claude-sonnet-4');
      expect(decodedBody['normalization']['rules'], hasLength(2));
      expect(decodedBody['pricing']['claude-sonnet-4']['default']['output_per_mtok'], 15.0);
      expect(decodedBody['pricing']['claude-sonnet-4']['vendors']['openrouter']['input_per_mtok'], 3.2);
      expect(decodedBody.containsKey('version'), isFalse);

      expect(saved.stale, isFalse);
      expect(saved.data.version, 4);
      // The catalog cache is refreshed with the saved response.
      final cached = h.cache.read('catalog', CatalogConfig.fromJson);
      expect(cached, isNotNull);
      expect(cached!.data.version, 4);
    });

    test('saveCatalog surfaces 409 conflict and never falls back to cache', () async {
      final h = await _buildHarness(responder: (options, body) async {
        if (options.method == 'PUT') {
          return _json(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'conflict',
              'message': 'catalog version mismatch',
              'details': <String, dynamic>{'current_version': 5},
            },
          }, status: 409);
        }
        return _json(catalogJson());
      });
      // Prime the cache first so a fallback would be possible if the code tried.
      final catalog = (await h.repository.fetchCatalog()).data;
      final request = CatalogUpdateRequest(normalization: catalog.normalization, pricing: catalog.pricing);
      await expectLater(
        h.repository.saveCatalog(request: request, expectedVersion: 3),
        throwsA(isA<ApiException>()
            .having((e) => e.isConflict, 'isConflict', isTrue)
            .having((e) => e.statusCode, 'statusCode', 409)
            .having((e) => e.userMessage, 'userMessage', contains('版本冲突'))),
      );
      final cached = h.cache.read('catalog', CatalogConfig.fromJson);
      expect(cached!.data.version, 3, reason: 'cache must keep the old version after a rejected write');
    });

    test('validateConfig calls GET /devices with the candidate base URL and token', () async {
      final h = await _buildHarness(responder: (options, body) async {
        if (options.path == '/devices') return _json(devicesJson());
        return _json(<String, dynamic>{}, status: 404);
      });
      const candidate = AppConfig(baseUrl: 'https://candidate.example/api/v1', readToken: 'candidate-token');
      await h.repository.validateConfig(candidate);

      expect(h.requests, hasLength(1));
      final request = h.last.options;
      expect(request.method, 'GET');
      expect(request.baseUrl, 'https://candidate.example/api/v1');
      expect(request.path, '/devices');
      expect(request.headers['Authorization'], 'Bearer candidate-token');
      expect(h.cache.entryCount, 0, reason: 'validation must not write cache');
    });

    test('validateConfig throws on 401 and on incomplete config', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(<String, dynamic>{
            'error': <String, dynamic>{'code': 'unauthorized', 'message': 'bad token'},
          }, status: 401));
      await expectLater(
        h.repository.validateConfig(const AppConfig(baseUrl: 'https://candidate.example/api/v1', readToken: 'bad')),
        throwsA(isA<ApiException>().having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)),
      );
      await expectLater(
        h.repository.validateConfig(const AppConfig(baseUrl: 'https://candidate.example/api/v1', readToken: '')),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'not_configured')),
      );
    });

    test('clearCache removes every snapshot but keeps other preferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{'unrelated_key': 'keep me'});
      final prefs = await SharedPreferences.getInstance();
      final adapter = _FakeAdapter((options, body) async => _json(devicesJson()));
      final dio = Dio()..httpClientAdapter = adapter;
      final repository = Repository(
        client: ApiClient(dio: dio),
        configStore: InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'read-token')),
        cache: SnapshotCache(prefs),
      );
      await repository.fetchDevices();
      expect(repository.cache.entryCount, 1);
      final removed = await repository.clearCache();
      expect(removed, 1);
      expect(repository.cache.entryCount, 0);
      expect(prefs.getString('unrelated_key'), 'keep me');
    });

    test('fetchProjects sends GET /matrix/projects with range, tz offset, device and limit', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(projectsJson()));
      final result = await h.repository.fetchProjects(range: '7d', device: 'dev-macbook', limit: 5);

      expect(h.requests, hasLength(1));
      final request = h.last.options;
      expect(request.method, 'GET');
      expect(request.path, '/matrix/projects');
      final tz = DateTime(2026, 3, 15, 10, 0).timeZoneOffset.inMinutes;
      expect(request.uri.queryParameters, <String, String>{
        'range': '7d',
        'tz_offset_minutes': '$tz',
        'device': 'dev-macbook',
        'limit': '5',
      });
      expect(request.headers['Authorization'], 'Bearer read-token');
      expect(result.stale, isFalse);
      expect(result.data.totalProjects, 3);
      expect(result.data.projects, hasLength(3));
      final first = result.data.projects.first;
      expect(first.projectHash, 'a3f9c1${'0' * 58}');
      expect(first.shortLabel, 'PRJ · a3f9c1');
      expect(first.anonymousLabel, 'PRJ · a3f9c1');
      expect(first.totalTokens, 76800);
      expect(first.estimatedCostUsd, 0.9);
      expect(first.cacheHitRate, 0.64);
      expect(first.cacheSavingsUsd, 0.55);
      expect(first.eventCount, 28);
      expect(first.sessionCount, 5);
      expect(first.avgTokensPerCall, 2742.857143);
      expect(first.avgTokensPerSession, 15360);
      expect(first.primaryHarness, 'claude-code');
      expect(first.primaryModel, 'claude-sonnet-4');
      expect(first.primaryVendor, 'anthropic');
      expect(first.tokenShare, 0.6);
      final cachedKey = '${AppConstants.cacheKeyPrefix}projects:7d:dev-macbook:5@tz$tz';
      expect(h.prefs.getString(cachedKey), isNotNull);
    });

    test('local project aliases are never sent over the network or stored in cached snapshots', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(projectsJson()));
      final aliases = ProjectAliasStore(h.prefs);
      final hashA = 'a3f9c1${'0' * 58}';
      final hashB = 'b7d2e4${'0' * 58}';
      const aliasA = '个人博客重构';
      const aliasB = '内部实验-秘密';
      await aliases.setAlias(hashA, aliasA);
      await aliases.setAlias(hashB, aliasB);

      await h.repository.fetchProjects(range: 'today');
      final request = h.last.options;
      final wire = <String>[
        request.uri.toString(),
        ...request.uri.queryParameters.entries.map((e) => '${e.key}=${e.value}'),
        ...request.headers.entries.map((e) => '${e.key}: ${e.value}'),
        request.data?.toString() ?? '',
      ].join('\n');
      expect(wire, isNot(contains(aliasA)));
      expect(wire, isNot(contains(aliasB)));
      expect(wire, isNot(contains(Uri.encodeComponent(aliasA))));
      expect(request.uri.queryParameters.keys, <String>['range', 'tz_offset_minutes', 'limit']);

      // Every persisted preference except the dedicated local alias key must be free of aliases.
      for (final key in h.prefs.getKeys()) {
        final value = h.prefs.get(key)?.toString() ?? '';
        if (key == AppConstants.uiProjectAliasesKey) {
          expect(value, contains(aliasA));
        } else {
          expect(value, isNot(contains(aliasA)), reason: key);
          expect(value, isNot(contains(aliasB)), reason: key);
          expect(value, isNot(contains('project_alias')), reason: key);
        }
      }

      // Clearing snapshots keeps the local-only aliases.
      await h.repository.clearCache();
      expect(aliases.aliasFor(hashA), aliasA);
      expect(aliases.aliasFor(hashB), aliasB);
    });

    test('fetchProjects falls back to the cached snapshot when the server is unreachable', () async {
      final h = await _buildHarness(responder: (options, body) async => _json(projectsJson()));
      final online = await h.repository.fetchProjects();
      expect(online.stale, isFalse);

      h.adapter.responder = (options, body) async => _json(<String, dynamic>{'error': <String, dynamic>{'code': 'internal_error', 'message': 'boom'}}, status: 500);
      final offline = await h.repository.fetchProjects();
      expect(offline.stale, isTrue);
      expect(offline.data.projects, hasLength(3));
      expect(offline.data.projects.first.anonymousLabel, 'PRJ · a3f9c1');
      expect(offline.error, isNotNull);
    });
  });
}
