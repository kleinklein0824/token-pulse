/// Lenient JSON readers shared by every response model. They never throw on a
/// missing or mistyped field so a partial server response cannot crash the UI.
Map<String, dynamic> asJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    final result = <String, dynamic>{};
    for (final entry in value.entries) {
      result[entry.key is String ? entry.key as String : entry.key.toString()] = entry.value;
    }
    return result;
  }
  return const <String, dynamic>{};
}

/// Largest double strictly below 2^63; values at or beyond it cannot be
/// converted to a 64-bit int without overflow/undefined behaviour.
const double _int64ExclusiveLimit = 9223372036854775808.0;

int? _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) {
    if (!value.isFinite || value.abs() >= _int64ExclusiveLimit) return null;
    return value.toInt();
  }
  if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return null;
    final direct = int.tryParse(text);
    if (direct != null) return direct;
    // Accept an integer written with a decimal/exponent form ("12.0", "1e3")
    // while still rejecting NaN/Infinity and out-of-range values.
    final parsed = double.tryParse(text);
    if (parsed != null && parsed.isFinite && parsed.abs() < _int64ExclusiveLimit) return parsed.toInt();
  }
  return null;
}

int asInt(Object? value, [int fallback = 0]) {
  return _readInt(value) ?? fallback;
}

int? asIntOrNull(Object? value) => _readInt(value);

double? _readDouble(Object? value) {
  double? parsed;
  if (value is num) {
    parsed = value.toDouble();
  } else if (value is String) {
    final text = value.trim();
    if (text.isEmpty) return null;
    parsed = double.tryParse(text);
  }
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

double asDouble(Object? value, [double fallback = 0]) {
  return _readDouble(value) ?? fallback;
}

double? asDoubleOrNull(Object? value) => _readDouble(value);

bool asBool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value.isFinite && value != 0;
  return fallback;
}

String asString(Object? value, [String fallback = '']) {
  if (value is String) return value;
  if (value == null) return fallback;
  return value.toString();
}

String? asStringOrNull(Object? value) => value is String ? value : null;

DateTime? asDateTime(Object? value) => value is String ? DateTime.tryParse(value.trim()) : null;

List<String> asStringList(Object? value) {
  if (value is! List) return <String>[];
  return value.whereType<String>().toList(growable: false);
}

List<T> asList<T>(Object? value, T Function(Map<String, dynamic>) parser) {
  if (value is! List) return <T>[];
  return value.whereType<Map>().map((item) => parser(asJsonMap(item))).toList(growable: false);
}

Map<String, T> asMapOf<T>(Object? value, T Function(Map<String, dynamic>) parser) {
  if (value is! Map) return <String, T>{};
  final result = <String, T>{};
  value.forEach((key, item) {
    if (item is Map) result[key.toString()] = parser(asJsonMap(item));
  });
  return result;
}
