import 'json_utils.dart';

/// One calendar day of the yearly heatmap (zero-value days included).
class HeatmapDay {
  const HeatmapDay({this.date = '', this.totalTokens = 0, this.estimatedCostUsd = 0, this.eventCount = 0});

  /// `YYYY-MM-DD`.
  final String date;
  final int totalTokens;
  final double estimatedCostUsd;
  final int eventCount;

  factory HeatmapDay.fromJson(Map<String, dynamic> json) => HeatmapDay(
        date: asString(json['date']),
        totalTokens: asInt(json['total_tokens']),
        estimatedCostUsd: asDouble(json['estimated_cost_usd']),
        eventCount: asInt(json['event_count']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'date': date,
        'total_tokens': totalTokens,
        'estimated_cost_usd': estimatedCostUsd,
        'event_count': eventCount,
      };

  DateTime? get dateTime => DateTime.tryParse(date);
}

/// `GET /heatmap?year=YYYY` response.
class HeatmapResponse {
  const HeatmapResponse({required this.year, this.maxTokens = 0, this.days = const <HeatmapDay>[]});

  final int year;
  final int maxTokens;
  final List<HeatmapDay> days;

  factory HeatmapResponse.fromJson(Map<String, dynamic> json) => HeatmapResponse(
        year: asInt(json['year']),
        maxTokens: asInt(json['max_tokens']),
        days: asList(json['days'], HeatmapDay.fromJson),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'year': year,
        'max_tokens': maxTokens,
        'days': days.map((day) => day.toJson()).toList(growable: false),
      };
}
