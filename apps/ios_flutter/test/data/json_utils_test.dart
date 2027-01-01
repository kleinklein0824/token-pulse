import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/data/models/json_utils.dart';

void main() {
  group('asInt / asIntOrNull', () {
    test('accepts ints, integral doubles and trimmed numeric strings', () {
      expect(asInt(42), 42);
      expect(asInt(42.9), 42);
      expect(asInt(' 42 '), 42);
      expect(asInt('42.0'), 42);
      expect(asInt('1e3'), 1000);
      expect(asInt('-12.9'), -12);
      expect(asIntOrNull(' 7 '), 7);
      expect(asIntOrNull(7.0), 7);
    });

    test('invalid, non-finite and overflowing values use the fallback or null', () {
      expect(asInt(null, 5), 5);
      expect(asInt('abc', 5), 5);
      expect(asInt('', 5), 5);
      expect(asInt(double.nan, 5), 5);
      expect(asInt(double.infinity, 5), 5);
      expect(asInt(double.negativeInfinity, 5), 5);
      expect(asInt('NaN', 5), 5);
      expect(asInt('Infinity', 5), 5);
      expect(asInt(1e30, 5), 5);
      expect(asIntOrNull(double.nan), isNull);
      expect(asIntOrNull(double.infinity), isNull);
      expect(asIntOrNull(1e30), isNull);
      expect(asIntOrNull('12.5abc'), isNull);
      expect(asIntOrNull(<String, dynamic>{}), isNull);
    });
  });

  group('asDouble / asDoubleOrNull', () {
    test('accepts numbers and trimmed finite numeric strings', () {
      expect(asDouble(3), 3.0);
      expect(asDouble(' 0.64 '), 0.64);
      expect(asDouble('1e-2'), 0.01);
      expect(asDoubleOrNull(' 1.5 '), 1.5);
      expect(asDoubleOrNull(2), 2.0);
    });

    test('NaN, Infinity and garbage never leak into totals', () {
      expect(asDouble(double.nan, 1.5), 1.5);
      expect(asDouble(double.infinity), 0.0);
      expect(asDouble('NaN', 1.5), 1.5);
      expect(asDouble('Infinity', 1.5), 1.5);
      expect(asDouble('-Infinity', 1.5), 1.5);
      expect(asDouble('1e400', 1.5), 1.5);
      expect(asDouble(null, 1.5), 1.5);
      expect(asDoubleOrNull(double.nan), isNull);
      expect(asDoubleOrNull(double.infinity), isNull);
      expect(asDoubleOrNull('NaN'), isNull);
      expect(asDoubleOrNull('Infinity'), isNull);
      expect(asDoubleOrNull(''), isNull);
    });
  });

  group('asBool and containers', () {
    test('non-finite numeric bools are false', () {
      expect(asBool(true), isTrue);
      expect(asBool(1), isTrue);
      expect(asBool(0), isFalse);
      expect(asBool(double.nan), isFalse);
      expect(asBool(double.infinity), isFalse);
      expect(asBool('true', true), isTrue);
    });

    test('non-string map keys are stringified instead of throwing', () {
      final map = asJsonMap(<dynamic, dynamic>{1: 'one', 'two': 2});
      expect(map, <String, dynamic>{'1': 'one', 'two': 2});
      final list = asList<Map<String, dynamic>>(<dynamic>[
        <dynamic, dynamic>{1: 'one'},
        'ignored',
      ], (item) => item);
      expect(list, <Map<String, dynamic>>[
        <String, dynamic>{'1': 'one'},
      ]);
      final parsed = asMapOf<int>(<dynamic, dynamic>{
        'a': <dynamic, dynamic>{'n': 3},
        'b': 'x',
      }, (item) => asInt(item['n']));
      expect(parsed, <String, int>{'a': 3});
    });
  });
}
