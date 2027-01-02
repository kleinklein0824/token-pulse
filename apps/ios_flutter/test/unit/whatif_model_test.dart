import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/data/models/catalog.dart';
import 'package:token_pulse/data/models/common.dart';
import 'package:token_pulse/features/models/whatif_model.dart';

import '../helpers/fixtures.dart';

WhatIfOption _option({
  required String id,
  required String model,
  String? vendor,
  required ModelRates rates,
}) =>
    WhatIfOption(
      id: id,
      canonicalModel: model,
      vendor: vendor,
      label: vendor == null ? model : '$model · $vendor',
      rates: rates,
    );

void main() {
  const tokens = WhatIfTokens(
    inputTokens: 30000,
    outputTokens: 8000,
    cacheReadTokens: 60000,
    cacheWriteTokens: 4000,
  );

  group('buildWhatIfOptions', () {
    test('lists every model default and vendor override deterministically', () {
      final catalog = CatalogConfig.fromJson(catalogJson());
      final options = buildWhatIfOptions(catalog);
      expect(options.map((o) => o.id).toList(), <String>[
        'claude-sonnet-4',
        'claude-sonnet-4@anthropic',
        'claude-sonnet-4@openrouter',
        'gpt-5.2',
      ]);
      final sonnet = options.first;
      expect(sonnet.vendor, isNull);
      expect(sonnet.isVendorOverride, isFalse);
      expect(sonnet.rates.inputPerMtok, 3.0);
      expect(sonnet.rates.outputPerMtok, 15.0);
      expect(sonnet.rates.cacheReadPerMtok, 0.3);
      expect(sonnet.rates.cacheWritePerMtok, 3.75);
      final openrouter = options.firstWhere((o) => o.id == 'claude-sonnet-4@openrouter');
      expect(openrouter.vendor, 'openrouter');
      expect(openrouter.isVendorOverride, isTrue);
      expect(openrouter.label, 'claude-sonnet-4 · openrouter');
      expect(openrouter.rates.inputPerMtok, 3.2);
      expect(openrouter.rates.outputPerMtok, 16.0);
      expect(openrouter.rates.cacheReadPerMtok, 0.32);
      expect(openrouter.rates.cacheWritePerMtok, 4.0);
      expect(openrouter, _option(id: 'claude-sonnet-4@openrouter', model: 'claude-sonnet-4', vendor: 'openrouter', rates: openrouter.rates));
      expect(options.map((o) => o.id).toSet(), hasLength(4));
    });

    test('empty catalog yields no options', () {
      const empty = CatalogConfig(version: 1);
      expect(buildWhatIfOptions(empty), isEmpty);
    });
  });

  group('whatIfFamilyKey', () {
    test('groups models into coarse families', () {
      expect(whatIfFamilyKey('claude-sonnet-4'), 'claude');
      expect(whatIfFamilyKey('Claude-Opus-4'), 'claude');
      expect(whatIfFamilyKey('gpt-5.2'), 'gpt');
      expect(whatIfFamilyKey('deepseek-v4-pro'), 'deepseek');
      expect(whatIfFamilyKey('gemini-2.5-pro'), 'gemini');
      expect(whatIfFamilyKey('qwen3-coder'), 'qwen');
      expect(whatIfFamilyKey('glm-4.5'), 'glm');
      expect(whatIfFamilyKey('kimi-k2'), 'kimi');
      expect(whatIfFamilyKey('moonshot-v1'), 'kimi');
      expect(whatIfFamilyKey('o3-mini'), 'o-series');
      expect(whatIfFamilyKey('o4'), 'o-series');
      expect(whatIfFamilyKey('llama-4-scout'), 'llama');
      expect(whatIfFamilyKey('  '), '');
    });
  });

  group('whatIfCostUsd', () {
    test('prices each token bucket and bills unclassified at input rate', () {
      const rates = ModelRates(inputPerMtok: 2, outputPerMtok: 10, cacheReadPerMtok: 0.5, cacheWritePerMtok: 2.5);
      const sample = WhatIfTokens(inputTokens: 1000, outputTokens: 500, cacheReadTokens: 2000, cacheWriteTokens: 400, unclassifiedTokens: 100);
      expect(sample.totalTokens, 4000);
      expect(sample.isEmpty, isFalse);
      // (1000*2 + 500*10 + 2000*0.5 + 400*2.5 + 100*2) / 1e6 = 0.0092
      expect(whatIfCostUsd(rates, sample), 0.0092);
    });

    test('fixture period cost matches catalog default rates', () {
      final catalog = CatalogConfig.fromJson(catalogJson());
      final options = buildWhatIfOptions(catalog);
      final sonnet = options.firstWhere((o) => o.id == 'claude-sonnet-4');
      // 30000*3 + 8000*15 + 60000*0.3 + 4000*3.75 = 243000 / 1e6
      expect(whatIfCostUsd(sonnet.rates, tokens), 0.243);
      final gpt = options.firstWhere((o) => o.id == 'gpt-5.2');
      // 30000*1.25 + 8000*10 + 60000*0.125 + 4000*0 = 125000 / 1e6
      expect(whatIfCostUsd(gpt.rates, tokens), 0.125);
    });

    test('rounds to six decimals and clamps non-finite or negative results', () {
      const rates = ModelRates(inputPerMtok: 3, outputPerMtok: 0, cacheReadPerMtok: 0, cacheWritePerMtok: 0);
      expect(whatIfCostUsd(rates, const WhatIfTokens(inputTokens: 1)), 0.000003);
      expect(whatIfCostUsd(rates, const WhatIfTokens(inputTokens: 1234567)), 3.703701);
      const negative = ModelRates(inputPerMtok: -5, outputPerMtok: 0, cacheReadPerMtok: 0, cacheWritePerMtok: 0);
      expect(whatIfCostUsd(negative, const WhatIfTokens(inputTokens: 1000)), 0);
      const broken = ModelRates(inputPerMtok: double.nan, outputPerMtok: 0, cacheReadPerMtok: 0, cacheWritePerMtok: 0);
      expect(whatIfCostUsd(broken, const WhatIfTokens(inputTokens: 1000)), 0);
      const infinite = ModelRates(inputPerMtok: double.infinity, outputPerMtok: 0, cacheReadPerMtok: 0, cacheWritePerMtok: 0);
      expect(whatIfCostUsd(infinite, const WhatIfTokens(inputTokens: 1000)), 0);
      expect(whatIfCostUsd(rates, const WhatIfTokens()), 0);
    });

    test('fromAggregates preserves the full token breakdown', () {
      final aggregates = Aggregates.fromJson(aggregatesJson(unclassifiedTokens: 500));
      final converted = WhatIfTokens.fromAggregates(aggregates);
      expect(converted.inputTokens, 30000);
      expect(converted.outputTokens, 8000);
      expect(converted.cacheReadTokens, 60000);
      expect(converted.cacheWriteTokens, 4000);
      expect(converted.unclassifiedTokens, 500);
      expect(converted.totalTokens, 102500);
    });
  });

  group('simulateWhatIf', () {
    final catalog = CatalogConfig.fromJson(catalogJson());
    final options = buildWhatIfOptions(catalog);

    test('reports saving against the original cost', () {
      final option = options.firstWhere((o) => o.id == 'claude-sonnet-4');
      final result = simulateWhatIf(originalUsd: 1.23, tokens: tokens, option: option);
      expect(result.originalUsd, 1.23);
      expect(result.simulatedUsd, 0.243);
      expect(result.deltaUsd, -0.987);
      expect(result.deltaPercent, closeTo(-80.243902, 0.0001));
      expect(result.isSaving, isTrue);
      expect(result.isIncrease, isFalse);
      expect(result.isFlat, isFalse);
    });

    test('reports increase when the simulated rate is more expensive', () {
      final option = options.firstWhere((o) => o.id == 'gpt-5.2');
      final result = simulateWhatIf(originalUsd: 0.1, tokens: tokens, option: option);
      expect(result.simulatedUsd, 0.125);
      expect(result.deltaUsd, 0.025);
      expect(result.deltaPercent, closeTo(25, 1e-9));
      expect(result.isIncrease, isTrue);
      expect(result.isSaving, isFalse);
    });

    test('reports flat when simulated equals original', () {
      final option = options.firstWhere((o) => o.id == 'claude-sonnet-4');
      final result = simulateWhatIf(originalUsd: 0.243, tokens: tokens, option: option);
      expect(result.deltaUsd, 0);
      expect(result.deltaPercent, 0);
      expect(result.isFlat, isTrue);
      expect(result.isSaving, isFalse);
      expect(result.isIncrease, isFalse);
    });

    test('zero or invalid original cost yields a null percentage', () {
      final option = options.firstWhere((o) => o.id == 'gpt-5.2');
      for (final original in <double>[0, -1, double.nan, double.infinity]) {
        final result = simulateWhatIf(originalUsd: original, tokens: tokens, option: option);
        expect(result.originalUsd, 0);
        expect(result.simulatedUsd, 0.125);
        expect(result.deltaPercent, isNull);
        expect(result.isIncrease, isTrue);
      }
    });
  });

  group('topWhatIfAlternatives', () {
    final catalog = CatalogConfig.fromJson(catalogJson());
    final options = buildWhatIfOptions(catalog);

    test('prefers cheapest same-family options then fills with global cheapest', () {
      final selected = options.firstWhere((o) => o.id == 'claude-sonnet-4');
      final alternatives = topWhatIfAlternatives(originalUsd: 1.23, tokens: tokens, selected: selected, options: options);
      expect(alternatives.map((a) => a.option.id).toList(), <String>[
        'claude-sonnet-4@anthropic',
        'claude-sonnet-4@openrouter',
        'gpt-5.2',
      ]);
      expect(alternatives[0].simulatedUsd, 0.243);
      expect(alternatives[1].simulatedUsd, 0.2592);
      expect(alternatives[2].simulatedUsd, 0.125);
      expect(alternatives.every((a) => a.isSaving), isTrue);
    });

    test('respects count and excludes the selected option', () {
      final selected = options.firstWhere((o) => o.id == 'claude-sonnet-4');
      final two = topWhatIfAlternatives(originalUsd: 1.23, tokens: tokens, selected: selected, options: options, count: 2);
      expect(two.map((a) => a.option.id).toList(), <String>['claude-sonnet-4@anthropic', 'claude-sonnet-4@openrouter']);
      expect(topWhatIfAlternatives(originalUsd: 1.23, tokens: tokens, selected: selected, options: options, count: 0), isEmpty);

      final gptSelected = options.firstWhere((o) => o.id == 'gpt-5.2');
      final alternatives = topWhatIfAlternatives(originalUsd: 1.23, tokens: tokens, selected: gptSelected, options: options);
      expect(alternatives.map((a) => a.option.id).toList(), <String>[
        'claude-sonnet-4',
        'claude-sonnet-4@anthropic',
        'claude-sonnet-4@openrouter',
      ]);
      expect(alternatives.any((a) => a.option.id == 'gpt-5.2'), isFalse);
    });

    test('without a selection returns the cheapest options overall', () {
      final alternatives = topWhatIfAlternatives(originalUsd: 1.23, tokens: tokens, selected: null, options: options);
      expect(alternatives.map((a) => a.option.id).toList(), <String>[
        'gpt-5.2',
        'claude-sonnet-4',
        'claude-sonnet-4@anthropic',
      ]);
      expect(alternatives.first.simulatedUsd, 0.125);
    });
  });
}