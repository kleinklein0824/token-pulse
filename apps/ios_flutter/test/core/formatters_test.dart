import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/formatters/formatters.dart';

void main() {
  group('number formatting', () {
    test('formatInt adds thousands separators', () {
      expect(formatInt(0), '0');
      expect(formatInt(999), '999');
      expect(formatInt(128000), '128,000');
      expect(formatInt(1250000), '1,250,000');
      expect(formatInt(double.nan), '—');
      expect(formatInt(double.infinity), '—');
      expect(formatInt(double.negativeInfinity), '—');
      expect(formatInt(1e21), '1,000,000,000,000,000,000,000');
    });

    test('formatCompact switches units', () {
      expect(formatCompact(0), '0');
      expect(formatCompact(999), '999');
      expect(formatCompact(1000), '1K');
      expect(formatCompact(1280), '1.3K');
      expect(formatCompact(12800), '12.8K');
      expect(formatCompact(128000), '128K');
      expect(formatCompact(1250000), '1.25M');
      expect(formatCompact(2500000), '2.5M');
      expect(formatCompact(2400000000), '2.4B');
      expect(formatCompact(999999), '1M');
      expect(formatCompact(999999999), '1B');
      expect(formatCompact(999999999999), '1T');
      expect(formatCompact(1e12), '1T');
      expect(formatCompact(-0.4), '0');
      expect(formatCompact(-1280), '-1.3K');
      expect(formatCompact(double.nan), '—');
      expect(formatCompact(double.infinity), '—');
    });

    test('formatUsd handles normal, tiny and null values', () {
      expect(formatUsd(null), '—');
      expect(formatUsd(0), r'$0.00');
      expect(formatUsd(1.23), r'$1.23');
      expect(formatUsd(1234.5), r'$1,234.50');
      expect(formatUsd(0.5), r'$0.50');
      expect(formatUsd(0.0123), r'$0.0123');
      expect(formatUsd(0.01), r'$0.01');
      expect(formatUsd(12.3456, decimals: 3), r'$12.346');
      expect(formatUsd(-0.0123), r'-$0.0123');
      expect(formatUsd(-0.5), r'-$0.50');
      expect(formatUsd(-1.23), r'-$1.23');
      expect(formatUsd(-0.00001), r'$0.00');
      expect(formatUsd(double.nan), '—');
      expect(formatUsd(double.infinity), '—');
    });

    test('formatPercent and formatRatePerMtok handle null', () {
      expect(formatPercent(null), '—');
      expect(formatPercent(0.64), '64.0%');
      expect(formatPercent(0.64, decimals: 0), '64%');
      expect(formatPercent(0.6667, decimals: 1), '66.7%');
      expect(formatPercent(double.nan), '—');
      expect(formatPercent(double.infinity), '—');
      expect(formatRatePerMtok(null), '—');
      expect(formatRatePerMtok(3.2), r'$3.20/M');
      expect(formatRatePerMtok(1.05), r'$1.05/M');
      expect(formatRatePerMtok(double.nan), '—');
      expect(formatRatePerMtok(double.infinity), '—');
    });
  });

  group('date formatting', () {
    test('parseIso converts to local time and tolerates bad input', () {
      expect(parseIso(null), isNull);
      expect(parseIso(''), isNull);
      expect(parseIso('nope'), isNull);
      final parsed = parseIso('2026-03-15T02:00:00.000Z');
      expect(parsed, isNotNull);
      expect(parsed!.isUtc, isFalse);
      expect(parsed.toUtc(), DateTime.utc(2026, 3, 15, 2));
    });

    test('formatDateTime / formatIsoDateTime render local time or an em dash', () {
      final local = DateTime(2026, 3, 15, 10, 5);
      expect(formatDateTime(local), '03-15 10:05');
      expect(formatDateTimeFull(local), '2026-03-15 10:05:00');
      expect(formatDateTime(null), '—');
      expect(formatIsoDateTime(null), '—');
      expect(formatIsoDateTime('bad'), '—');
      expect(formatIsoDateTime(local.toUtc().toIso8601String()), '03-15 10:05');
      expect(formatDate(local), '2026-03-15');
    });

    test('formatRelativeTime', () {
      final now = DateTime(2026, 3, 15, 12, 0);
      expect(formatRelativeTime(null), '—');
      expect(formatRelativeTime(now.subtract(const Duration(seconds: 10)), now: now), '刚刚');
      expect(formatRelativeTime(now.subtract(const Duration(minutes: 5)), now: now), '5 分钟前');
      expect(formatRelativeTime(now.subtract(const Duration(hours: 3)), now: now), '3 小时前');
      expect(formatRelativeTime(now.subtract(const Duration(days: 2)), now: now), '2 天前');
      expect(formatRelativeTime(now.add(const Duration(minutes: 5)), now: now), '03-15 12:05');
    });

    test('bucket key and range labels', () {
      expect(formatHourKey('2026-03-15T02'), '02:00');
      expect(formatHourKey('opaque'), 'opaque');
      expect(formatDayKey('2026-03-15'), '03-15');
      expect(rangeLabel('today'), '今日');
      expect(rangeLabel('7d'), '近 7 天');
      expect(rangeLabel('30d'), '近 30 天');
      expect(rangeLabel('custom'), '自定义');
      expect(rangeLabel('weird'), 'weird');
    });
  });

  group('constants', () {
    test('widget keys are snake_case and the placeholder app group is documented', () {
      for (final key in AppConstants.widgetKeys) {
        expect(RegExp(r'^[a-z0-9_]+$').hasMatch(key), isTrue, reason: key);
      }
      expect(AppConstants.appGroupId, 'group.com.example.tokenpulse');
      expect(AppConstants.widgetKind, 'TokenPulseWidget');
      expect(AppConstants.selectableRanges, <String>['today', '7d', '30d']);
      expect(AppConstants.requestTimeout, const Duration(seconds: 15));
    });

    test('harnessDisplayName prefers the catalog and prettifies unknown slugs', () {
      expect(harnessDisplayName('claude-code'), 'Claude Code');
      expect(harnessDisplayName('deepseek-harness'), 'DeepSeek Harness (dsh)');
      expect(harnessDisplayName('my-custom-harness'), 'My Custom Harness');
      expect(harnessDisplayName('weird id'), 'weird id');
      expect(harnessDisplayName(''), '');
    });
  });
}
