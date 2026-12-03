import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/l10n/strings_ar.dart';
import 'package:dukkani/presentation/screens/backup_screen.dart';
import 'package:dukkani/presentation/screens/dashboard_screen.dart';
import 'package:dukkani/presentation/screens/items_stock_screen.dart';
import 'package:dukkani/presentation/screens/reports_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

/// زر الرجوع في شريط التطبيق (المرحلة 9 — P2).
///
/// كل شاشة تستخدم AppBar الافتراضي بلا leading مخصص وبلا
/// PopScope، والتنقل كله `context.push` — ولا فرق هيكلي يفسر
/// الفشل المرصود في المرحلة 4، ودليل قوي أنه أثر اختبار:
/// `pageBackAr` يعمل وينجح في settings_test.dart.
/// اختبار واحد لكل شاشة من الست، على نمط اختبارات الإعدادات
/// (`pumpAndSettle` بعد الانتقال — لا سلسلة pump اليدوية).
void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = (await tester.runAsync(openMemoryDb))!;
    addTearDown(db.close);
    await tester.pumpWidget(
      StartupGate(openDatabase: () async => db),
    );
    await flushRealAsyncChain(tester, steps: 8);
  }

  /// الانتقال من الداش بورد لشاشة بزرها، على نمط `goTo`
  /// في اختبارات التقارير والنسخ الاحتياطي.
  Future<void> goTo(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
  }

  /// الرجوع بزر شريط التطبيق ثم التأكد من العودة للداش بورد.
  Future<void> backToDashboard(WidgetTester tester) async {
    await pageBackAr(tester);
    // إعادة تحميل الداش بورد عند العودة عمل قرص حقيقي.
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(DashboardScreen),
        matching: find.text(StringsAr.sale),
      ),
      findsOneWidget,
    );
    // لا overflow من رفع أحجام الخطوط (المرحلة 9 — P12).
    expect(tester.takeException(), isNull);
  }

  testWidgets('زر الرجوع في شاشة الأصناف والمخزون', (tester) async {
    await pumpApp(tester);
    await goTo(tester, StringsAr.itemsAndStock);
    expect(
      find.descendant(
        of: find.byType(ItemsStockScreen),
        matching: find.text(StringsAr.itemsAndStock),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await backToDashboard(tester);
  });

  testWidgets('زر الرجوع في شاشة البيع', (tester) async {
    await pumpApp(tester);
    await goTo(tester, StringsAr.sale);
    expect(find.byKey(const Key('saleSearchField')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await backToDashboard(tester);
  });

  testWidgets('زر الرجوع في شاشة المصروفات', (tester) async {
    await pumpApp(tester);
    await goTo(tester, StringsAr.expenses);
    expect(find.byKey(const Key('expenseAmountField')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await backToDashboard(tester);
  });

  testWidgets('زر الرجوع في شاشة الجرد', (tester) async {
    await pumpApp(tester);
    await goTo(tester, StringsAr.stocktake);
    expect(find.byKey(const Key('stocktakeSearchField')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await backToDashboard(tester);
  });

  testWidgets('زر الرجوع في شاشة التقارير', (tester) async {
    await pumpApp(tester);
    await goTo(tester, StringsAr.reports);
    expect(
      find.descendant(
        of: find.byType(ReportsScreen),
        matching: find.textContaining('تقرير اليوم:'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await backToDashboard(tester);
  });

  testWidgets('زر الرجوع في شاشة النسخ الاحتياطي', (tester) async {
    await pumpApp(tester);
    await goTo(tester, StringsAr.backup);
    expect(
      find.descendant(
        of: find.byType(BackupScreen),
        matching: find.text(StringsAr.backupCreate),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await backToDashboard(tester);
  });
}
