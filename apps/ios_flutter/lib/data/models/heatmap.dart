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

  factory HeatmapResponse.fromJson(Map<String, dynamic> json) {
    final days = asList(json['days'], HeatmapDay.fromJson);
    var maxTokens = asInt(json['max_tokens']);
    // `max_tokens` scales the colour steps; a missing or stale value (0 or
    // below the busiest day) would flatten every cell to level 0. Derive the
    // effective maximum from the days themselves when the server value is
    // inconsistent so the calendar always renders meaningful intensity.
    for (final day in days) {
      if (day.totalTokens > maxTokens) maxTokens = day.totalTokens;
    }
    return HeatmapResponse(year: asInt(json['year']), maxTokens: maxTokens, days: days);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'year': year,
        'max_tokens': maxTokens,
        'days': days.map((day) => day.toJson()).toList(growable: false),
      };
}

/// `GET /heatmap/years` response: every year that has heatmap data, including
/// the current year. The server may answer in ascending or descending order;
/// [years] is normalized on parse to unique valid years sorted newest first.
class HeatmapYearsResponse {
  const HeatmapYearsResponse({this.years = const <int>[]});

  /// Valid four-digit calendar years, de-duplicated, sorted descending
  /// (newest first) so a year selector can render the list directly.
  final List<int> years;

  factory HeatmapYearsResponse.fromJson(Map<String, dynamic> json) =>
      HeatmapYearsResponse(years: normalizeHeatmapYears(json['years']));

  Map<String, dynamic> toJson() => <String, dynamic>{
        'years': years,
      };
}

/// Normalizes a raw `years` payload into unique valid years sorted newest
/// first. Accepts ascending or descending server order and ignores malformed
/// entries instead of throwing.
List<int> normalizeHeatmapYears(Object? raw) {
  if (raw is! List) return const <int>[];
  final unique = <int>{};
  for (final item in raw) {
    final year = asIntOrNull(item);
    if (year != null && year >= 1970 && year <= 9999) unique.add(year);
  }
  if (unique.isEmpty) return const <int>[];
  final sorted = unique.toList()..sort((a, b) => b.compareTo(a));
  return List<int>.unmodifiable(sorted);
}
