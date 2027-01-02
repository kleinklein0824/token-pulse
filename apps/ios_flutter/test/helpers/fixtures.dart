import 'package:token_pulse/data/models/catalog.dart';
import 'package:token_pulse/data/models/common.dart';
import 'package:token_pulse/data/models/devices.dart';
import 'package:token_pulse/data/models/harness_overview.dart';
import 'package:token_pulse/data/models/heatmap.dart';
import 'package:token_pulse/data/models/model_overview.dart';
import 'package:token_pulse/data/models/model_vendors.dart';
import 'package:token_pulse/data/models/projects.dart';
import 'package:token_pulse/data/models/summary.dart';

/// Shared JSON fixtures shaped exactly like the Phase 1 API responses
/// (snake_case, see DESIGN.md §9).
const String kGeneratedAt = '2026-03-15T02:00:00.000Z';

Map<String, dynamic> aggregatesJson({
  int totalTokens = 128000,
  int inputTokens = 30000,
  int outputTokens = 8000,
  int cacheReadTokens = 60000,
  int cacheWriteTokens = 4000,
  int reasoningTokens = 1000,
  int unclassifiedTokens = 0,
  int eventCount = 42,
  double estimatedCostUsd = 1.23,
  int pricedEventCount = 40,
  double? cacheHitRate = 0.64,
  double cacheSavingsUsd = 0.75,
  double? inputOutputRatio = 3.75,
}) =>
    <String, dynamic>{
      'total_tokens': totalTokens,
      'input_tokens': inputTokens,
      'output_tokens': outputTokens,
      'cache_read_tokens': cacheReadTokens,
      'cache_write_tokens': cacheWriteTokens,
      'reasoning_tokens': reasoningTokens,
      'unclassified_tokens': unclassifiedTokens,
      'event_count': eventCount,
      'estimated_cost_usd': estimatedCostUsd,
      'priced_event_count': pricedEventCount,
      'cache_hit_rate': cacheHitRate,
      'cache_savings_usd': cacheSavingsUsd,
      'input_output_ratio': inputOutputRatio,
    };

Map<String, dynamic> rangeJson({String preset = 'today'}) => <String, dynamic>{
      'preset': preset,
      'from_date': '2026-03-15',
      'to_date': '2026-03-15',
      'tz_offset_minutes': 480,
    };

Map<String, dynamic> trendPointJson(String key, int totalTokens, {double estimatedCostUsd = 0.1}) => <String, dynamic>{
      'key': key,
      'total_tokens': totalTokens,
      'input_tokens': (totalTokens * 0.25).round(),
      'output_tokens': (totalTokens * 0.1).round(),
      'cache_read_tokens': (totalTokens * 0.6).round(),
      'cache_write_tokens': (totalTokens * 0.05).round(),
      'reasoning_tokens': 100,
      'estimated_cost_usd': estimatedCostUsd,
      'event_count': 3,
    };

Map<String, dynamic> summaryJson({
  String preset = 'today',
  int totalTokens = 128000,
  double estimatedCostUsd = 1.23,
  int cacheReadTokens = 60000,
  int inputTokens = 30000,
  int outputTokens = 8000,
  int eventCount = 42,
  double? cacheHitRate = 0.64,
}) =>
    <String, dynamic>{
      'range': rangeJson(preset: preset),
      'totals': aggregatesJson(
        totalTokens: totalTokens,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        cacheReadTokens: cacheReadTokens,
        eventCount: eventCount,
        estimatedCostUsd: estimatedCostUsd,
        cacheHitRate: cacheHitRate,
      ),
      'trend': <String, dynamic>{
        'daily': <Map<String, dynamic>>[trendPointJson('2026-03-15', totalTokens)],
        'hourly': <Map<String, dynamic>>[
          trendPointJson('2026-03-15T00', 3200),
          trendPointJson('2026-03-15T01', 6400),
          trendPointJson('2026-03-15T02', 9600),
          trendPointJson('2026-03-15T03', 4800),
        ],
      },
      'generated_at': kGeneratedAt,
    };

Map<String, dynamic> harnessModelJson({
  required String canonicalModel,
  String? modelFamily = 'claude',
  required int totalTokens,
  double tokenShare = 0.5,
  double estimatedCostUsd = 0.5,
  int eventCount = 10,
}) =>
    <String, dynamic>{
      'canonical_model': canonicalModel,
      'model_family': modelFamily,
      'total_tokens': totalTokens,
      'token_share': tokenShare,
      'estimated_cost_usd': estimatedCostUsd,
      'event_count': eventCount,
    };

Map<String, dynamic> harnessVendorJson({
  required String providerVendor,
  String providerType = 'official',
  required int totalTokens,
  double tokenShare = 0.5,
  double estimatedCostUsd = 0.5,
  int eventCount = 10,
}) =>
    <String, dynamic>{
      'provider_vendor': providerVendor,
      'provider_type': providerType,
      'total_tokens': totalTokens,
      'token_share': tokenShare,
      'estimated_cost_usd': estimatedCostUsd,
      'event_count': eventCount,
    };

Map<String, dynamic> harnessOverviewJson({
  String preset = 'today',
  int totalTokens = 128000,
}) =>
    <String, dynamic>{
      'range': rangeJson(preset: preset),
      'overall': aggregatesJson(totalTokens: totalTokens, estimatedCostUsd: 1.23, eventCount: 42),
      'harnesses': <Map<String, dynamic>>[
        <String, dynamic>{
          ...aggregatesJson(
            totalTokens: 76800,
            inputTokens: 18000,
            outputTokens: 4800,
            cacheReadTokens: 36000,
            cacheWriteTokens: 2400,
            eventCount: 20,
            estimatedCostUsd: 0.9,
            cacheHitRate: 0.64,
          ),
          'harness_id': 'claude-code',
          'token_share': 0.6,
          'models': <Map<String, dynamic>>[
            harnessModelJson(canonicalModel: 'claude-sonnet-4', totalTokens: 50000, tokenShare: 0.65, estimatedCostUsd: 0.6, eventCount: 12),
            harnessModelJson(canonicalModel: 'claude-opus-4', totalTokens: 26800, tokenShare: 0.35, estimatedCostUsd: 0.3, eventCount: 8),
          ],
          'vendors': <Map<String, dynamic>>[
            harnessVendorJson(providerVendor: 'anthropic', totalTokens: 76800, tokenShare: 1.0, estimatedCostUsd: 0.9, eventCount: 20),
          ],
        },
        <String, dynamic>{
          ...aggregatesJson(
            totalTokens: 38400,
            inputTokens: 9000,
            outputTokens: 3000,
            cacheReadTokens: 20000,
            cacheWriteTokens: 1000,
            eventCount: 14,
            estimatedCostUsd: 0.25,
            cacheHitRate: 0.6667,
          ),
          'harness_id': 'codex',
          'token_share': 0.3,
          'models': <Map<String, dynamic>>[
            harnessModelJson(canonicalModel: 'claude-sonnet-4', modelFamily: 'claude', totalTokens: 24000, tokenShare: 0.625, estimatedCostUsd: 0.15, eventCount: 9),
            harnessModelJson(canonicalModel: 'gpt-5.2', modelFamily: 'gpt', totalTokens: 14400, tokenShare: 0.375, estimatedCostUsd: 0.1, eventCount: 5),
          ],
          'vendors': <Map<String, dynamic>>[
            harnessVendorJson(providerVendor: 'openai', totalTokens: 14400, tokenShare: 0.375, estimatedCostUsd: 0.1, eventCount: 5),
            harnessVendorJson(providerVendor: 'openrouter', providerType: 'aggregator', totalTokens: 24000, tokenShare: 0.625, estimatedCostUsd: 0.15, eventCount: 9),
          ],
        },
        <String, dynamic>{
          ...aggregatesJson(
            totalTokens: 12800,
            inputTokens: 3000,
            outputTokens: 1200,
            cacheReadTokens: 4000,
            cacheWriteTokens: 600,
            eventCount: 8,
            estimatedCostUsd: 0.08,
            cacheHitRate: 0.5,
          ),
          'harness_id': 'gemini-cli',
          'token_share': 0.1,
          'models': <Map<String, dynamic>>[
            harnessModelJson(canonicalModel: 'gemini-2.5-pro', modelFamily: 'gemini', totalTokens: 12800, tokenShare: 1.0, estimatedCostUsd: 0.08, eventCount: 8),
          ],
          'vendors': <Map<String, dynamic>>[
            harnessVendorJson(providerVendor: 'google', totalTokens: 12800, tokenShare: 1.0, estimatedCostUsd: 0.08, eventCount: 8),
          ],
        },
      ],
      'generated_at': kGeneratedAt,
    };

Map<String, dynamic> modelVendorCellJson({
  required String providerVendor,
  String providerType = 'official',
  required int totalTokens,
  double tokenShare = 0.5,
  double? effectiveCostPerMtok,
  List<String> harnesses = const <String>['claude-code'],
  int inputTokens = 20000,
  int outputTokens = 6000,
  int cacheReadTokens = 20000,
  int cacheWriteTokens = 3500,
  double estimatedCostUsd = 0.5,
  int eventCount = 14,
}) =>
    <String, dynamic>{
      ...aggregatesJson(
        totalTokens: totalTokens,
        inputTokens: inputTokens,
        outputTokens: outputTokens,
        cacheReadTokens: cacheReadTokens,
        cacheWriteTokens: cacheWriteTokens,
        eventCount: eventCount,
        estimatedCostUsd: estimatedCostUsd,
      ),
      'provider_vendor': providerVendor,
      'provider_type': providerType,
      'token_share': tokenShare,
      'effective_cost_per_mtok': effectiveCostPerMtok,
      'harnesses': harnesses,
    };

Map<String, dynamic> modelVendorsJson({
  String canonicalModel = 'claude-sonnet-4',
  String? modelFamily = 'claude',
  String preset = 'today',
}) =>
    <String, dynamic>{
      'canonical_model': canonicalModel,
      'model_family': modelFamily,
      'range': rangeJson(preset: preset),
      'overall': aggregatesJson(totalTokens: 90000, estimatedCostUsd: 1.1, eventCount: 30, cacheHitRate: 0.62),
      'vendors': <Map<String, dynamic>>[
        modelVendorCellJson(
          providerVendor: 'anthropic',
          providerType: 'official',
          totalTokens: 49500,
          tokenShare: 0.55,
          effectiveCostPerMtok: 3.2,
          harnesses: const <String>['claude-code', 'codex'],
          cacheReadTokens: 25000,
          estimatedCostUsd: 0.6,
          eventCount: 16,
        ),
        modelVendorCellJson(
          providerVendor: 'openrouter',
          providerType: 'aggregator',
          totalTokens: 27000,
          tokenShare: 0.3,
          effectiveCostPerMtok: null,
          harnesses: const <String>['codex'],
          cacheReadTokens: 10000,
          estimatedCostUsd: 0.35,
          eventCount: 9,
        ),
        modelVendorCellJson(
          providerVendor: 'deepseek-relay',
          providerType: 'relay',
          totalTokens: 13500,
          tokenShare: 0.15,
          effectiveCostPerMtok: 1.05,
          harnesses: const <String>['claude-code'],
          cacheReadTokens: 6000,
          estimatedCostUsd: 0.15,
          eventCount: 5,
        ),
      ],
      'generated_at': kGeneratedAt,
    };

Map<String, dynamic> modelVendorBreakdownJson({
  required String providerVendor,
  String providerType = 'official',
  required int totalTokens,
  required double tokenShare,
  List<String> harnesses = const <String>['claude-code'],
  double? effectiveCostPerMtok,
  double estimatedCostUsd = 0.1,
  int eventCount = 1,
}) =>
    <String, dynamic>{
      ...aggregatesJson(
        totalTokens: totalTokens,
        estimatedCostUsd: estimatedCostUsd,
        eventCount: eventCount,
        cacheHitRate: 0.6,
      ),
      'provider_vendor': providerVendor,
      'provider_type': providerType,
      'token_share': tokenShare,
      'effective_cost_per_mtok': effectiveCostPerMtok,
      'harnesses': harnesses,
    };

Map<String, dynamic> modelOverviewItemJson({
  required String canonicalModel,
  String modelFamily = 'claude',
  required int totalTokens,
  required double tokenShare,
  required double estimatedCostUsd,
  required int eventCount,
  required List<Map<String, dynamic>> vendors,
}) =>
    <String, dynamic>{
      ...aggregatesJson(
        totalTokens: totalTokens,
        estimatedCostUsd: estimatedCostUsd,
        eventCount: eventCount,
        cacheHitRate: 0.62,
      ),
      'canonical_model': canonicalModel,
      'model_family': modelFamily,
      'token_share': tokenShare,
      'vendor_count': vendors.length,
      'vendors': vendors,
    };

Map<String, dynamic> modelOverviewJson({String preset = 'today'}) => <String, dynamic>{
      'range': rangeJson(preset: preset),
      'overall': aggregatesJson(totalTokens: 128000, estimatedCostUsd: 1.23, eventCount: 42),
      'models': <Map<String, dynamic>>[
        modelOverviewItemJson(
          canonicalModel: 'claude-sonnet-4',
          totalTokens: 74000,
          tokenShare: 0.5781,
          estimatedCostUsd: 0.75,
          eventCount: 21,
          vendors: <Map<String, dynamic>>[
            modelVendorBreakdownJson(
              providerVendor: 'anthropic',
              providerType: 'official',
              totalTokens: 50000,
              tokenShare: 0.6757,
              harnesses: const <String>['claude-code'],
              effectiveCostPerMtok: 3.2,
              estimatedCostUsd: 0.6,
              eventCount: 12,
            ),
            modelVendorBreakdownJson(
              providerVendor: 'openrouter',
              providerType: 'aggregator',
              totalTokens: 24000,
              tokenShare: 0.3243,
              harnesses: const <String>['codex'],
              effectiveCostPerMtok: 2.1,
              estimatedCostUsd: 0.15,
              eventCount: 9,
            ),
          ],
        ),
        modelOverviewItemJson(
          canonicalModel: 'claude-opus-4',
          totalTokens: 26800,
          tokenShare: 0.2094,
          estimatedCostUsd: 0.3,
          eventCount: 8,
          vendors: <Map<String, dynamic>>[
            modelVendorBreakdownJson(
              providerVendor: 'anthropic',
              providerType: 'official',
              totalTokens: 26800,
              tokenShare: 1.0,
              harnesses: const <String>['claude-code'],
              effectiveCostPerMtok: 4.48,
              estimatedCostUsd: 0.3,
              eventCount: 8,
            ),
          ],
        ),
        modelOverviewItemJson(
          canonicalModel: 'gpt-5.2',
          modelFamily: 'gpt',
          totalTokens: 14400,
          tokenShare: 0.1125,
          estimatedCostUsd: 0.1,
          eventCount: 5,
          vendors: <Map<String, dynamic>>[
            modelVendorBreakdownJson(
              providerVendor: 'openai',
              providerType: 'official',
              totalTokens: 14400,
              tokenShare: 1.0,
              harnesses: const <String>['codex'],
              effectiveCostPerMtok: 6.94,
              estimatedCostUsd: 0.1,
              eventCount: 5,
            ),
          ],
        ),
        modelOverviewItemJson(
          canonicalModel: 'gemini-2.5-pro',
          modelFamily: 'gemini',
          totalTokens: 12800,
          tokenShare: 0.1,
          estimatedCostUsd: 0.08,
          eventCount: 8,
          vendors: <Map<String, dynamic>>[
            modelVendorBreakdownJson(
              providerVendor: 'google',
              providerType: 'official',
              totalTokens: 12800,
              tokenShare: 1.0,
              harnesses: const <String>['gemini-cli'],
              effectiveCostPerMtok: 6.25,
              estimatedCostUsd: 0.08,
              eventCount: 8,
            ),
          ],
        ),
      ],
      'generated_at': kGeneratedAt,
    };

Map<String, dynamic> vendorModelBreakdownJson({
  required String canonicalModel,
  String modelFamily = 'claude',
  required int totalTokens,
  required double tokenShare,
  List<String> harnesses = const <String>['claude-code'],
  double? effectiveCostPerMtok,
  double estimatedCostUsd = 0.1,
  int eventCount = 1,
}) =>
    <String, dynamic>{
      ...aggregatesJson(
        totalTokens: totalTokens,
        estimatedCostUsd: estimatedCostUsd,
        eventCount: eventCount,
        cacheHitRate: 0.6,
      ),
      'canonical_model': canonicalModel,
      'model_family': modelFamily,
      'token_share': tokenShare,
      'effective_cost_per_mtok': effectiveCostPerMtok,
      'harnesses': harnesses,
    };

Map<String, dynamic> vendorOverviewItemJson({
  required String providerVendor,
  String providerType = 'official',
  required int totalTokens,
  required double tokenShare,
  required double estimatedCostUsd,
  required int eventCount,
  required List<Map<String, dynamic>> models,
}) =>
    <String, dynamic>{
      ...aggregatesJson(
        totalTokens: totalTokens,
        estimatedCostUsd: estimatedCostUsd,
        eventCount: eventCount,
        cacheHitRate: 0.62,
      ),
      'provider_vendor': providerVendor,
      'provider_type': providerType,
      'token_share': tokenShare,
      'model_count': models.length,
      'models': models,
    };

Map<String, dynamic> vendorOverviewJson({String preset = 'today'}) => <String, dynamic>{
      'range': rangeJson(preset: preset),
      'overall': aggregatesJson(totalTokens: 128000, estimatedCostUsd: 1.23, eventCount: 42),
      'vendors': <Map<String, dynamic>>[
        vendorOverviewItemJson(
          providerVendor: 'anthropic',
          providerType: 'official',
          totalTokens: 76800,
          tokenShare: 0.6,
          estimatedCostUsd: 0.9,
          eventCount: 28,
          models: <Map<String, dynamic>>[
            vendorModelBreakdownJson(
              canonicalModel: 'claude-sonnet-4',
              totalTokens: 50000,
              tokenShare: 0.651,
              harnesses: const <String>['claude-code'],
              effectiveCostPerMtok: 3.2,
              estimatedCostUsd: 0.6,
              eventCount: 12,
            ),
            vendorModelBreakdownJson(
              canonicalModel: 'claude-opus-4',
              totalTokens: 26800,
              tokenShare: 0.349,
              harnesses: const <String>['claude-code'],
              effectiveCostPerMtok: 4.48,
              estimatedCostUsd: 0.3,
              eventCount: 8,
            ),
          ],
        ),
        vendorOverviewItemJson(
          providerVendor: 'openrouter',
          providerType: 'aggregator',
          totalTokens: 24000,
          tokenShare: 0.1875,
          estimatedCostUsd: 0.15,
          eventCount: 9,
          models: <Map<String, dynamic>>[
            vendorModelBreakdownJson(
              canonicalModel: 'claude-sonnet-4',
              totalTokens: 24000,
              tokenShare: 1.0,
              harnesses: const <String>['codex'],
              effectiveCostPerMtok: 2.1,
              estimatedCostUsd: 0.15,
              eventCount: 9,
            ),
          ],
        ),
        vendorOverviewItemJson(
          providerVendor: 'openai',
          providerType: 'official',
          totalTokens: 14400,
          tokenShare: 0.1125,
          estimatedCostUsd: 0.1,
          eventCount: 5,
          models: <Map<String, dynamic>>[
            vendorModelBreakdownJson(
              canonicalModel: 'gpt-5.2',
              modelFamily: 'gpt',
              totalTokens: 14400,
              tokenShare: 1.0,
              harnesses: const <String>['codex'],
              effectiveCostPerMtok: 6.94,
              estimatedCostUsd: 0.1,
              eventCount: 5,
            ),
          ],
        ),
        vendorOverviewItemJson(
          providerVendor: 'google',
          providerType: 'official',
          totalTokens: 12800,
          tokenShare: 0.1,
          estimatedCostUsd: 0.08,
          eventCount: 8,
          models: <Map<String, dynamic>>[
            vendorModelBreakdownJson(
              canonicalModel: 'gemini-2.5-pro',
              modelFamily: 'gemini',
              totalTokens: 12800,
              tokenShare: 1.0,
              harnesses: const <String>['gemini-cli'],
              effectiveCostPerMtok: 6.25,
              estimatedCostUsd: 0.08,
              eventCount: 8,
            ),
          ],
        ),
      ],
      'generated_at': kGeneratedAt,
    };

Map<String, dynamic> heatmapJson({int year = 2026}) => <String, dynamic>{
      'year': year,
      'max_tokens': 50000,
      'days': <Map<String, dynamic>>[
        <String, dynamic>{'date': '$year-01-01', 'total_tokens': 0, 'estimated_cost_usd': 0.0, 'event_count': 0},
        <String, dynamic>{'date': '$year-01-02', 'total_tokens': 12000, 'estimated_cost_usd': 0.12, 'event_count': 4},
        <String, dynamic>{'date': '$year-01-03', 'total_tokens': 25000, 'estimated_cost_usd': 0.25, 'event_count': 8},
        <String, dynamic>{'date': '$year-01-04', 'total_tokens': 38000, 'estimated_cost_usd': 0.38, 'event_count': 12},
        <String, dynamic>{'date': '$year-01-05', 'total_tokens': 50000, 'estimated_cost_usd': 0.5, 'event_count': 16},
      ],
};

Map<String, dynamic> projectUsageJson({
  required String hashPrefix,
  required int totalTokens,
  required double tokenShare,
  required double estimatedCostUsd,
  required int eventCount,
  required String primaryHarness,
  required String primaryModel,
  required String primaryVendor,
  int sessionCount = 4,
  double avgTokensPerCall = 1200,
  double avgTokensPerSession = 4800,
  double? cacheHitRate = 0.64,
  double cacheSavingsUsd = 0.5,
}) =>
    <String, dynamic>{
      ...aggregatesJson(
        totalTokens: totalTokens,
        inputTokens: (totalTokens * 0.25).round(),
        outputTokens: (totalTokens * 0.1).round(),
        cacheReadTokens: (totalTokens * 0.6).round(),
        cacheWriteTokens: (totalTokens * 0.05).round(),
        eventCount: eventCount,
        estimatedCostUsd: estimatedCostUsd,
        cacheHitRate: cacheHitRate,
        cacheSavingsUsd: cacheSavingsUsd,
      ),
      'project_hash': '$hashPrefix${'0' * (64 - hashPrefix.length)}',
      'short_label': 'PRJ · $hashPrefix',
      'token_share': tokenShare,
      'avg_tokens_per_call': avgTokensPerCall,
      'session_count': sessionCount,
      'avg_tokens_per_session': avgTokensPerSession,
      'primary_harness': primaryHarness,
      'primary_model': primaryModel,
      'primary_vendor': primaryVendor,
    };

Map<String, dynamic> projectsJson({String preset = 'today'}) => <String, dynamic>{
      'range': rangeJson(preset: preset),
      'overall': aggregatesJson(totalTokens: 128000, estimatedCostUsd: 1.23, eventCount: 42, cacheSavingsUsd: 0.75),
      'projects': <Map<String, dynamic>>[
        projectUsageJson(
          hashPrefix: 'a3f9c1',
          totalTokens: 76800,
          tokenShare: 0.6,
          estimatedCostUsd: 0.9,
          eventCount: 28,
          sessionCount: 5,
          avgTokensPerCall: 2742.857143,
          avgTokensPerSession: 15360,
          cacheSavingsUsd: 0.55,
          primaryHarness: 'claude-code',
          primaryModel: 'claude-sonnet-4',
          primaryVendor: 'anthropic',
        ),
        projectUsageJson(
          hashPrefix: 'b7d2e4',
          totalTokens: 32000,
          tokenShare: 0.25,
          estimatedCostUsd: 0.25,
          eventCount: 9,
          sessionCount: 3,
          avgTokensPerCall: 3555.555556,
          avgTokensPerSession: 10666.666667,
          cacheHitRate: 0.5,
          cacheSavingsUsd: 0.12,
          primaryHarness: 'codex',
          primaryModel: 'gpt-5.2',
          primaryVendor: 'openai',
        ),
        projectUsageJson(
          hashPrefix: 'c9e0f1',
          totalTokens: 19200,
          tokenShare: 0.15,
          estimatedCostUsd: 0.08,
          eventCount: 5,
          sessionCount: 2,
          avgTokensPerCall: 3840,
          avgTokensPerSession: 9600,
          cacheHitRate: 0.4,
          cacheSavingsUsd: 0.08,
          primaryHarness: 'gemini-cli',
          primaryModel: 'gemini-2.5-pro',
          primaryVendor: 'google',
        ),
      ],
      'total_projects': 3,
      'generated_at': kGeneratedAt,
    };

Map<String, dynamic> devicesJson() => <String, dynamic>{
      'devices': <Map<String, dynamic>>[
        <String, dynamic>{
          'device_id': 'dev-macbook',
          'device_name': 'MacBook Pro 16',
          'online': true,
          'last_sync_at': '2026-03-15T01:55:00.000Z',
          'last_heartbeat_at': '2026-03-15T02:00:00.000Z',
          'collector_version': '0.3.2',
          'platform': 'darwin-arm64',
          'harnesses': <String>['claude-code', 'codex'],
          'enabled_harnesses': <String>['claude-code', 'codex', 'gemini-cli'],
          'event_count_30d': 1234,
          'created_at': '2026-01-01T00:00:00.000Z',
        },
        <String, dynamic>{
          'device_id': 'dev-win',
          'device_name': 'Windows Desktop',
          'online': false,
          'last_sync_at': null,
          'last_heartbeat_at': null,
          'collector_version': null,
          'platform': null,
          'harnesses': <String>[],
          'enabled_harnesses': <String>[],
          'event_count_30d': 0,
        },
      ],
      'online_window_seconds': 300,
      'generated_at': kGeneratedAt,
    };

Map<String, dynamic> ratesJson(double input, double output, double cacheRead, double cacheWrite) => <String, dynamic>{
      'input_per_mtok': input,
      'output_per_mtok': output,
      'cache_read_per_mtok': cacheRead,
      'cache_write_per_mtok': cacheWrite,
    };

Map<String, dynamic> catalogJson({int version = 3}) => <String, dynamic>{
      'version': version,
      'updated_at': kGeneratedAt,
      'normalization': <String, dynamic>{
        'exact': <String, Map<String, dynamic>>{
          'claude-sonnet-4-20250514': <String, dynamic>{'canonical_model': 'claude-sonnet-4', 'model_family': 'claude'},
          'claude-3-5-sonnet-20241022': <String, dynamic>{'canonical_model': 'claude-sonnet-4', 'model_family': 'claude'},
        },
        'rules': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'r-gpt5',
            'pattern': '^gpt-5',
            'flags': 'i',
            'canonical_model': 'gpt-5',
            'model_family': 'gpt',
            'priority': 10,
            'enabled': true,
            'notes': 'GPT-5 family',
          },
          <String, dynamic>{
            'id': 'r-o-series',
            'pattern': '^o[34]',
            'canonical_model': 'o-series',
            'model_family': 'openai',
            'priority': 20,
          },
        ],
      },
      'pricing': <String, Map<String, dynamic>>{
        'claude-sonnet-4': <String, dynamic>{
          'default': ratesJson(3.0, 15.0, 0.3, 3.75),
          'vendors': <String, Map<String, dynamic>>{
            'anthropic': ratesJson(3.0, 15.0, 0.3, 3.75),
            'openrouter': ratesJson(3.2, 16.0, 0.32, 4.0),
          },
        },
        'gpt-5.2': <String, dynamic>{
          'default': ratesJson(1.25, 10.0, 0.125, 0.0),
        },
      },
    };

// ---- Typed convenience builders -------------------------------------------------

RepositoryResultFactory get results => RepositoryResultFactory();

class RepositoryResultFactory {
  SummaryResponse summary({int totalTokens = 128000, double estimatedCostUsd = 1.23, String preset = 'today'}) =>
      SummaryResponse.fromJson(summaryJson(totalTokens: totalTokens, estimatedCostUsd: estimatedCostUsd, preset: preset));

  HarnessOverviewResponse overview({int totalTokens = 128000}) => HarnessOverviewResponse.fromJson(harnessOverviewJson(totalTokens: totalTokens));

  ModelVendorsResponse modelVendors({String canonicalModel = 'claude-sonnet-4'}) =>
      ModelVendorsResponse.fromJson(modelVendorsJson(canonicalModel: canonicalModel));

  ModelOverviewResponse modelOverview({String preset = 'today'}) =>
      ModelOverviewResponse.fromJson(modelOverviewJson(preset: preset));

  VendorOverviewResponse vendorOverview({String preset = 'today'}) =>
      VendorOverviewResponse.fromJson(vendorOverviewJson(preset: preset));

  HeatmapResponse heatmap({int year = 2026}) => HeatmapResponse.fromJson(heatmapJson(year: year));

  DevicesResponse devices() => DevicesResponse.fromJson(devicesJson());

  CatalogConfig catalog({int version = 3}) => CatalogConfig.fromJson(catalogJson(version: version));

  ProjectOverviewResponse projects({String preset = 'today'}) => ProjectOverviewResponse.fromJson(projectsJson(preset: preset));

  Aggregates aggregates({int totalTokens = 128000}) => Aggregates.fromJson(aggregatesJson(totalTokens: totalTokens));
}
