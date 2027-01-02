import 'json_utils.dart';

/// Aggregate counters shared by every matrix / summary payload (13 fields).
class Aggregates {
  const Aggregates({
    this.totalTokens = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.reasoningTokens = 0,
    this.unclassifiedTokens = 0,
    this.eventCount = 0,
    this.estimatedCostUsd = 0,
    this.pricedEventCount = 0,
    this.cacheHitRate,
    this.cacheSavingsUsd = 0,
    this.inputOutputRatio,
  });

  final int totalTokens;
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;
  final int unclassifiedTokens;
  final int eventCount;
  final double estimatedCostUsd;
  final int pricedEventCount;

  /// `cache_read_tokens / (input + cache_read + cache_write)`; null when empty.
  final double? cacheHitRate;

  /// Net USD saved by prompt caching versus paying the input rate for cache reads.
  final double cacheSavingsUsd;

  /// `input_tokens / output_tokens`; null when output is 0.
  final double? inputOutputRatio;

  static const Aggregates zero = Aggregates();

  factory Aggregates.fromJson(Map<String, dynamic> json) => Aggregates(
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

  Map<String, dynamic> toJson() => <String, dynamic>{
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

  /// `input + cache_read + cache_write` — the prompt-side denominator used
  /// for local cache-rate fallbacks when the server leaves the rate null.
  int get promptSideTokens => inputTokens + cacheReadTokens + cacheWriteTokens;
}

/// Resolved query range echoed back by the server.
class RangeInfo {
  const RangeInfo({required this.preset, this.fromDate, this.toDate, this.tzOffsetMinutes = 0});

  final String preset; // today | 7d | 30d | custom
  final String? fromDate;
  final String? toDate;
  final int tzOffsetMinutes;

  factory RangeInfo.fromJson(Map<String, dynamic> json) => RangeInfo(
        preset: asString(json['preset'], 'today'),
        fromDate: asStringOrNull(json['from_date']),
        toDate: asStringOrNull(json['to_date']),
        tzOffsetMinutes: asInt(json['tz_offset_minutes']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'preset': preset,
        if (fromDate != null) 'from_date': fromDate,
        if (toDate != null) 'to_date': toDate,
        'tz_offset_minutes': tzOffsetMinutes,
      };
}

/// One bucket of the daily / hourly trend.
class TrendPoint {
  const TrendPoint({
    this.key = '',
    this.totalTokens = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.reasoningTokens = 0,
    this.estimatedCostUsd = 0,
    this.eventCount = 0,
  });

  /// `YYYY-MM-DD` for daily points, `HH:00` for hourly points.
  final String key;
  final int totalTokens;
  final int inputTokens;
  final int outputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;
  final double estimatedCostUsd;
  final int eventCount;

  factory TrendPoint.fromJson(Map<String, dynamic> json) => TrendPoint(
        key: asString(json['key']),
        totalTokens: asInt(json['total_tokens']),
        inputTokens: asInt(json['input_tokens']),
        outputTokens: asInt(json['output_tokens']),
        cacheReadTokens: asInt(json['cache_read_tokens']),
        cacheWriteTokens: asInt(json['cache_write_tokens']),
        reasoningTokens: asInt(json['reasoning_tokens']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        eventCount: asInt(json['event_count']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'key': key,
        'total_tokens': totalTokens,
        'input_tokens': inputTokens,
        'output_tokens': outputTokens,
        'cache_read_tokens': cacheReadTokens,
        'cache_write_tokens': cacheWriteTokens,
        'reasoning_tokens': reasoningTokens,
        'estimated_cost_usd': estimatedCostUsd,
        'event_count': eventCount,
      };
}

class TrendData {
  const TrendData({this.daily = const <TrendPoint>[], this.hourly = const <TrendPoint>[]});

  final List<TrendPoint> daily;
  final List<TrendPoint> hourly;

  factory TrendData.fromJson(Map<String, dynamic> json) => TrendData(
        daily: asList(json['daily'], TrendPoint.fromJson),
        hourly: asList(json['hourly'], TrendPoint.fromJson),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'daily': daily.map((point) => point.toJson()).toList(growable: false),
        'hourly': hourly.map((point) => point.toJson()).toList(growable: false),
      };
}
