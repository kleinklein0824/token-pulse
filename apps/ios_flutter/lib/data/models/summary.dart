import 'common.dart';
import 'json_utils.dart';

/// `GET /summary` response.
class SummaryResponse {
  const SummaryResponse({required this.range, this.totals = Aggregates.zero, this.trend = const TrendData(), this.generatedAt});

  final RangeInfo range;
  final Aggregates totals;
  final TrendData trend;
  final String? generatedAt;

  factory SummaryResponse.fromJson(Map<String, dynamic> json) => SummaryResponse(
        range: RangeInfo.fromJson(asJsonMap(json['range'])),
        totals: Aggregates.fromJson(asJsonMap(json['totals'])),
        trend: TrendData.fromJson(asJsonMap(json['trend'])),
        generatedAt: asStringOrNull(json['generated_at']),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'range': range.toJson(),
        'totals': totals.toJson(),
        'trend': trend.toJson(),
        if (generatedAt != null) 'generated_at': generatedAt,
      };
}
