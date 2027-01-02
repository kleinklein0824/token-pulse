import '../../data/models/catalog.dart';
import '../../data/models/common.dart';

/// One selectable rate card in the What-If simulator: either a model's default
/// catalog row or a vendor-specific override row.
class WhatIfOption {
  const WhatIfOption({
    required this.id,
    required this.canonicalModel,
    required this.label,
    required this.rates,
    this.vendor,
  });

  final String id;
  final String canonicalModel;

  /// Vendor override name, or null for the model default row.
  final String? vendor;
  final String label;
  final ModelRates rates;

  bool get isVendorOverride => vendor != null;

  @override
  bool operator ==(Object other) => other is WhatIfOption && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Token breakdown of the current period used for what-if repricing.
class WhatIfTokens {
  const WhatIfTokens({
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.unclassifiedTokens = 0,
  });

  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;

  /// Tokens without a usable breakdown; priced at the input rate like the
  /// server's documented unclassified approximation.
  final int unclassifiedTokens;

  int get totalTokens => inputTokens + outputTokens + cacheReadTokens + cacheWriteTokens + unclassifiedTokens;

  bool get isEmpty => totalTokens <= 0;

  factory WhatIfTokens.fromAggregates(Aggregates aggregates) => WhatIfTokens(
        inputTokens: aggregates.inputTokens,
        outputTokens: aggregates.outputTokens,
        cacheReadTokens: aggregates.cacheReadTokens,
        cacheWriteTokens: aggregates.cacheWriteTokens,
        unclassifiedTokens: aggregates.unclassifiedTokens,
      );
}

/// Outcome of repricing [WhatIfTokens] with one [WhatIfOption].
class WhatIfSimulation {
  const WhatIfSimulation({
    required this.option,
    required this.originalUsd,
    required this.simulatedUsd,
    required this.deltaUsd,
    required this.deltaPercent,
  });

  final WhatIfOption option;
  final double originalUsd;
  final double simulatedUsd;

  /// `simulatedUsd - originalUsd`: negative means saving, positive means more
  /// expensive.
  final double deltaUsd;

  /// Percentage change versus [originalUsd]; null when the original cost is 0.
  final double? deltaPercent;

  bool get isSaving => deltaUsd < 0;
  bool get isIncrease => deltaUsd > 0;
  bool get isFlat => deltaUsd == 0;
}

double _round6(double value) => (value * 1e6).roundToDouble() / 1e6;

/// Lists every rate row available in the catalog: each model's default row
/// followed by its vendor overrides, sorted deterministically by label.
List<WhatIfOption> buildWhatIfOptions(CatalogConfig catalog) {
  final options = <WhatIfOption>[];
  final models = catalog.pricing.keys.toList()..sort();
  for (final model in models) {
    final pricing = catalog.pricing[model];
    if (pricing == null) continue;
    options.add(WhatIfOption(id: model, canonicalModel: model, label: model, rates: pricing.defaultRates));
    final vendors = pricing.vendors.keys.toList()..sort();
    for (final vendor in vendors) {
      final rates = pricing.vendors[vendor];
      if (rates == null) continue;
      options.add(WhatIfOption(
        id: '$model@$vendor',
        canonicalModel: model,
        vendor: vendor,
        label: '$model · $vendor',
        rates: rates,
      ));
    }
  }
  return options;
}

/// Coarse model family used to prefer "same family" alternatives.
String whatIfFamilyKey(String canonicalModel) {
  final model = canonicalModel.trim().toLowerCase();
  if (model.isEmpty) return '';
  if (model.startsWith('claude')) return 'claude';
  if (model.startsWith('gpt')) return 'gpt';
  if (model.startsWith('deepseek')) return 'deepseek';
  if (model.startsWith('gemini')) return 'gemini';
  if (model.startsWith('qwen')) return 'qwen';
  if (model.startsWith('glm')) return 'glm';
  if (model.startsWith('kimi') || model.startsWith('moonshot')) return 'kimi';
  if (RegExp(r'^o[0-9]').hasMatch(model)) return 'o-series';
  final separator = RegExp(r'[-_/.]');
  final head = model.split(separator).first;
  return head.isEmpty ? model : head;
}

/// Simulated cost of [tokens] under [rates] in USD, rounded to 6 decimals.
/// Unclassified tokens are billed at the input rate (same approximation as the
/// server's estimateUsageCost).
double whatIfCostUsd(ModelRates rates, WhatIfTokens tokens) {
  final usd = (tokens.inputTokens * rates.inputPerMtok +
          tokens.outputTokens * rates.outputPerMtok +
          tokens.cacheReadTokens * rates.cacheReadPerMtok +
          tokens.cacheWriteTokens * rates.cacheWritePerMtok +
          tokens.unclassifiedTokens * rates.inputPerMtok) /
      1000000.0;
  if (!usd.isFinite) return 0;
  return _round6(usd < 0 ? 0 : usd);
}

/// Simulates repricing the current period tokens at the selected option.
WhatIfSimulation simulateWhatIf({
  required double originalUsd,
  required WhatIfTokens tokens,
  required WhatIfOption option,
}) {
  final safeOriginal = originalUsd.isFinite && originalUsd > 0 ? originalUsd : 0.0;
  final simulated = whatIfCostUsd(option.rates, tokens);
  final delta = _round6(simulated - safeOriginal);
  final percent = safeOriginal > 0 ? (delta / safeOriginal) * 100.0 : null;
  return WhatIfSimulation(
    option: option,
    originalUsd: safeOriginal,
    simulatedUsd: simulated,
    deltaUsd: delta,
    deltaPercent: percent,
  );
}

/// Top [count] alternatives: cheapest same-family options first, then filled
/// with the cheapest remaining options overall.
List<WhatIfSimulation> topWhatIfAlternatives({
  required double originalUsd,
  required WhatIfTokens tokens,
  required WhatIfOption? selected,
  required List<WhatIfOption> options,
  int count = 3,
}) {
  if (count <= 0) return const <WhatIfSimulation>[];
  final candidates = options.where((option) => option.id != selected?.id).toList();
  final family = selected == null ? '' : whatIfFamilyKey(selected.canonicalModel);
  int byCost(WhatIfOption a, WhatIfOption b) {
    final costA = whatIfCostUsd(a.rates, tokens);
    final costB = whatIfCostUsd(b.rates, tokens);
    final byCost = costA.compareTo(costB);
    return byCost != 0 ? byCost : a.label.compareTo(b.label);
  }

  final List<WhatIfOption> sameFamily;
  if (family.isEmpty) {
    sameFamily = <WhatIfOption>[];
  } else {
    sameFamily = candidates.where((option) => whatIfFamilyKey(option.canonicalModel) == family).toList()..sort(byCost);
  }
  final rest = candidates.where((option) => !sameFamily.contains(option)).toList()..sort(byCost);
  final picked = <WhatIfOption>[...sameFamily, ...rest].take(count).toList();
  return <WhatIfSimulation>[
    for (final option in picked) simulateWhatIf(originalUsd: originalUsd, tokens: tokens, option: option),
  ];
}
