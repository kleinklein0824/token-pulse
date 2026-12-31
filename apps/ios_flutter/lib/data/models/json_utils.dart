/// Lenient JSON readers shared by every response model. They never throw on a
/// missing or mistyped field so a partial server response cannot crash the UI.
Map<String, dynamic> asJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return const <String, dynamic>{};
}

int asInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? asIntOrNull(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double asDouble(Object? value, [double fallback = 0]) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

double? asDoubleOrNull(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

bool asBool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  return fallback;
}

String asString(Object? value, [String fallback = '']) {
  if (value is String) return value;
  if (value == null) return fallback;
  return value.toString();
}

String? asStringOrNull(Object? value) => value is String ? value : null;

DateTime? asDateTime(Object? value) => value is String ? DateTime.tryParse(value) : null;

List<String> asStringList(Object? value) {
  if (value is! List) return <String>[];
  return value.whereType<String>().toList(growable: false);
}

List<T> asList<T>(Object? value, T Function(Map<String, dynamic>) parser) {
  if (value is! List) return <T>[];
  return value.whereType<Map>().map((item) => parser(item.cast<String, dynamic>())).toList(growable: false);
}

Map<String, T> asMapOf<T>(Object? value, T Function(Map<String, dynamic>) parser) {
  if (value is! Map) return <String, T>{};
  final result = <String, T>{};
  value.forEach((key, item) {
    if (item is Map) result[key.toString()] = parser(item.cast<String, dynamic>());
  });
  return result;
}
