import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/data/models/catalog.dart';
import 'package:token_pulse/data/models/common.dart';
import 'package:token_pulse/data/models/devices.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/models/heatmap.dart';
import 'package:token_pulse/data/models/model_overview.dart';
import 'package:token_pulse/data/models/model_vendors.dart';
import 'package:token_pulse/data/models/summary.dart';

import '../helpers/fixtures.dart';

void main() {
  group('Aggregates', () {
    test('parses every snake_case field', () {
      final totals = Aggregates.fromJson(aggregatesJson());
      expect(totals.totalTokens, 128000);
      expect(totals.inputTokens, 30000);
      expect(totals.outputTokens, 8000);
      expect(totals.cacheReadTokens, 60000);
      expect(totals.cacheWriteTokens, 4000);
      expect(totals.reasoningTokens, 1000);
      expect(totals.unclassifiedTokens, 0);
      expect(totals.eventCount, 42);
      expect(totals.estimatedCostUsd, 1.23);
      expect(totals.pricedEventCount, 40);
      expect(totals.cacheHitRate, 0.64);
      expect(totals.inputOutputRatio, 3.75);
      expect(totals.promptSideTokens, 30000 + 60000 + 4000);
    });

    test('missing and null fields fall back safely', () {
      final totals = Aggregates.fromJson(<String, dynamic>{'total_tokens': 10, 'cache_hit_rate': null, 'input_output_ratio': null});
      expect(totals.totalTokens, 10);
      expect(totals.inputTokens, 0);
      expect(totals.cacheHitRate, isNull);
      expect(totals.inputOutputRatio, isNull);
      expect(totals.estimatedCostUsd, 0.0);
      expect(Aggregates.zero.totalTokens, 0);
    });

    test('non-finite numeric strings never leak into aggregates', () {
      final totals = Aggregates.fromJson(<String, dynamic>{
        'total_tokens': '128000',
        'input_tokens': ' 30000 ',
        'estimated_cost_usd': 'NaN',
        'cache_hit_rate': 'Infinity',
        'input_output_ratio': '-Infinity',
      });
      expect(totals.totalTokens, 128000);
      expect(totals.inputTokens, 30000);
      expect(totals.estimatedCostUsd, 0.0);
      expect(totals.cacheHitRate, isNull);
      expect(totals.inputOutputRatio, isNull);
    });

    test('toJson round-trips with snake_case keys', () {
      final totals = Aggregates.fromJson(aggregatesJson());
      final json = totals.toJson();
      expect(json['total_tokens'], 128000);
      expect(json['input_tokens'], 30000);
      expect(json['output_tokens'], 8000);
      expect(json['cache_read_tokens'], 60000);
      expect(json['cache_write_tokens'], 4000);
      expect(json['reasoning_tokens'], 1000);
      expect(json['unclassified_tokens'], 0);
      expect(json['event_count'], 42);
      expect(json['estimated_cost_usd'], 1.23);
      expect(json['priced_event_count'], 40);
      expect(json['cache_hit_rate'], 0.64);
      expect(json['input_output_ratio'], 3.75);
      final again = Aggregates.fromJson(json);
      expect(again.toJson(), json);
    });
  });

  group('SummaryResponse', () {
    test('parses range, totals, trend and generated_at', () {
      final summary = SummaryResponse.fromJson(summaryJson());
      expect(summary.range.preset, 'today');
      expect(summary.range.fromDate, '2026-03-15');
      expect(summary.range.toDate, '2026-03-15');
      expect(summary.range.tzOffsetMinutes, 480);
      expect(summary.totals.totalTokens, 128000);
      expect(summary.totals.estimatedCostUsd, 1.23);
      expect(summary.trend.daily, hasLength(1));
      expect(summary.trend.daily.first.key, '2026-03-15');
      expect(summary.trend.hourly, hasLength(4));
      expect(summary.trend.hourly[2].key, '2026-03-15T02');
      expect(summary.trend.hourly[2].totalTokens, 9600);
      expect(summary.trend.hourly[2].cacheReadTokens, 5760);
      expect(summary.trend.hourly[2].estimatedCostUsd, 0.1);
      expect(summary.generatedAt, kGeneratedAt);
    });

    test('tolerates missing optional blocks', () {
      final summary = SummaryResponse.fromJson(<String, dynamic>{
        'range': <String, dynamic>{'preset': '7d', 'tz_offset_minutes': -480},
        'totals': <String, dynamic>{'total_tokens': 5},
      });
      expect(summary.range.preset, '7d');
      expect(summary.range.fromDate, isNull);
      expect(summary.range.tzOffsetMinutes, -480);
      expect(summary.totals.totalTokens, 5);
      expect(summary.trend.daily, isEmpty);
      expect(summary.trend.hourly, isEmpty);
      expect(summary.generatedAt, isNull);
    });

    test('toJson keeps snake_case keys', () {
      final json = SummaryResponse.fromJson(summaryJson()).toJson();
      expect(json['range']['preset'], 'today');
      expect(json['range']['tz_offset_minutes'], 480);
      expect(json['totals']['total_tokens'], 128000);
      expect(json['trend']['hourly'], hasLength(4));
      expect(json['generated_at'], kGeneratedAt);
    });
  });

  group('HarnessOverviewResponse', () {
    test('parses overall, harnesses, models and vendors', () {
      final overview = HarnessOverviewResponse.fromJson(harnessOverviewJson());
      expect(overview.range.preset, 'today');
      expect(overview.overall.totalTokens, 128000);
      expect(overview.harnesses, hasLength(3));

      final claude = overview.harnesses.first;
      expect(claude.harnessId, 'claude-code');
      expect(claude.totalTokens, 76800);
      expect(claude.tokenShare, 0.6);
      expect(claude.cacheHitRate, 0.64);
      expect(claude.models, hasLength(2));
      expect(claude.models.first.canonicalModel, 'claude-sonnet-4');
      expect(claude.models.first.modelFamily, 'claude');
      expect(claude.models.first.totalTokens, 50000);
      expect(claude.models.first.tokenShare, 0.65);
      expect(claude.vendors, hasLength(1));
      expect(claude.vendors.first.providerVendor, 'anthropic');
      expect(claude.vendors.first.providerType, 'official');

      final codex = overview.harnesses[1];
      expect(codex.vendors.map((v) => v.providerType), <String>['official', 'aggregator']);
      expect(overview.generatedAt, kGeneratedAt);
    });

    test('missing provider_type defaults to unknown and empty lists are safe', () {
      final overview = HarnessOverviewResponse.fromJson(<String, dynamic>{
        'range': <String, dynamic>{'preset': 'today', 'tz_offset_minutes': 0},
        'harnesses': <Map<String, dynamic>>[
          <String, dynamic>{'harness_id': 'bare', 'total_tokens': 100},
        ],
      });
      expect(overview.overall.totalTokens, 0);
      expect(overview.harnesses.single.harnessId, 'bare');
      expect(overview.harnesses.single.models, isEmpty);
      expect(overview.harnesses.single.vendors, isEmpty);
    });
  });

  group('ModelVendorsResponse', () {
    test('parses vendors with provider types, shares, effective cost and harnesses', () {
      final matrix = ModelVendorsResponse.fromJson(modelVendorsJson());
      expect(matrix.canonicalModel, 'claude-sonnet-4');
      expect(matrix.modelFamily, 'claude');
      expect(matrix.range.preset, 'today');
      expect(matrix.overall.totalTokens, 90000);
      expect(matrix.vendors, hasLength(3));

      final anthropic = matrix.vendors[0];
      expect(anthropic.providerVendor, 'anthropic');
      expect(anthropic.providerType, ProviderType.official);
      expect(anthropic.tokenShare, 0.55);
      expect(anthropic.effectiveCostPerMtok, 3.2);
      expect(anthropic.harnesses, <String>['claude-code', 'codex']);
      expect(anthropic.totalTokens, 49500);
      expect(anthropic.cacheReadTokens, 25000);

      final openrouter = matrix.vendors[1];
      expect(openrouter.providerType, ProviderType.aggregator);
      expect(openrouter.effectiveCostPerMtok, isNull);
      expect(openrouter.harnesses, <String>['codex']);

      expect(matrix.vendors[2].providerType, ProviderType.relay);
      expect(matrix.vendors[2].effectiveCostPerMtok, 1.05);
    });

    test('maps every provider_type wire value and falls back to unknown', () {
      expect(ProviderType.parse('official'), ProviderType.official);
      expect(ProviderType.parse('cloud_platform'), ProviderType.cloudPlatform);
      expect(ProviderType.parse('aggregator'), ProviderType.aggregator);
      expect(ProviderType.parse('relay'), ProviderType.relay);
      expect(ProviderType.parse('local'), ProviderType.local);
      expect(ProviderType.parse('unknown'), ProviderType.unknown);
      expect(ProviderType.parse('something-new'), ProviderType.unknown);
      expect(ProviderType.parse(null), ProviderType.unknown);
      expect(ProviderType.cloudPlatform.wire, 'cloud_platform');
      expect(ProviderType.cloudPlatform.label, '云平台');
      expect(ProviderType.official.label, '官方');
      expect(ProviderType.aggregator.label, '聚合平台');
      expect(ProviderType.relay.label, '中转站');
      expect(ProviderType.local.label, '本地');
      expect(ProviderType.unknown.label, '未知');
    });

    test('toJson emits the wire provider_type', () {
      final json = ModelVendorsResponse.fromJson(modelVendorsJson()).toJson();
      expect(json['canonical_model'], 'claude-sonnet-4');
      expect(json['vendors'][1]['provider_type'], 'aggregator');
      expect(json['vendors'][1]['effective_cost_per_mtok'], isNull);
      expect(json['vendors'][0]['harnesses'], <String>['claude-code', 'codex']);
    });
  });

  group('HeatmapResponse', () {
    test('parses year, max_tokens and days', () {
      final heatmap = HeatmapResponse.fromJson(heatmapJson(year: 2025));
      expect(heatmap.year, 2025);
      expect(heatmap.maxTokens, 50000);
      expect(heatmap.days, hasLength(5));
      expect(heatmap.days.first.date, '2025-01-01');
      expect(heatmap.days.first.totalTokens, 0);
      expect(heatmap.days.first.dateTime, DateTime(2025, 1, 1));
      expect(heatmap.days.last.totalTokens, 50000);
      expect(heatmap.days.last.estimatedCostUsd, 0.5);
      expect(heatmap.days.last.eventCount, 16);
    });

    test('invalid date string yields null dateTime', () {
      const day = HeatmapDay(date: 'not-a-date', totalTokens: 1, estimatedCostUsd: 0, eventCount: 1);
      expect(day.dateTime, isNull);
    });

    test('max_tokens is derived from the busiest day when missing or stale', () {
      final missing = HeatmapResponse.fromJson(<String, dynamic>{
        'year': 2026,
        'days': <Map<String, dynamic>>[
          <String, dynamic>{'date': '2026-01-01', 'total_tokens': 120},
          <String, dynamic>{'date': '2026-01-02', 'total_tokens': 450},
        ],
      });
      expect(missing.maxTokens, 450);

      final stale = HeatmapResponse.fromJson(<String, dynamic>{
        'year': 2026,
        'max_tokens': 100,
        'days': <Map<String, dynamic>>[
          <String, dynamic>{'date': '2026-01-01', 'total_tokens': 120},
        ],
      });
      expect(stale.maxTokens, 120);
    });
  });

  group('HeatmapYearsResponse', () {
    test('sorts ascending server order newest first and de-duplicates', () {
      final response = HeatmapYearsResponse.fromJson(<String, dynamic>{'years': <dynamic>[2023, 2026, 2024, 2026, 2025]});
      expect(response.years, <int>[2026, 2025, 2024, 2023]);
      expect(response.toJson(), <String, dynamic>{'years': <int>[2026, 2025, 2024, 2023]});
      final roundTrip = HeatmapYearsResponse.fromJson(response.toJson());
      expect(roundTrip.years, response.years);
    });

    test('accepts descending order and drops malformed or out-of-range years', () {
      final response = HeatmapYearsResponse.fromJson(<String, dynamic>{
        'years': <dynamic>[2025, '2024', 2023.0, 'abc', null, 1969, 10000, ' 2022 '],
      });
      expect(response.years, <int>[2025, 2024, 2023, 2022]);
      expect(() => response.years.add(2020), throwsUnsupportedError, reason: 'unmodifiable view');
    });

    test('missing or malformed years payload yields an empty list', () {
      expect(const HeatmapYearsResponse().years, isEmpty);
      expect(HeatmapYearsResponse.fromJson(<String, dynamic>{}).years, isEmpty);
      expect(HeatmapYearsResponse.fromJson(<String, dynamic>{'years': '2026'}).years, isEmpty);
      expect(HeatmapYearsResponse.fromJson(<String, dynamic>{'years': <dynamic>[null, 'x']}).years, isEmpty);
    });
  });

  group('DevicesResponse', () {
    test('parses online devices with nullable telemetry', () {
      final response = DevicesResponse.fromJson(devicesJson());
      expect(response.onlineWindowSeconds, 300);
      expect(response.devices, hasLength(2));

      final mac = response.devices[0];
      expect(mac.deviceId, 'dev-macbook');
      expect(mac.deviceName, 'MacBook Pro 16');
      expect(mac.online, isTrue);
      expect(mac.platform, 'darwin-arm64');
      expect(mac.collectorVersion, '0.3.1');
      expect(mac.lastSyncAt, '2026-03-15T01:55:00.000Z');
      expect(mac.lastHeartbeatAt, '2026-03-15T02:00:00.000Z');
      expect(mac.harnesses, <String>['claude-code', 'codex']);
      expect(mac.enabledHarnesses, <String>['claude-code', 'codex', 'gemini-cli']);
      expect(mac.eventCount30d, 1234);
      expect(mac.createdAt, '2026-01-01T00:00:00.000Z');

      final win = response.devices[1];
      expect(win.online, isFalse);
      expect(win.platform, isNull);
      expect(win.collectorVersion, isNull);
      expect(win.lastSyncAt, isNull);
      expect(win.lastHeartbeatAt, isNull);
      expect(win.harnesses, isEmpty);
      expect(win.eventCount30d, 0);
    });

    test('missing lists default to empty', () {
      final response = DevicesResponse.fromJson(<String, dynamic>{
        'devices': <Map<String, dynamic>>[
          <String, dynamic>{'device_id': 'd1', 'device_name': 'Box', 'online': 1},
        ],
      });
      expect(response.devices.single.online, isTrue);
      expect(response.devices.single.harnesses, isEmpty);
      expect(response.devices.single.enabledHarnesses, isEmpty);
      expect(response.onlineWindowSeconds, 0);
    });
  });

  group('CatalogConfig', () {
    test('parses version, normalization exact/rules and pricing', () {
      final catalog = CatalogConfig.fromJson(catalogJson(version: 7));
      expect(catalog.version, 7);
      expect(catalog.updatedAt, kGeneratedAt);
      expect(catalog.normalization.exact, hasLength(2));
      expect(catalog.normalization.exact['claude-sonnet-4-20250514']!.canonicalModel, 'claude-sonnet-4');
      expect(catalog.normalization.exact['claude-sonnet-4-20250514']!.modelFamily, 'claude');
      expect(catalog.normalization.rules, hasLength(2));

      final rule = catalog.normalization.rules.first;
      expect(rule.id, 'r-gpt5');
      expect(rule.pattern, '^gpt-5');
      expect(rule.flags, 'i');
      expect(rule.canonicalModel, 'gpt-5');
      expect(rule.modelFamily, 'gpt');
      expect(rule.priority, 10);
      expect(rule.enabled, isTrue);
      expect(rule.notes, 'GPT-5 family');

      final bareRule = catalog.normalization.rules[1];
      expect(bareRule.flags, isNull);
      expect(bareRule.enabled, isNull);
      expect(bareRule.notes, isNull);

      expect(catalog.pricing.keys, containsAll(<String>['claude-sonnet-4', 'gpt-5.2']));
      final sonnet = catalog.pricing['claude-sonnet-4']!;
      expect(sonnet.defaultRates, const ModelRates(inputPerMtok: 3.0, outputPerMtok: 15.0, cacheReadPerMtok: 0.3, cacheWritePerMtok: 3.75));
      expect(sonnet.vendors.keys, <String>['anthropic', 'openrouter']);
      expect(sonnet.vendors['openrouter']!.outputPerMtok, 16.0);
      expect(catalog.pricing['gpt-5.2']!.vendors, isEmpty);
    });

    test('pricing without vendors omits the vendors key on toJson', () {
      final catalog = CatalogConfig.fromJson(catalogJson());
      final json = catalog.toJson();
      expect(json['version'], 3);
      expect(json['pricing']['gpt-5.2'].containsKey('vendors'), isFalse);
      expect(json['pricing']['claude-sonnet-4']['vendors'].keys, containsAll(<String>['anthropic', 'openrouter']));
      expect(json['normalization']['exact']['claude-sonnet-4-20250514']['model_family'], 'claude');
    });

    test('rule toJson omits null optional fields', () {
      const rule = NormalizationRule(id: 'r', pattern: '^x', canonicalModel: 'm', modelFamily: 'f', priority: 1);
      final json = rule.toJson();
      expect(json.keys, unorderedEquals(<String>['id', 'pattern', 'canonical_model', 'model_family', 'priority']));
      expect(json.containsKey('flags'), isFalse);
      expect(json.containsKey('enabled'), isFalse);
      expect(json.containsKey('notes'), isFalse);
    });

    test('CatalogUpdateRequest serializes exactly normalization + pricing', () {
      final catalog = CatalogConfig.fromJson(catalogJson());
      final request = CatalogUpdateRequest(normalization: catalog.normalization, pricing: catalog.pricing);
      final json = request.toJson();
      expect(json.keys, unorderedEquals(<String>['normalization', 'pricing']));
      expect(json.containsKey('version'), isFalse);
      expect(json.containsKey('updated_at'), isFalse);
      expect(json['normalization'].keys, unorderedEquals(<String>['exact', 'rules']));
      expect(json['pricing']['claude-sonnet-4']['default']['input_per_mtok'], 3.0);
    });

    test('tolerates an empty catalog payload', () {
      final catalog = CatalogConfig.fromJson(<String, dynamic>{});
      expect(catalog.version, 0);
      expect(catalog.normalization.exact, isEmpty);
      expect(catalog.normalization.rules, isEmpty);
      expect(catalog.pricing, isEmpty);
    });
  });

  group('Exact model and vendor overview models', () {
    test('ModelOverviewResponse parses exact vendor splits and round-trips', () {
      final response = ModelOverviewResponse.fromJson(modelOverviewJson());
      expect(response.models, hasLength(4));
      expect(response.overall.totalTokens, 128000);
      final sonnet = response.models.first;
      expect(sonnet.canonicalModel, 'claude-sonnet-4');
      expect(sonnet.vendorCount, 2);
      expect(sonnet.vendors, hasLength(2));
      expect(sonnet.vendors.first.providerVendor, 'anthropic');
      expect(sonnet.vendors.first.providerType, ProviderType.official);
      expect(sonnet.vendors.first.tokenShare, 0.6757);
      expect(sonnet.vendors.last.providerVendor, 'openrouter');
      expect(sonnet.vendors.last.providerType, ProviderType.aggregator);
      expect(sonnet.vendors.last.totalTokens, 24000);
      expect(sonnet.harnesses, <String>{'claude-code', 'codex'});
      final json = response.toJson();
      expect(json['models'][0]['vendors'][1]['provider_vendor'], 'openrouter');
      expect(json['models'][0]['vendor_count'], 2);
      final again = ModelOverviewResponse.fromJson(json);
      expect(again.models.first.vendors.last.tokenShare, 0.3243);
      expect(again.models.first.vendors.last.harnesses, <String>['codex']);
    });

    test('VendorOverviewResponse parses exact model splits and round-trips', () {
      final response = VendorOverviewResponse.fromJson(vendorOverviewJson());
      expect(response.vendors, hasLength(4));
      expect(response.overall.totalTokens, 128000);
      final anthropic = response.vendors.first;
      expect(anthropic.providerVendor, 'anthropic');
      expect(anthropic.providerType, ProviderType.official);
      expect(anthropic.modelCount, 2);
      expect(anthropic.models.map((m) => m.canonicalModel).toList(), <String>['claude-sonnet-4', 'claude-opus-4']);
      expect(anthropic.models.first.tokenShare, 0.651);
      expect(anthropic.models.first.effectiveCostPerMtok, 3.2);
      expect(anthropic.harnesses, <String>{'claude-code'});
      final json = response.toJson();
      expect(json['vendors'][0]['models'][1]['canonical_model'], 'claude-opus-4');
      expect(json['vendors'][0]['model_count'], 2);
      final again = VendorOverviewResponse.fromJson(json);
      expect(again.vendors.first.models.first.tokenShare, 0.651);
      expect(again.vendors[1].providerType, ProviderType.aggregator);
    });
  });
}
