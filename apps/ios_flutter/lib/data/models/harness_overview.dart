import 'common.dart';
import 'json_utils.dart';

/// Per-harness model distribution entry.
class HarnessModelSummary {
  const HarnessModelSummary({
    this.canonicalModel = '',
    this.modelFamily,
    this.totalTokens = 0,
    this.tokenShare = 0,
    this.estimatedCostUsd = 0,
    this.eventCount = 0,
  });

  final String canonicalModel;
  final String? modelFamily;
  final int totalTokens;
  final double tokenShare;
  final double estimatedCostUsd;
  final int eventCount;

  factory HarnessModelSummary.fromJson(Map<String, dynamic> json) => HarnessModelSummary(
        canonicalModel: asString(json['canonical_model']),
        modelFamily: asStringOrNull(json['model_family']),
        totalTokens: asInt(json['total_tokens']),
        tokenShare: asDouble(json['token_share']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        eventCount: asInt(json['event_count']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'canonical_model': canonicalModel,
        'model_family': modelFamily,
        'total_tokens': totalTokens,
        'token_share': tokenShare,
        'estimated_cost_usd': estimatedCostUsd,
        'event_count': eventCount,
      };
}

/// Per-harness vendor distribution entry.
class HarnessVendorSummary {
  const HarnessVendorSummary({
    this.providerVendor = '',
    this.providerType = 'unknown',
    this.totalTokens = 0,
    this.tokenShare = 0,
    this.estimatedCostUsd = 0,
    this.eventCount = 0,
  });

  final String providerVendor;
  final String providerType;
  final int totalTokens;
  final double tokenShare;
  final double estimatedCostUsd;
  final int eventCount;

  factory HarnessVendorSummary.fromJson(Map<String, dynamic> json) => HarnessVendorSummary(
        providerVendor: asString(json['provider_vendor']),
        providerType: asString(json['provider_type'], 'unknown'),
        totalTokens: asInt(json['total_tokens']),
        tokenShare: asDouble(json['token_share']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        eventCount: asInt(json['event_count']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'provider_vendor': providerVendor,
        'provider_type': providerType,
        'total_tokens': totalTokens,
        'token_share': tokenShare,
        'estimated_cost_usd': estimatedCostUsd,
        'event_count': eventCount,
      };
}

/// One harness row: aggregate counters + share + model / vendor summaries.
class HarnessOverviewItem extends Aggregates {
  HarnessOverviewItem({
    this.harnessId = '',
    this.tokenShare = 0,
    this.models = const <HarnessModelSummary>[],
    this.vendors = const <HarnessVendorSummary>[],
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

  final String harnessId;
  final double tokenShare;
  final List<HarnessModelSummary> models;
  final List<HarnessVendorSummary> vendors;

  factory HarnessOverviewItem.fromJson(Map<String, dynamic> json) {
    final base = Aggregates.fromJson(json);
    return HarnessOverviewItem(
      harnessId: asString(json['harness_id']),
      tokenShare: asDouble(json['token_share']),
      models: asList(json['models'], HarnessModelSummary.fromJson),
      vendors: asList(json['vendors'], HarnessVendorSummary.fromJson),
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
        'harness_id': harnessId,
        'token_share': tokenShare,
        'models': models.map((model) => model.toJson()).toList(growable: false),
        'vendors': vendors.map((vendor) => vendor.toJson()).toList(growable: false),
      };
}

/// `GET /matrix/harness-overview` response.
class HarnessOverviewResponse {
  const HarnessOverviewResponse({
    required this.range,
    this.overall = Aggregates.zero,
    this.harnesses = const <HarnessOverviewItem>[],
    this.generatedAt,
  });

  final RangeInfo range;
  final Aggregates overall;
  final List<HarnessOverviewItem> harnesses;
  final String? generatedAt;

  factory HarnessOverviewResponse.fromJson(Map<String, dynamic> json) => HarnessOverviewResponse(
        range: RangeInfo.fromJson(asJsonMap(json['range'])),
        overall: Aggregates.fromJson(asJsonMap(json['overall'])),
        harnesses: asList(json['harnesses'], HarnessOverviewItem.fromJson),
        generatedAt: asStringOrNull(json['generated_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'range': range.toJson(),
        'overall': overall.toJson(),
        'harnesses': harnesses.map((item) => item.toJson()).toList(growable: false),
        if (generatedAt != null) 'generated_at': generatedAt,
      };
}
