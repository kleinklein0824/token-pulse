import '../core/errors/api_exception.dart';
import '../core/network/api_client.dart';
import '../core/storage/config_store.dart';
import 'models/local_lan.dart';
import 'cache/snapshot_cache.dart';
import 'models/budget.dart';
import 'models/catalog.dart';
import 'models/devices.dart';
import 'models/harness_overview.dart';
import 'models/heatmap.dart';
import 'models/model_overview.dart';
import 'models/model_vendors.dart';
import 'models/projects.dart';
import 'models/summary.dart';

/// Result of a repository call. [stale] is true when the network failed and a
/// previously cached snapshot was returned instead; [error] then carries the
/// failure so the UI can show an offline banner while keeping the data.
class RepositoryResult<T> {
  const RepositoryResult({
    required this.data,
    required this.stale,
    required this.fetchedAt,
    this.error,
  });

  final T data;
  final bool stale;
  final DateTime fetchedAt;
  final ApiException? error;

  RepositoryResult<T> copyWith({
    T? data,
    bool? stale,
    DateTime? fetchedAt,
    ApiException? error,
  }) => RepositoryResult<T>(
    data: data ?? this.data,
    stale: stale ?? this.stale,
    fetchedAt: fetchedAt ?? this.fetchedAt,
    error: error ?? this.error,
  );
}

/// Data access layer: talks to the TokenPulse API, persists every successful
/// response as a snapshot and falls back to the cache when offline.
class Repository {
  Repository({
    required this._client,
    required this._configStore,
    required this._cache,
    DateTime Function()? clock,
    int Function()? timezoneOffsetMinutes,
  }) : _clock = clock ?? DateTime.now,
       _tzOverride = timezoneOffsetMinutes;

  final ApiClient _client;
  final ConfigStore _configStore;
  final SnapshotCache _cache;
  final DateTime Function() _clock;
  final int Function()? _tzOverride;

  SnapshotCache get cache => _cache;

  int get _tzOffsetMinutes =>
      _tzOverride?.call() ?? _clock().timeZoneOffset.inMinutes;

  /// Time-bucketed responses depend on the viewer's timezone; keep separate
  /// snapshots per offset so a timezone/VPN switch never falls back to data
  /// grouped by the previous offset.
  String _tzKey(String key) => '$key@tz$_tzOffsetMinutes';

  Future<RepositoryResult<SummaryResponse>> fetchSummary({
    String range = 'today',
    String? from,
    String? to,
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) {
    // Custom ranges are identified by their date bounds: include them in both
    // the request and the cache key so different windows never share a
    // snapshot. Other presets ignore stray from/to values.
    final custom = range == 'custom';
    final fromValue = custom && from != null && from.isNotEmpty ? from : null;
    final toValue = custom && to != null && to.isNotEmpty ? to : null;
    return _load<SummaryResponse>(
      cacheKey: _tzKey(
        CacheKeys.summary(
          range,
          harness: harness,
          model: model,
          vendor: vendor,
          device: device,
          from: fromValue,
          to: toValue,
        ),
      ),
      path: '/summary',
      query: <String, dynamic>{
        'range': range,
        'tz_offset_minutes': _tzOffsetMinutes,
        'from': ?fromValue,
        'to': ?toValue,
        if (harness != null && harness.isNotEmpty) 'harness': harness,
        if (model != null && model.isNotEmpty) 'model': model,
        if (vendor != null && vendor.isNotEmpty) 'vendor': vendor,
        if (device != null && device.isNotEmpty) 'device': device,
      },
      parser: SummaryResponse.fromJson,
    );
  }

  Future<RepositoryResult<HarnessOverviewResponse>> fetchHarnessOverview({
    String range = 'today',
    String? device,
    String? from,
    String? to,
  }) {
    final custom = range == 'custom';
    final fromValue = custom && from != null && from.isNotEmpty ? from : null;
    final toValue = custom && to != null && to.isNotEmpty ? to : null;
    return _load<HarnessOverviewResponse>(
      cacheKey: _tzKey(
        CacheKeys.harnessOverview(
          range,
          device: device,
          from: fromValue,
          to: toValue,
        ),
      ),
      path: '/matrix/harness-overview',
      query: <String, dynamic>{
        'range': range,
        'tz_offset_minutes': _tzOffsetMinutes,
        if (fromValue != null) 'from': fromValue,
        if (toValue != null) 'to': toValue,
        if (device != null && device.isNotEmpty) 'device': device,
      },
      parser: HarnessOverviewResponse.fromJson,
    );
  }

  Future<RepositoryResult<ModelVendorsResponse>> fetchModelVendors({
    required String canonicalModel,
    String range = 'today',
    String? harness,
    String? device,
  }) {
    return _load<ModelVendorsResponse>(
      cacheKey: _tzKey(
        CacheKeys.modelVendors(
          canonicalModel,
          range,
          harness: harness,
          device: device,
        ),
      ),
      path: '/matrix/model-vendors',
      query: <String, dynamic>{
        'canonical_model': canonicalModel,
        'range': range,
        'tz_offset_minutes': _tzOffsetMinutes,
        if (harness != null && harness.isNotEmpty) 'harness': harness,
        if (device != null && device.isNotEmpty) 'device': device,
      },
      parser: ModelVendorsResponse.fromJson,
    );
  }

  Future<RepositoryResult<ModelOverviewResponse>> fetchModelOverview({
    String range = 'today',
    String? harness,
    String? model,
    String? vendor,
    String? device,
    String? from,
    String? to,
  }) {
    final custom = range == 'custom';
    final fromValue = custom && from != null && from.isNotEmpty ? from : null;
    final toValue = custom && to != null && to.isNotEmpty ? to : null;
    return _load<ModelOverviewResponse>(
      cacheKey: _tzKey(
        CacheKeys.modelOverview(
          range,
          harness: harness,
          model: model,
          vendor: vendor,
          device: device,
          from: fromValue,
          to: toValue,
        ),
      ),
      path: '/matrix/model-overview',
      query: <String, dynamic>{
        'range': range,
        'tz_offset_minutes': _tzOffsetMinutes,
        if (fromValue != null) 'from': fromValue,
        if (toValue != null) 'to': toValue,
        if (harness != null && harness.isNotEmpty) 'harness': harness,
        if (model != null && model.isNotEmpty) 'model': model,
        if (vendor != null && vendor.isNotEmpty) 'vendor': vendor,
        if (device != null && device.isNotEmpty) 'device': device,
      },
      parser: ModelOverviewResponse.fromJson,
    );
  }

  Future<RepositoryResult<VendorOverviewResponse>> fetchVendorOverview({
    String range = 'today',
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) {
    return _load<VendorOverviewResponse>(
      cacheKey: _tzKey(
        CacheKeys.vendorOverview(
          range,
          harness: harness,
          model: model,
          vendor: vendor,
          device: device,
        ),
      ),
      path: '/matrix/vendor-overview',
      query: <String, dynamic>{
        'range': range,
        'tz_offset_minutes': _tzOffsetMinutes,
        if (harness != null && harness.isNotEmpty) 'harness': harness,
        if (model != null && model.isNotEmpty) 'model': model,
        if (vendor != null && vendor.isNotEmpty) 'vendor': vendor,
        if (device != null && device.isNotEmpty) 'device': device,
      },
      parser: VendorOverviewResponse.fromJson,
    );
  }

  /// `/heatmap` is bucketed by the viewer's timezone and carries no `range` param.
  Future<RepositoryResult<HeatmapResponse>> fetchHeatmap({
    required int year,
    String? harness,
    String? model,
    String? vendor,
    String? device,
  }) {
    return _load<HeatmapResponse>(
      cacheKey: _tzKey(
        CacheKeys.heatmap(
          year,
          harness: harness,
          model: model,
          vendor: vendor,
          device: device,
        ),
      ),
      path: '/heatmap',
      query: <String, dynamic>{
        'year': year,
        'tz_offset_minutes': _tzOffsetMinutes,
        if (harness != null && harness.isNotEmpty) 'harness': harness,
        if (model != null && model.isNotEmpty) 'model': model,
        if (vendor != null && vendor.isNotEmpty) 'vendor': vendor,
        if (device != null && device.isNotEmpty) 'device': device,
      },
      parser: HeatmapResponse.fromJson,
    );
  }

  /// Available years for the yearly heatmap selector (`GET /heatmap/years`).
  ///
  /// Older servers that predate the endpoint answer 404/405 (or 501): that is
  /// treated as "no year list" (an empty [HeatmapYearsResponse]) so providers
  /// can degrade to local fallback years instead of surfacing an error.
  /// Other failures (auth, 5xx, network) still follow the normal snapshot
  /// fallback in [_load] and are rethrown when no snapshot exists.
  Future<RepositoryResult<HeatmapYearsResponse>> fetchHeatmapYears() async {
    try {
      return await _load<HeatmapYearsResponse>(
        cacheKey: _tzKey(CacheKeys.heatmapYears),
        path: '/heatmap/years',
        query: <String, dynamic>{'tz_offset_minutes': _tzOffsetMinutes},
        parser: HeatmapYearsResponse.fromJson,
      );
    } on ApiException catch (error) {
      if (error.kind == ApiErrorKind.http &&
          (error.statusCode == 404 ||
              error.statusCode == 405 ||
              error.statusCode == 501)) {
        return RepositoryResult<HeatmapYearsResponse>(
          data: const HeatmapYearsResponse(),
          stale: false,
          fetchedAt: _clock(),
        );
      }
      rethrow;
    }
  }

  Future<RepositoryResult<DevicesResponse>> fetchDevices() {
    return _load<DevicesResponse>(
      cacheKey: CacheKeys.devices,
      path: '/devices',
      query: null,
      parser: DevicesResponse.fromJson,
    );
  }

  /// Anonymized project ranking (`GET /matrix/projects`). Only salted hashes
  /// and aggregate counters are returned; local aliases never enter requests.
  Future<RepositoryResult<ProjectOverviewResponse>> fetchProjects({
    String range = 'today',
    String? device,
    int limit = 20,
  }) {
    return _load<ProjectOverviewResponse>(
      cacheKey: _tzKey(CacheKeys.projects(range, device: device, limit: limit)),
      path: '/matrix/projects',
      query: <String, dynamic>{
        'range': range,
        'tz_offset_minutes': _tzOffsetMinutes,
        if (device != null && device.isNotEmpty) 'device': device,
        'limit': limit,
      },
      parser: ProjectOverviewResponse.fromJson,
    );
  }

  Future<RepositoryResult<CatalogConfig>> fetchCatalog() {
    return _load<CatalogConfig>(
      cacheKey: CacheKeys.catalog,
      path: '/config/catalog',
      query: null,
      parser: CatalogConfig.fromJson,
    );
  }

  /// Read-only budget progress + burn rate (`GET /budget/status`). Never
  /// contains webhook URLs or secrets, so it is safe to cache for offline view.
  Future<RepositoryResult<BudgetStatusResponse>> fetchBudgetStatus() {
    return _load<BudgetStatusResponse>(
      cacheKey: _tzKey(CacheKeys.budgetStatus),
      path: '/budget/status',
      query: <String, dynamic>{'tz_offset_minutes': _tzOffsetMinutes},
      parser: BudgetStatusResponse.fromJson,
    );
  }

  /// Admin budget configuration + sanitized alert history. Never cached:
  /// the payload contains webhook URLs/secrets.
  Future<BudgetAdminResponse> fetchBudgetAdmin({String? adminKey}) async {
    final config = await _requireConfig();
    final json = await _client.getJson(
      baseUrl: config.baseUrl,
      token: config.readToken,
      path: '/admin/budget',
      headers: _adminHeaders(adminKey),
    );
    return _parse(json, BudgetAdminResponse.fromJson);
  }

  /// `PUT /admin/budget`; returns the saved configuration + alert history.
  Future<BudgetAdminResponse> saveBudget(
    BudgetConfig budget, {
    String? adminKey,
  }) async {
    final config = await _requireConfig();
    try {
      final json = await _client.putJson(
        baseUrl: config.baseUrl,
        token: config.readToken,
        path: '/admin/budget',
        body: budget.toJson(),
        headers: _adminHeaders(adminKey),
      );
      return _parse(json, BudgetAdminResponse.fromJson);
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(
        code: 'parse_error',
        message: 'Invalid budget payload: $error',
        kind: ApiErrorKind.parse,
      );
    }
  }

  /// Sends a test notification to a saved webhook (by id) or an unsaved draft.
  Future<BudgetTestResponse> testBudgetWebhook({
    String? webhookId,
    BudgetWebhookConfig? webhook,
    String? adminKey,
  }) async {
    final config = await _requireConfig();
    final body = <String, dynamic>{};
    if (webhook != null) {
      body['webhook'] = webhook.toJson();
    } else if (webhookId != null) {
      body['webhook_id'] = webhookId;
    }
    final json = await _client.postJson(
      baseUrl: config.baseUrl,
      token: config.readToken,
      path: '/admin/budget/test',
      body: body,
      headers: _adminHeaders(adminKey),
    );
    return _parse(json, BudgetTestResponse.fromJson);
  }

  static Map<String, String>? _adminHeaders(String? adminKey) {
    final key = adminKey?.trim() ?? '';
    if (key.isEmpty) return null;
    return <String, String>{'X-Admin-Key': key};
  }

  /// `PUT /config/catalog` with optimistic locking (`If-Match: "<version>"`).
  /// Never falls back to cache: conflicts (409) and validation errors surface.
  Future<RepositoryResult<CatalogConfig>> saveCatalog({
    required CatalogUpdateRequest request,
    required int expectedVersion,
  }) async {
    final config = await _requireConfig();
    try {
      final json = await _client.putJson(
        baseUrl: config.baseUrl,
        token: config.readToken,
        path: '/config/catalog',
        body: request.toJson(),
        headers: <String, String>{'If-Match': '"$expectedVersion"'},
      );
      final parsed = _parse(json, CatalogConfig.fromJson);
      final now = _clock();
      await _cache.write(CacheKeys.catalog, json, fetchedAt: now);
      return RepositoryResult<CatalogConfig>(
        data: parsed,
        stale: false,
        fetchedAt: now,
      );
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(
        code: 'parse_error',
        message: 'Invalid catalog payload: $error',
        kind: ApiErrorKind.parse,
      );
    }
  }

  /// Checks a candidate configuration by calling `GET /devices` directly
  /// (never falls back to cache). Throws [ApiException] when unreachable or
  /// when the Read Token is rejected.
  Future<void> validateConfig(AppConfig config) async {
    if (!config.isConfigured) {
      throw ApiException(
        code: 'not_configured',
        message: config.isLocal
            ? '尚未连接本机服务，请在设置中自动发现本机服务'
            : '尚未配置云端服务地址与 Read Token',
        kind: ApiErrorKind.configuration,
      );
    }
    final json = await _client.getJson(
      baseUrl: config.baseUrl,
      token: config.readToken,
      path: '/devices',
    );
    _parse(json, DevicesResponse.fromJson);
  }

  /// Reads the local-mode pairing + LAN state. The endpoint only answers
  /// loopback clients of the computer running `token-pulse local`.
  Future<LocalLanInfo> fetchLocalLanInfo() async {
    final config = await _requireConfig();
    final json = await _client.getJson(
      baseUrl: config.baseUrl,
      token: config.readToken,
      path: '/local/pair',
    );
    return LocalLanInfo.fromJson(json);
  }

  /// Switches LAN access of the local backend on or off (loopback-only).
  Future<LocalLanInfo> setLocalLanAccess({required bool enabled}) async {
    final config = await _requireConfig();
    final json = await _client.postJson(
      baseUrl: config.baseUrl,
      token: config.readToken,
      path: '/local/lan',
      body: <String, dynamic>{'enabled': enabled},
    );
    return LocalLanInfo.fromJson(json);
  }

  /// Deletes every cached snapshot (does not touch the secure configuration).
  Future<int> clearCache() => _cache.clear();

  Future<AppConfig> _requireConfig() async {
    final config = await _configStore.read();
    if (!config.isConfigured) {
      throw ApiException(
        code: 'not_configured',
        message: config.isLocal
            ? '尚未连接本机服务，请在设置中自动发现本机服务'
            : '尚未配置云端服务地址与 Read Token',
        kind: ApiErrorKind.configuration,
      );
    }
    return config;
  }

  Future<RepositoryResult<T>> _load<T>({
    required String cacheKey,
    required String path,
    required Map<String, dynamic>? query,
    required T Function(Map<String, dynamic>) parser,
  }) async {
    try {
      final config = await _requireConfig();
      final json = await _client.getJson(
        baseUrl: config.baseUrl,
        token: config.readToken,
        path: path,
        query: query,
      );
      final data = _parse(json, parser);
      final now = _clock();
      await _cache.write(cacheKey, json, fetchedAt: now);
      return RepositoryResult<T>(data: data, stale: false, fetchedAt: now);
    } on ApiException catch (error) {
      if (error.isFallbackEligible) {
        final cached = _cache.read<T>(cacheKey, parser);
        if (cached != null) {
          return RepositoryResult<T>(
            data: cached.data,
            stale: true,
            fetchedAt: cached.fetchedAt,
            error: error,
          );
        }
      }
      rethrow;
    }
  }

  static T _parse<T>(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) parser,
  ) {
    try {
      return parser(json);
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(
        code: 'parse_error',
        message: 'Invalid response payload: $error',
        kind: ApiErrorKind.parse,
      );
    }
  }
}
