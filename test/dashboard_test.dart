import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/l10n/strings_ar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  // لا `pumpAndSettle` بعد ضخ البوابة: فتح القاعدة عمل قرص حقيقي
  // يتوقف في async المزيفة، ومؤشر التحميل يدور بلا نهاية.
  // انظر `test_helpers.dart` (`flushRealAsyncChain`).
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(StartupGate(openDatabase: openMemoryDb));
    await flushRealAsyncChain(tester);
  }

  testWidgets('الداش بورد تفتح بالعربية RTL وتشرح ماذا يفعل التطبيق',
      (tester) async {
    await pumpApp(tester);

    expect(find.text(StringsAr.dashboardEmptyTitle), findsOneWidget);
    expect(find.text(StringsAr.dashboardEmptyBody), findsOneWidget);
    expect(find.text(StringsAr.dashboardEmptyHint), findsOneWidget);

    final directionality =
        tester.widget<Directionality>(find.byType(Directionality).first);
    expect(directionality.textDirection, TextDirection.rtl);
  });

  testWidgets('بطاقات الملخص تبدأ بأصفار في حالة الفراغ', (tester) async {
    await pumpApp(tester);

    expect(find.text(StringsAr.todaySales), findsOneWidget);
    expect(find.text(StringsAr.todayExpenses), findsOneWidget);
    expect(find.text(StringsAr.todayNetProfit), findsOneWidget);
    // المبيعات والمصروفات والصافي — كلها صفر في قاعدة فارغة
    // (الصافي 0 لا «—» لأن لا بيع بلا تكلفة بعد).
    expect(find.text('0 ${StringsAr.currencySymbol}'), findsNWidgets(3));
  });

  testWidgets('أزرار الوصول السريع تنتقل إلى شاشاتها',
      (tester) async {
    await pumpApp(tester);

    // الأصناف والمخزون شاشة واحدة مدمجة (قرار المستخدم 2026-12-03)
    // وشاشة حقيقية من المرحلة 4 — لا هيكل مؤقت بعد.
    // لا `pumpAndSettle` بعد الضغطة: الشاشة تحمّل من قاعدة
    // بيانات حقيقية ومؤشر التحميل يدور حتى يكتمل التحميل
    // (نفس صنف عطل بوابة الإقلاع في المرحلة 2).
    await tester.tap(find.text(StringsAr.itemsAndStock));
    // إكمال حركة الانتقال أولًا — ضخة بلا مدة تبقي الدفع
    // نصف مكتمل فيُبتلع الرجوع بعدها.
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    expect(find.text(StringsAr.addItem), findsOneWidget);
    expect(find.text(StringsAr.itemsStockEmptyTitle), findsOneWidget);

    // الرجوع بزر الرجوع في نظام أندرويد (المسار الذي يعمل في
    // الاختبار — انظر ملاحظات المرحلة 4 عن زر الرجوع في الشريط).
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    await tester.tap(find.text(StringsAr.sale));
    // شاشة البيع حقيقية من المرحلة 5 — تحمّل من قاعدة بيانات
    // حقيقية، فلا `pumpAndSettle` (مؤشر التحميل يدور حتى يكتمل
    // التحميل — نفس صنف عطل بوابة الإقلاع في المرحلة 2).
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    expect(find.byKey(const Key('saleSearchField')), findsOneWidget);
    expect(find.text(StringsAr.saleEmptyTitle), findsOneWidget);
  });
}
