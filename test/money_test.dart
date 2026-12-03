import 'package:dukkani/core/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Money — أعداد صحيحة بالقروش', () {
    test('التنسيق بأرقام غربية وفواصل آلاف ولحق ج.س', () {
      expect(const Money(0).format(), '0 ج.س');
      expect(const Money(100).format(), '1 ج.س');
      expect(const Money(3000).format(), '30 ج.س');
      expect(const Money(125000).format(), '1,250 ج.س');
      expect(const Money(125050).format(), '1,250.50 ج.س');
      expect(const Money(-2500).format(), '-25 ج.س');
      expect(const Money(123456789).format(), '1,234,567.89 ج.س');
      expect(Money.formatPiasters(72100), '721 ج.س');
    });

    test('fromPounds يضرب في 100', () {
      expect(Money.fromPounds(30).piasters, 3000);
      expect(Money.fromPounds(0).piasters, 0);
    });

    test('fromPounds يرفض الفيض بدل الالتفاف الصامت', () {
      expect(
        () => Money.fromPounds(Money.maxPounds + 1),
        throwsArgumentError,
      );
    });

    test('العمليات والمقارنات', () {
      expect((const Money(1000) + const Money(250)).piasters, 1250);
      expect((const Money(1000) - const Money(250)).piasters, 750);
      expect((-const Money(100)).piasters, -100);
      expect(const Money(100) < const Money(200), isTrue);
      expect(const Money(200) <= const Money(200), isTrue);
      expect(const Money(300) > const Money(200), isTrue);
      expect(const Money(0).isZero, isTrue);
      expect(const Money(5).isPositive, isTrue);
      expect(const Money(-5).isNegative, isTrue);
      expect(const Money(100), const Money(100));
    });
  });

  group('Money.tryParsePoundsToPiasters — إدخال التاجر', () {
    test('أعداد صحيحة وعشرية', () {
      expect(Money.tryParsePoundsToPiasters('30'), 3000);
      expect(Money.tryParsePoundsToPiasters('30.5'), 3050);
      expect(Money.tryParsePoundsToPiasters('30.55'), 3055);
      expect(Money.tryParsePoundsToPiasters('  30  '), 3000);
    });

    test('أرقام مشرقية وفاصلة عشرية عربية', () {
      expect(Money.tryParsePoundsToPiasters('٣٠'), 3000);
      expect(Money.tryParsePoundsToPiasters('٣٠٫٥'), 3050);
      expect(Money.tryParsePoundsToPiasters('30,5'), 3050);
    });

    test('فاصلة آلاف تُزال لا تُقرأ عشرية', () {
      expect(Money.tryParsePoundsToPiasters('1,250'), 125000);
      expect(Money.tryParsePoundsToPiasters('1,250,000'), 125000000);
    });

    test('يرفض غير الصالح', () {
      expect(Money.tryParsePoundsToPiasters(''), isNull);
      expect(Money.tryParsePoundsToPiasters('abc'), isNull);
      expect(Money.tryParsePoundsToPiasters('0'), isNull);
      expect(Money.tryParsePoundsToPiasters('-5'), isNull);
      // أكثر من خانتين عشريتين — خطأ إدخال لا تقريب صامت.
      expect(Money.tryParsePoundsToPiasters('30.555'), isNull);
    });

    test('poundsString يعاد تحليله دون فقد', () {
      expect(Money.poundsString(3000), '30');
      expect(Money.poundsString(3050), '30.50');
      expect(Money.poundsString(125000), '1250');
      expect(
        Money.tryParsePoundsToPiasters(Money.poundsString(125050)),
        125050,
      );
    });
  });
}
