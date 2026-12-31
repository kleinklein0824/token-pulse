import 'json_utils.dart';

/// Exact alias entry inside `normalization.exact`.
class NormalizationAlias {
  const NormalizationAlias({this.canonicalModel = '', this.modelFamily = ''});

  final String canonicalModel;
  final String modelFamily;

  factory NormalizationAlias.fromJson(Map<String, dynamic> json) => NormalizationAlias(
        canonicalModel: asString(json['canonical_model']),
        modelFamily: asString(json['model_family']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'canonical_model': canonicalModel,
        'model_family': modelFamily,
      };

  NormalizationAlias copyWith({String? canonicalModel, String? modelFamily}) => NormalizationAlias(
        canonicalModel: canonicalModel ?? this.canonicalModel,
        modelFamily: modelFamily ?? this.modelFamily,
      );
}

/// Regex normalization rule.
class NormalizationRule {
  const NormalizationRule({
    this.id = '',
    this.pattern = '',
    this.flags,
    this.canonicalModel = '',
    this.modelFamily = '',
    this.priority = 0,
    this.enabled,
    this.notes,
  });

  final String id;
  final String pattern;
  final String? flags;
  final String canonicalModel;
  final String modelFamily;
  final int priority;
  final bool? enabled;
  final String? notes;

  factory NormalizationRule.fromJson(Map<String, dynamic> json) => NormalizationRule(
        id: asString(json['id']),
        pattern: asString(json['pattern']),
        flags: asStringOrNull(json['flags']),
        canonicalModel: asString(json['canonical_model']),
        modelFamily: asString(json['model_family']),
        priority: asInt(json['priority']),
        enabled: json['enabled'] is bool ? json['enabled'] as bool : null,
        notes: asStringOrNull(json['notes']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'pattern': pattern,
        if (flags != null) 'flags': flags,
        'canonical_model': canonicalModel,
        'model_family': modelFamily,
        'priority': priority,
        if (enabled != null) 'enabled': enabled,
        if (notes != null) 'notes': notes,
      };

  NormalizationRule copyWith({
    String? id,
    String? pattern,
    String? flags,
    bool clearFlags = false,
    String? canonicalModel,
    String? modelFamily,
    int? priority,
    bool? enabled,
    String? notes,
  }) => NormalizationRule(
        id: id ?? this.id,
        pattern: pattern ?? this.pattern,
        flags: clearFlags ? null : (flags ?? this.flags),
        canonicalModel: canonicalModel ?? this.canonicalModel,
        modelFamily: modelFamily ?? this.modelFamily,
        priority: priority ?? this.priority,
        enabled: enabled ?? this.enabled,
        notes: notes ?? this.notes,
      );
}

class NormalizationConfig {
  const NormalizationConfig({this.exact = const <String, NormalizationAlias>{}, this.rules = const <NormalizationRule>[]});

  final Map<String, NormalizationAlias> exact;
  final List<NormalizationRule> rules;

  factory NormalizationConfig.fromJson(Map<String, dynamic> json) => NormalizationConfig(
        exact: asMapOf(json['exact'], NormalizationAlias.fromJson),
        rules: asList(json['rules'], NormalizationRule.fromJson),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'exact': exact.map((key, value) => MapEntry(key, value.toJson())),
        'rules': rules.map((rule) => rule.toJson()).toList(growable: false),
      };

  NormalizationConfig copyWith({Map<String, NormalizationAlias>? exact, List<NormalizationRule>? rules}) => NormalizationConfig(
        exact: exact ?? this.exact,
        rules: rules ?? this.rules,
      );
}

/// USD per 1M tokens for each token class.
class ModelRates {
  const ModelRates({this.inputPerMtok = 0, this.outputPerMtok = 0, this.cacheReadPerMtok = 0, this.cacheWritePerMtok = 0});

  final double inputPerMtok;
  final double outputPerMtok;
  final double cacheReadPerMtok;
  final double cacheWritePerMtok;

  factory ModelRates.fromJson(Map<String, dynamic> json) => ModelRates(
        inputPerMtok: asDouble(json['input_per_mtok']),
        outputPerMtok: asDouble(json['output_per_mtok']),
        cacheReadPerMtok: asDouble(json['cache_read_per_mtok']),
        cacheWritePerMtok: asDouble(json['cache_write_per_mtok']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'input_per_mtok': inputPerMtok,
        'output_per_mtok': outputPerMtok,
        'cache_read_per_mtok': cacheReadPerMtok,
        'cache_write_per_mtok': cacheWritePerMtok,
      };

  ModelRates copyWith({double? inputPerMtok, double? outputPerMtok, double? cacheReadPerMtok, double? cacheWritePerMtok}) => ModelRates(
        inputPerMtok: inputPerMtok ?? this.inputPerMtok,
        outputPerMtok: outputPerMtok ?? this.outputPerMtok,
        cacheReadPerMtok: cacheReadPerMtok ?? this.cacheReadPerMtok,
        cacheWritePerMtok: cacheWritePerMtok ?? this.cacheWritePerMtok,
      );

  @override
  bool operator ==(Object other) =>
      other is ModelRates &&
      other.inputPerMtok == inputPerMtok &&
      other.outputPerMtok == outputPerMtok &&
      other.cacheReadPerMtok == cacheReadPerMtok &&
      other.cacheWritePerMtok == cacheWritePerMtok;

  @override
  int get hashCode => Object.hash(inputPerMtok, outputPerMtok, cacheReadPerMtok, cacheWritePerMtok);
}

/// Pricing for a canonical model: default rates plus optional per-vendor overrides.
class ModelPricing {
  const ModelPricing({this.defaultRates = const ModelRates(), this.vendors = const <String, ModelRates>{}});

  /// Serialized as the `default` key of a pricing entry.
  final ModelRates defaultRates;
  final Map<String, ModelRates> vendors;

  factory ModelPricing.fromJson(Map<String, dynamic> json) => ModelPricing(
        defaultRates: ModelRates.fromJson(asJsonMap(json['default'])),
        vendors: asMapOf(json['vendors'], ModelRates.fromJson),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'default': defaultRates.toJson(),
        if (vendors.isNotEmpty) 'vendors': vendors.map((key, value) => MapEntry(key, value.toJson())),
      };

  ModelPricing copyWith({ModelRates? defaultRates, Map<String, ModelRates>? vendors}) => ModelPricing(
        defaultRates: defaultRates ?? this.defaultRates,
        vendors: vendors ?? this.vendors,
      );
}

/// `GET /config/catalog` response.
class CatalogConfig {
  const CatalogConfig({this.version = 0, this.updatedAt, this.normalization = const NormalizationConfig(), this.pricing = const <String, ModelPricing>{}});

  final int version;
  final String? updatedAt;
  final NormalizationConfig normalization;
  final Map<String, ModelPricing> pricing;

  factory CatalogConfig.fromJson(Map<String, dynamic> json) => CatalogConfig(
        version: asInt(json['version']),
        updatedAt: asStringOrNull(json['updated_at']),
        normalization: NormalizationConfig.fromJson(asJsonMap(json['normalization'])),
        pricing: asMapOf(json['pricing'], ModelPricing.fromJson),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        if (updatedAt != null) 'updated_at': updatedAt,
        'normalization': normalization.toJson(),
        'pricing': pricing.map((key, value) => MapEntry(key, value.toJson())),
      };

  CatalogConfig copyWith({int? version, String? updatedAt, NormalizationConfig? normalization, Map<String, ModelPricing>? pricing}) => CatalogConfig(
        version: version ?? this.version,
        updatedAt: updatedAt ?? this.updatedAt,
        normalization: normalization ?? this.normalization,
        pricing: pricing ?? this.pricing,
      );
}

/// `PUT /config/catalog` body: strictly `{normalization, pricing}`.
class CatalogUpdateRequest {
  const CatalogUpdateRequest({required this.normalization, required this.pricing});

  final NormalizationConfig normalization;
  final Map<String, ModelPricing> pricing;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'normalization': normalization.toJson(),
        'pricing': pricing.map((key, value) => MapEntry(key, value.toJson())),
      };
}
