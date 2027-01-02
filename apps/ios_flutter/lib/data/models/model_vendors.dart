import 'common.dart';
import 'json_utils.dart';

/// Provider category badge shown next to a vendor name.
enum ProviderType {
  official('official', '官方'),
  cloudPlatform('cloud_platform', '云平台'),
  aggregator('aggregator', '聚合平台'),
  relay('relay', '中转站'),
  local('local', '本地'),
  unknown('unknown', '未知');

  const ProviderType(this.wire, this.label);

  final String wire;
  final String label;

  static ProviderType parse(Object? raw) => ProviderType.values.firstWhere((type) => type.wire == raw, orElse: () => ProviderType.unknown);
}

/// One vendor row of the cross-vendor comparison matrix.
class ModelVendorCell extends Aggregates {
  ModelVendorCell({
    this.providerVendor = '',
    this.providerType = ProviderType.unknown,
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

  final String providerVendor;
  final ProviderType providerType;
  final double tokenShare;

  /// Blended USD per 1M tokens; null when no priced tokens exist.
  final double? effectiveCostPerMtok;
  final List<String> harnesses;

  factory ModelVendorCell.fromJson(Map<String, dynamic> json) {
    final base = Aggregates.fromJson(json);
    return ModelVendorCell(
      providerVendor: asString(json['provider_vendor']),
      providerType: ProviderType.parse(json['provider_type']),
      tokenShare: asDouble(json['token_share']),
      effectiveCostPerMtok: asDoubleOrNull(json['effective_cost_per_mtok']),
      harnesses: asStringList(json['harnesses']),
      totalTokens: base.totalTokens,
      inputTokens: base.inputTokens,
      outputTokens: base.outputTokens,
      cacheReadTokens: base.cacheReadTokens,
      cacheWriteTokens: base.cacheWriteTokens,
      reasoningTokens: base.reasoningTokens,
      unclassifiedTokens: base.unclassifiedTokens,
      eventCount: base.eventCount,
      estimatedCostUsd: base.estimatedCostUsd,
      pricedEventCount: base.pricedEventCount,
      cacheHitRate: base.cacheHitRate,
      cacheSavingsUsd: base.cacheSavingsUsd,
      inputOutputRatio: base.inputOutputRatio,
    );
  }

  @override
  Map<String, dynamic> toJson() => <String, dynamic>{
        ...super.toJson(),
        'provider_vendor': providerVendor,
        'provider_type': providerType.wire,
        'token_share': tokenShare,
        'effective_cost_per_mtok': effectiveCostPerMtok,
        'harnesses': harnesses,
      };
}

/// `GET /matrix/model-vendors` response.
class ModelVendorsResponse {
  const ModelVendorsResponse({
    this.canonicalModel = '',
    this.modelFamily,
    required this.range,
    this.overall = Aggregates.zero,
    this.vendors = const <ModelVendorCell>[],
    this.generatedAt,
  });

  final String canonicalModel;
  final String? modelFamily;
  final RangeInfo range;
  final Aggregates overall;
  final List<ModelVendorCell> vendors;
  final String? generatedAt;

  factory ModelVendorsResponse.fromJson(Map<String, dynamic> json) => ModelVendorsResponse(
        canonicalModel: asString(json['canonical_model']),
        modelFamily: asStringOrNull(json['model_family']),
        range: RangeInfo.fromJson(asJsonMap(json['range'])),
        overall: Aggregates.fromJson(asJsonMap(json['overall'])),
        vendors: asList(json['vendors'], ModelVendorCell.fromJson),
        generatedAt: asStringOrNull(json['generated_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'canonical_model': canonicalModel,
        if (modelFamily != null) 'model_family': modelFamily,
        'range': range.toJson(),
        'overall': overall.toJson(),
        'vendors': vendors.map((vendor) => vendor.toJson()).toList(growable: false),
        if (generatedAt != null) 'generated_at': generatedAt,
      };
}
