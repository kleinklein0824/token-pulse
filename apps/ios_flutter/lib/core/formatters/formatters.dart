import 'package:intl/intl.dart';

/// Number / date formatting helpers. All numeric displays in the UI go through
/// these so the dashboard keeps a single, testable formatting policy.

final NumberFormat _intFormat = NumberFormat.decimalPattern('en_US');

/// Full integer with thousands separators, e.g. `1,250,000`.
String formatInt(num value) => _intFormat.format(value.round());

/// Compact token count: `999`, `1.3K`, `25.1K`, `1.25M`, `2.4B`.
String formatCompact(num value) {
  final sign = value < 0 ? '-' : '';
  final abs = value.abs();
  if (abs >= 1000000000) return '$sign${_compact(abs / 1000000000, 2)}B';
  if (abs >= 1000000) return '$sign${_compact(abs / 1000000, 2)}M';
  if (abs >= 1000) return '$sign${_compact(abs / 1000, 1)}K';
  return '$sign${abs.round()}';
}

String _compact(double value, int maxDecimals) {
  // Fewer decimals as the mantissa grows: 1.25M, 25.1K, 125K.
  final decimals = value >= 100 ? 0 : (value >= 10 ? 1 : maxDecimals);
  var text = value.toStringAsFixed(decimals);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
  return text;
}

/// USD amount. Small non-zero amounts keep up to 4 decimals (trimmed to >= 2).
/// `null` renders as an em dash.
String formatUsd(double? value, {int decimals = 2}) {
  if (value == null) return '—';
  final abs = value.abs();
  if (abs > 0 && abs < 1 && decimals == 2) {
    var text = value.toStringAsFixed(4);
    text = text.replaceFirst(RegExp(r'0{1,2}$'), '');
    final parts = text.split('.');
    final fraction = parts.length > 1 ? parts[1] : '';
    if (fraction.length < 2) {
      text = '${parts[0]}.${fraction.padRight(2, '0')}';
    }
    return '\$$text';
  }
  return NumberFormat.currency(symbol: '\$', decimalDigits: decimals, locale: 'en_US').format(value);
}

/// Ratio (0..1) as a percentage with one decimal; `null` renders as an em dash.
String formatPercent(double? ratio, {int decimals = 1}) {
  if (ratio == null) return '—';
  return '${(ratio * 100).toStringAsFixed(decimals)}%';
}

/// Effective cost per million tokens, e.g. `$2.47/M`; `null` renders as an em dash.
String formatRatePerMtok(double? value) {
  if (value == null) return '—';
  return '${formatUsd(value)}/M';
}

/// Parse an ISO-8601 timestamp (UTC from the server) into a local DateTime.
DateTime? parseIso(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  return DateTime.tryParse(iso)?.toLocal();
}

/// `MM-dd HH:mm` in local time; `—` when null / unparseable.
String formatDateTime(DateTime? dt) {
  if (dt == null) return '—';
  return DateFormat('MM-dd HH:mm').format(dt.toLocal());
}

/// `yyyy-MM-dd HH:mm:ss` in local time; `—` when null / unparseable.
String formatDateTimeFull(DateTime? dt) {
  if (dt == null) return '—';
  return DateFormat('yyyy-MM-dd HH:mm:ss').format(dt.toLocal());
}

/// Format an ISO string directly; `—` when null / unparseable.
String formatIsoDateTime(String? iso) => formatDateTime(parseIso(iso));

/// `yyyy-MM-dd` for a local DateTime.
String formatDate(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

/// Relative time in Chinese: 刚刚 / N 分钟前 / N 小时前 / N 天前, then absolute.
String formatRelativeTime(DateTime? dt, {DateTime? now}) {
  if (dt == null) return '—';
  final local = dt.toLocal();
  final reference = (now ?? DateTime.now()).toLocal();
  final diff = reference.difference(local);
  if (diff.isNegative) return formatDateTime(local);
  if (diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 30) return '${diff.inDays} 天前';
  return formatDateTime(local);
}

/// Hourly bucket key `YYYY-MM-DDTHH` -> `HH:00`.
String formatHourKey(String key) {
  final idx = key.indexOf('T');
  if (idx < 0 || idx + 1 >= key.length) return key;
  return '${key.substring(idx + 1)}:00';
}

/// Daily bucket key `YYYY-MM-DD` -> `MM-dd`.
String formatDayKey(String key) {
  if (key.length >= 10) return key.substring(5, 10);
  return key;
}

/// `today` / `7d` / `30d` -> Chinese label.
String rangeLabel(String range) {
  switch (range) {
    case 'today':
      return '今日';
    case '7d':
      return '近 7 天';
    case '30d':
      return '近 30 天';
    case 'custom':
      return '自定义';
    default:
      return range;
  }
}
