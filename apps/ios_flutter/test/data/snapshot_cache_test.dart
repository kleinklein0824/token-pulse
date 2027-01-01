import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_pulse/data/cache/snapshot_cache.dart';
import 'package:token_pulse/data/models/devices.dart';
import 'package:token_pulse/data/models/summary.dart';

import '../helpers/fixtures.dart';

void main() {
  late SharedPreferences prefs;
  late SnapshotCache cache;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    prefs = await SharedPreferences.getInstance();
    cache = SnapshotCache(prefs);
  });

  test('write + read round-trips data and the local fetched time', () async {
    final fetchedAt = DateTime(2026, 3, 15, 10, 30);
    await cache.write(CacheKeys.summary('today'), summaryJson(), fetchedAt: fetchedAt);

    final snapshot = cache.read<SummaryResponse>(CacheKeys.summary('today'), SummaryResponse.fromJson);
    expect(snapshot, isNotNull);
    expect(snapshot!.data.totals.totalTokens, 128000);
    expect(snapshot.data.trend.hourly, hasLength(4));
    expect(snapshot.fetchedAt.isUtc, isFalse);
    expect(snapshot.fetchedAt.isAtSameMomentAs(fetchedAt), isTrue);
    expect(cache.entryCount, 1);
  });

  test('cache keys are stable and include filters', () {
    expect(CacheKeys.summary('today'), 'summary:today:*:*:*:*');
    expect(CacheKeys.summary('7d', harness: 'codex', device: 'dev-1'), 'summary:7d:codex:*:*:dev-1');
    expect(CacheKeys.harnessOverview('30d', device: 'dev-1'), 'harness_overview:30d:dev-1');
    expect(CacheKeys.modelVendors('claude-sonnet-4', 'today', harness: 'codex'), 'model_vendors:claude-sonnet-4:today:codex:*');
    expect(CacheKeys.heatmap(2026), 'heatmap:2026:*:*:*:*');
    expect(CacheKeys.heatmapYears, 'heatmap_years');
    expect(CacheKeys.devices, 'devices');
    expect(CacheKeys.catalog, 'catalog');
    // Different ranges / filters must never collide.
    expect(CacheKeys.summary('today'), isNot(CacheKeys.summary('7d')));
    // Custom date bounds must never collide with each other or bare presets.
    expect(
      CacheKeys.summary('custom', from: '2026-03-01', to: '2026-03-15'),
      'summary:custom:*:*:*:*:from=2026-03-01:to=2026-03-15',
    );
    expect(
      CacheKeys.summary('custom', from: '2026-03-01', to: '2026-03-15'),
      isNot(CacheKeys.summary('custom', from: '2026-03-01', to: '2026-03-16')),
    );
    expect(CacheKeys.summary('custom', from: '2026-03-01'), 'summary:custom:*:*:*:*:from=2026-03-01:to=');
    expect(CacheKeys.summary('7d', from: '2026-03-01'), isNot('summary:7d:*:*:*:*'));
  });

  test('read returns null for missing entries', () {
    expect(cache.read<SummaryResponse>('missing', SummaryResponse.fromJson), isNull);
  });

  test('read ignores corrupted JSON and wrong shapes instead of throwing', () async {
    await prefs.setString('tp_cache_v1_devices', '{not json');
    expect(cache.read<DevicesResponse>(CacheKeys.devices, DevicesResponse.fromJson), isNull);

    await prefs.setString('tp_cache_v1_devices', jsonEncode(<String, dynamic>{'fetched_at': 'not-a-date', 'data': <String, dynamic>{}}));
    expect(cache.read<DevicesResponse>(CacheKeys.devices, DevicesResponse.fromJson), isNull);

    await prefs.setString('tp_cache_v1_devices', jsonEncode(<String, dynamic>{'fetched_at': '2026-03-15T10:00:00Z', 'data': 'oops'}));
    expect(cache.read<DevicesResponse>(CacheKeys.devices, DevicesResponse.fromJson), isNull);

    await prefs.setString('tp_cache_v1_devices', jsonEncode(<dynamic>['not', 'a', 'map']));
    expect(cache.read<DevicesResponse>(CacheKeys.devices, DevicesResponse.fromJson), isNull);
  });

  test('read returns null when the parser throws', () async {
    await prefs.setString('tp_cache_v1_devices', jsonEncode(<String, dynamic>{'fetched_at': '2026-03-15T10:00:00Z', 'data': <String, dynamic>{}}));
    DevicesResponse throwingParser(Map<String, dynamic> json) => throw const FormatException('boom');
    expect(cache.read<DevicesResponse>(CacheKeys.devices, throwingParser), isNull);
  });

  test('remove deletes one entry', () async {
    await cache.write(CacheKeys.devices, devicesJson());
    await cache.write(CacheKeys.catalog, catalogJson());
    expect(cache.entryCount, 2);
    await cache.remove(CacheKeys.devices);
    expect(cache.read<DevicesResponse>(CacheKeys.devices, DevicesResponse.fromJson), isNull);
    expect(cache.read<int>('catalog', (json) => json['version'] as int)?.data, 3);
  });

  test('clear removes only TokenPulse snapshots and returns the count', () async {
    await prefs.setString('unrelated', 'keep');
    await prefs.setString('tp_ui_range', '7d');
    await cache.write(CacheKeys.devices, devicesJson());
    await cache.write(CacheKeys.catalog, catalogJson());
    await cache.write(CacheKeys.summary('today'), summaryJson());
    expect(cache.entryCount, 3);

    final removed = await cache.clear();
    expect(removed, 3);
    expect(cache.entryCount, 0);
    expect(prefs.getString('unrelated'), 'keep');
    expect(prefs.getString('tp_ui_range'), '7d');
  });
}
