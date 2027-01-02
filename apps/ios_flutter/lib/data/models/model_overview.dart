import 'common.dart';
import 'json_utils.dart';
import 'model_vendors.dart';

/// Exact vendor slice for one canonical model inside `GET /matrix/model-overview`.
/// Same shape as [ModelVendorCell]; `tokenShare` is relative to the model total.
class ModelVendorBreakdown extends ModelVendorCell {
  ModelVendorBreakdown({
    super.providerVendor,
    super.providerType,
    super.tokenShare,
    super.effectiveCostPerMtok,
    super.harnesses,
    super.totalTokens,
    super.inputTokens,
    super.outputTokens,
    super.cacheReadTokens,
    super.cacheWriteTokens,
    super.reasoningTokens,
    super.unclassifiedTokens,
    super.eventCount,
    super.estimatedCostUsd,
    super.pricedEventCount,
    super.cacheHitRate,
    super.cacheSavingsUsd,
    super.inputOutputRatio,
  });

  factory ModelVendorBreakdown.fromJson(Map<String, dynamic> json) => ModelVendorBreakdown(
        providerVendor: asString(json['provider_vendor']),
        providerType: ProviderType.parse(json['provider_type']),
        tokenShare: asDouble(json['token_share']),
        effectiveCostPerMtok: asDoubleOrNull(json['effective_cost_per_mtok']),
        harnesses: asStringList(json['harnesses']),
        totalTokens: asInt(json['total_tokens']),
        inputTokens: asInt(json['input_tokens']),
        outputTokens: asInt(json['output_tokens']),
        cacheReadTokens: asInt(json['cache_read_tokens']),
        cacheWriteTokens: asInt(json['cache_write_tokens']),
        reasoningTokens: asInt(json['reasoning_tokens']),
        unclassifiedTokens: asInt(json['unclassified_tokens']),
        eventCount: asInt(json['event_count']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        pricedEventCount: asInt(json['priced_event_count']),
        cacheHitRate: asDoubleOrNull(json['cache_hit_rate']),
        cacheSavingsUsd: asDouble(json['cache_savings_usd']),
        inputOutputRatio: asDoubleOrNull(json['input_output_ratio']),
      );
}

/// One canonical model with its exact per-vendor token split.
class ModelOverviewItem extends Aggregates {
  ModelOverviewItem({
    required this.canonicalModel,
    this.modelFamily,
    this.tokenShare = 0,
    this.vendorCount = 0,
    this.vendors = const <ModelVendorBreakdown>[],
    super.totalTokens,
    super.inputTokens,
    super.outputTokens,
    super.cacheReadTokens,
    super.cacheWriteTokens,
    super.reasoningTokens,
    super.unclassifiedTokens,
    super.eventCount,
    super.estimatedCostUsd,
    super.pricedEventCount,
    super.cacheHitRate,
    super.cacheSavingsUsd,
    super.inputOutputRatio,
  });

  final String canonicalModel;
  final String? modelFamily;
  final double tokenShare;
  final int vendorCount;
  final List<ModelVendorBreakdown> vendors;

  /// Harnesses that actually consumed this model (union across its vendors).
  Set<String> get harnesses {
    final ids = <String>{};
    for (final vendor in vendors) {
      ids.addAll(vendor.harnesses);
    }
    return ids;
  }

  factory ModelOverviewItem.fromJson(Map<String, dynamic> json) => ModelOverviewItem(
        canonicalModel: asString(json['canonical_model']),
        modelFamily: asStringOrNull(json['model_family']),
        tokenShare: asDouble(json['token_share']),
        vendorCount: asInt(json['vendor_count']),
        vendors: asList(json['vendors'], ModelVendorBreakdown.fromJson),
        totalTokens: asInt(json['total_tokens']),
        inputTokens: asInt(json['input_tokens']),
        outputTokens: asInt(json['output_tokens']),
        cacheReadTokens: asInt(json['cache_read_tokens']),
        cacheWriteTokens: asInt(json['cache_write_tokens']),
        reasoningTokens: asInt(json['reasoning_tokens']),
        unclassifiedTokens: asInt(json['unclassified_tokens']),
        eventCount: asInt(json['event_count']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        pricedEventCount: asInt(json['priced_event_count']),
        cacheHitRate: asDoubleOrNull(json['cache_hit_rate']),
        cacheSavingsUsd: asDouble(json['cache_savings_usd']),
        inputOutputRatio: asDoubleOrNull(json['input_output_ratio']),
      );

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        ...super.toJson(),
        'canonical_model': canonicalModel,
        if (modelFamily != null) 'model_family': modelFamily,
        'token_share': tokenShare,
        'vendor_count': vendorCount,
        'vendors': vendors.map((vendor) => vendor.toJson()).toList(growable: false),
      };
}

/// `GET /matrix/model-overview` response: every discovered model with its exact
/// vendors, plus the shared range overall for conservation checks.
class ModelOverviewResponse {
  const ModelOverviewResponse({
    required this.range,
    this.overall = Aggregates.zero,
    this.models = const <ModelOverviewItem>[],
    this.generatedAt,
  });

  final RangeInfo range;
  final Aggregates overall;
  final List<ModelOverviewItem> models;
  final String? generatedAt;

  factory ModelOverviewResponse.fromJson(Map<String, dynamic> json) => ModelOverviewResponse(
        range: RangeInfo.fromJson(asJsonMap(json['range'])),
        overall: Aggregates.fromJson(asJsonMap(json['overall'])),
        models: asList(json['models'], ModelOverviewItem.fromJson),
        generatedAt: asStringOrNull(json['generated_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'range': range.toJson(),
        'overall': overall.toJson(),
        'models': models.map((model) => model.toJson()).toList(growable: false),
        if (generatedAt != null) 'generated_at': generatedAt,
      };
}

/// One canonical model slice inside a vendor row. `tokenShare` is relative to
/// the vendor total.
class VendorModelBreakdown extends Aggregates {
  VendorModelBreakdown({
    this.canonicalModel = '',
    this.modelFamily,
    this.tokenShare = 0,
    this.effectiveCostPerMtok,
    this.harnesses = const <String>[],
    super.totalTokens,
    super.inputTokens,
    super.outputTokens,
    super.cacheReadTokens,
    super.cacheWriteTokens,
    super.reasoningTokens,
    super.unclassifiedTokens,
    super.eventCount,
    super.estimatedCostUsd,
    super.pricedEventCount,
    super.cacheHitRate,
    super.cacheSavingsUsd,
    super.inputOutputRatio,
  });

  final String canonicalModel;
  final String? modelFamily;
  final double tokenShare;
  final double? effectiveCostPerMtok;
  final List<String> harnesses;

  factory VendorModelBreakdown.fromJson(Map<String, dynamic> json) => VendorModelBreakdown(
        canonicalModel: asString(json['canonical_model']),
        modelFamily: asStringOrNull(json['model_family']),
        tokenShare: asDouble(json['token_share']),
        effectiveCostPerMtok: asDoubleOrNull(json['effective_cost_per_mtok']),
        harnesses: asStringList(json['harnesses']),
        totalTokens: asInt(json['total_tokens']),
        inputTokens: asInt(json['input_tokens']),
        outputTokens: asInt(json['output_tokens']),
        cacheReadTokens: asInt(json['cache_read_tokens']),
        cacheWriteTokens: asInt(json['cache_write_tokens']),
        reasoningTokens: asInt(json['reasoning_tokens']),
        unclassifiedTokens: asInt(json['unclassified_tokens']),
        eventCount: asInt(json['event_count']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        pricedEventCount: asInt(json['priced_event_count']),
        cacheHitRate: asDoubleOrNull(json['cache_hit_rate']),
        cacheSavingsUsd: asDouble(json['cache_savings_usd']),
        inputOutputRatio: asDoubleOrNull(json['input_output_ratio']),
      );

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        ...super.toJson(),
        'canonical_model': canonicalModel,
        if (modelFamily != null) 'model_family': modelFamily,
        'token_share': tokenShare,
        'effective_cost_per_mtok': effectiveCostPerMtok,
        'harnesses': harnesses,
      };
}

/// One vendor with its exact per-model token split.
class VendorOverviewItem extends Aggregates {
  VendorOverviewItem({
    this.providerVendor = '',
    this.providerType = ProviderType.unknown,
    this.tokenShare = 0,
    this.modelCount = 0,
    this.models = const <VendorModelBreakdown>[],
    super.totalTokens,
    super.inputTokens,
    super.outputTokens,
    super.cacheReadTokens,
    super.cacheWriteTokens,
    super.reasoningTokens,
    super.unclassifiedTokens,
    super.eventCount,
    super.estimatedCostUsd,
    super.pricedEventCount,
    super.cacheHitRate,
    super.cacheSavingsUsd,
    super.inputOutputRatio,
  });

  final String providerVendor;
  final ProviderType providerType;
  final double tokenShare;
  final int modelCount;
  final List<VendorModelBreakdown> models;

  /// Harnesses that actually consumed this vendor (union across its models).
  Set<String> get harnesses {
    final ids = <String>{};
    for (final model in models) {
      ids.addAll(model.harnesses);
    }
    return ids;
  }

  factory VendorOverviewItem.fromJson(Map<String, dynamic> json) => VendorOverviewItem(
        providerVendor: asString(json['provider_vendor']),
        providerType: ProviderType.parse(json['provider_type']),
        tokenShare: asDouble(json['token_share']),
        modelCount: asInt(json['model_count']),
        models: asList(json['models'], VendorModelBreakdown.fromJson),
        totalTokens: asInt(json['total_tokens']),
        inputTokens: asInt(json['input_tokens']),
        outputTokens: asInt(json['output_tokens']),
        cacheReadTokens: asInt(json['cache_read_tokens']),
        cacheWriteTokens: asInt(json['cache_write_tokens']),
        reasoningTokens: asInt(json['reasoning_tokens']),
        unclassifiedTokens: asInt(json['unclassified_tokens']),
        eventCount: asInt(json['event_count']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        pricedEventCount: asInt(json['priced_event_count']),
        cacheHitRate: asDoubleOrNull(json['cache_hit_rate']),
        cacheSavingsUsd: asDouble(json['cache_savings_usd']),
        inputOutputRatio: asDoubleOrNull(json['input_output_ratio']),
      );

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        ...super.toJson(),
        'provider_vendor': providerVendor,
        'provider_type': providerType.wire,
        'token_share': tokenShare,
        'model_count': modelCount,
        'models': models.map((model) => model.toJson()).toList(growable: false),
      };
}

/// `GET /matrix/vendor-overview` response: every vendor with its exact models.
class VendorOverviewResponse {
  const VendorOverviewResponse({
    required this.range,
    this.overall = Aggregates.zero,
    this.vendors = const <VendorOverviewItem>[],
    this.generatedAt,
  });

  final RangeInfo range;
  final Aggregates overall;
  final List<VendorOverviewItem> vendors;
  final String? generatedAt;

  factory VendorOverviewResponse.fromJson(Map<String, dynamic> json) => VendorOverviewResponse(
        range: RangeInfo.fromJson(asJsonMap(json['range'])),
        overall: Aggregates.fromJson(asJsonMap(json['overall'])),
        vendors: asList(json['vendors'], VendorOverviewItem.fromJson),
        generatedAt: asStringOrNull(json['generated_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'range': range.toJson(),
        'overall': overall.toJson(),
        'vendors': vendors.map((vendor) => vendor.toJson()).toList(growable: false),
        if (generatedAt != null) 'generated_at': generatedAt,
      };
}
