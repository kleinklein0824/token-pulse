import 'common.dart';
import 'json_utils.dart';

/// One anonymized project row from `GET /matrix/projects`.
///
/// [projectHash] is a salted SHA-256 (never a path) and [shortLabel] is the
/// server-derived anonymous label (`PRJ · a3f9c1`). Any user-friendly alias is
/// stored only on this device and never leaves it.
class ProjectUsageItem extends Aggregates {
  ProjectUsageItem({
    this.projectHash = '',
    this.shortLabel = '',
    this.tokenShare = 0,
    this.avgTokensPerCall = 0,
    this.sessionCount = 0,
    this.avgTokensPerSession = 0,
    this.primaryHarness = '',
    this.primaryModel = '',
    this.primaryVendor = '',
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

  final String projectHash;
  final String shortLabel;
  final double tokenShare;
  final double avgTokensPerCall;
  final int sessionCount;
  final double avgTokensPerSession;
  final String primaryHarness;
  final String primaryModel;
  final String primaryVendor;

  /// Anonymous label shown when no local alias exists.
  String get anonymousLabel => shortLabel.isEmpty ? 'PRJ · ${projectHash.isEmpty ? 'unknown' : projectHash.substring(0, projectHash.length < 6 ? projectHash.length : 6)}' : shortLabel;

  factory ProjectUsageItem.fromJson(Map<String, dynamic> json) {
    final base = Aggregates.fromJson(json);
    return ProjectUsageItem(
      projectHash: asString(json['project_hash']),
      shortLabel: asString(json['short_label']),
      tokenShare: asDouble(json['token_share']),
      avgTokensPerCall: asDouble(json['avg_tokens_per_call']),
      sessionCount: asInt(json['session_count']),
      avgTokensPerSession: asDouble(json['avg_tokens_per_session']),
      primaryHarness: asString(json['primary_harness']),
      primaryModel: asString(json['primary_model']),
      primaryVendor: asString(json['primary_vendor']),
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
        'project_hash': projectHash,
        'short_label': shortLabel,
        'token_share': tokenShare,
        'avg_tokens_per_call': avgTokensPerCall,
        'session_count': sessionCount,
        'avg_tokens_per_session': avgTokensPerSession,
        'primary_harness': primaryHarness,
        'primary_model': primaryModel,
        'primary_vendor': primaryVendor,
      };
}

/// `GET /matrix/projects` response.
class ProjectOverviewResponse {
  const ProjectOverviewResponse({
    required this.range,
    this.overall = Aggregates.zero,
    this.projects = const <ProjectUsageItem>[],
    this.totalProjects = 0,
    this.generatedAt,
  });

  final RangeInfo range;
  final Aggregates overall;
  final List<ProjectUsageItem> projects;
  final int totalProjects;
  final String? generatedAt;

  factory ProjectOverviewResponse.fromJson(Map<String, dynamic> json) => ProjectOverviewResponse(
        range: RangeInfo.fromJson(asJsonMap(json['range'])),
        overall: Aggregates.fromJson(asJsonMap(json['overall'])),
        projects: asList(json['projects'], ProjectUsageItem.fromJson),
        totalProjects: asInt(json['total_projects']),
        generatedAt: asStringOrNull(json['generated_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'range': range.toJson(),
        'overall': overall.toJson(),
        'projects': projects.map((item) => item.toJson()).toList(growable: false),
        'total_projects': totalProjects,
        if (generatedAt != null) 'generated_at': generatedAt,
      };
}
