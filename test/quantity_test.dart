import 'package:dukkani/core/quantity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Quantity — ملي-وحدات', () {
    test('fromDecimalString يقبل العشري والأرقام المشرقية', () {
      expect(Quantity.fromDecimalString('1.5').milli, 1500);
      expect(Quantity.fromDecimalString('2').milli, 2000);
      expect(Quantity.fromDecimalString('0.25').milli, 250);
      expect(Quantity.fromDecimalString('1.250').milli, 1250);
      expect(Quantity.fromDecimalString('١.٥').milli, 1500);
      expect(Quantity.fromDecimalString('1٫5').milli, 1500);
      expect(Quantity.fromDecimalString('1,5').milli, 1500);
      expect(Quantity.fromDecimalString(' 2.5 ').milli, 2500);
    });

    test('fromDecimalString يرفض غير الصالح', () {
      for (final bad in ['', 'abc', '0', '-1', '1e400', '2000000']) {
        expect(
          () => Quantity.fromDecimalString(bad),
          throwsFormatException,
          reason: bad,
        );
      }
    });

    test('تقريب إجمالي السطر لأقرب قرش', () {
      // 1.5 كجم × 333 قرش = 499.5 → 500
      expect(Quantity.lineTotalFor(1500, 333), 500);
      // 0.333 كجم × 100 = 33.3 → 33
      expect(Quantity.lineTotalFor(333, 100), 33);
      expect(Quantity.lineTotalFor(1000, 100), 100);
      expect(Quantity.lineTotalFor(1, 1), 0);
      expect(const Quantity(2500).lineTotal(4000), 10000);
    });

    test('lineTotalFor يرفض الفيض بدل الالتفاف الصامت', () {
      expect(
        () => Quantity.lineTotalFor(1, Quantity.maxInt64),
        throwsArgumentError,
      );
    });

    test('التنسيق بدون أصفار زائدة', () {
      expect(const Quantity(1500).format(), '1.5');
      expect(const Quantity(1000).format(), '1');
      expect(const Quantity(1250).format(), '1.25');
      expect(const Quantity(1001).format(), '1.001');
      expect(const Quantity(0).format(), '0');
      expect(const Quantity(1500).formatWithUnit('كجم'), '1.5 كجم');
    });
  });
}
