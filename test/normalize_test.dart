import 'package:dukkani/core/search/normalize.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('normalizeArabic — تطبيع البحث العربي', () {
    test('توحيد أشكال الألف والهمزة', () {
      expect(normalizeArabic('أحمد'), 'احمد');
      expect(normalizeArabic('إبراهيم'), 'ابراهيم');
      expect(normalizeArabic('آمنة'), 'امنه');
      expect(normalizeArabic('مؤمن'), 'مومن');
      expect(normalizeArabic('قارئ'), 'قاري');
    });

    test('التاء المربوطة والألف المقصورة', () {
      expect(normalizeArabic('مدرسة'), 'مدرسه');
      expect(normalizeArabic('موسى'), 'موسي');
    });

    test('إزالة التشكيل والتطويل', () {
      expect(normalizeArabic('سُكَّر'), 'سكر');
      expect(normalizeArabic('الـتـطـويـل'), 'التطويل');
      expect(normalizeArabic('بِسْم'), 'بسم');
    });

    test('طيّ المسافات والفراغات', () {
      expect(normalizeArabic('  سكر   أبيض  '), 'سكر ابيض');
    });

    test('النص السليم يبقى كما هو', () {
      expect(normalizeArabic('شاي'), 'شاي');
      expect(normalizeArabic('سكر'), 'سكر');
    });
  });

  group('escapeLikePattern — هروب أحرف LIKE', () {
    test('يهرب % و _ و \\', () {
      expect(escapeLikePattern('100%'), r'100\%');
      expect(escapeLikePattern('a_b'), r'a\_b');
      expect(escapeLikePattern(r'a\b'), r'a\\b');
      expect(escapeLikePattern('سكر'), 'سكر');
    });
  });
}
