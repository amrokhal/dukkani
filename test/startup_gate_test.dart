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

  // ملاحظة: لا `pumpAndSettle` بعد ضخ البوابة أبدًا. فتح قاعدة
  // البيانات عمل قرص حقيقي يتوقف في منطقة async المزيفة حتى يُستدعى
  // runAsync، ومؤشر التحميل يدور بلا نهاية — فيتوقف pumpAndSettle
  // للأبد. النمط الصحيح: `flushRealAsyncChain` ثم `pump` (مجرَّب
  // في تحميل). انظر `test_helpers.dart`.
  testWidgets('يعرض التحميل ثم الداش بورد عند نجاح فتح قاعدة البيانات',
      (tester) async {
    await tester.pumpWidget(StartupGate(openDatabase: openMemoryDb));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await flushRealAsyncChain(tester);
    expect(find.text(StringsAr.dashboardEmptyTitle), findsOneWidget);
  });

  testWidgets(
      'يعرض الخطأ على الشاشة مع زر إعادة محاولة عند فشل فتح قاعدة البيانات',
      (tester) async {
    var attempts = 0;
    Future<Database> failingThenOk() async {
      attempts++;
      if (attempts == 1) {
        throw Exception('قاعدة البيانات لا تفتح (اختبار)');
      }
      return openMemoryDb();
    }

    await tester.pumpWidget(StartupGate(openDatabase: failingThenOk));
    await flushRealAsyncChain(tester);

    expect(find.text(StringsAr.startupFailed), findsOneWidget);
    expect(find.text(StringsAr.retry), findsOneWidget);
    // نص الخطأ نفسه ظاهر على الشاشة (قابل للنسخ والإبلاغ).
    expect(find.textContaining('قاعدة البيانات لا تفتح'), findsOneWidget);

    await tester.tap(find.text(StringsAr.retry));
    await flushRealAsyncChain(tester);

    expect(attempts, 2);
    expect(find.text(StringsAr.dashboardEmptyTitle), findsOneWidget);
  });

  testWidgets('الخطأ يبقى ظاهرًا إن فشلت إعادة المحاولة أيضًا',
      (tester) async {
    await tester.pumpWidget(
      StartupGate(
        openDatabase: () async =>
            throw Exception('فشل دائم (اختبار)'),
      ),
    );
    await flushRealAsyncChain(tester);
    expect(find.text(StringsAr.startupFailed), findsOneWidget);

    await tester.tap(find.text(StringsAr.retry));
    await flushRealAsyncChain(tester);
    expect(find.text(StringsAr.startupFailed), findsOneWidget);
  });
}
