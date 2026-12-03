import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
import 'package:dukkani/domain/usecases/record_expense_usecase.dart';
import 'package:dukkani/domain/usecases/record_sale_usecase.dart';
import 'package:dukkani/l10n/strings_ar.dart';
import 'package:dukkani/presentation/screens/backup_screen.dart';
import 'package:dukkani/presentation/screens/reports_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  /// فتح قاعدة في الذاكرة وبذرها داخل `runAsync` (عمل القرص
  /// الحقيقي يتجمد في async المزيفة — قاعدة المراحل 3–5).
  /// تُغلق القاعدة في نهاية الاختبار فلا تلوث الاختبار التالي.
  Future<Database> openSeededDb(
    WidgetTester tester,
    Future<void> Function(Database) seed,
  ) async {
    final db = (await tester.runAsync(openMemoryDb))!;
    addTearDown(db.close);
    await tester.runAsync(() => seed(db));
    return db;
  }

  Future<void> pumpAppWithDb(WidgetTester tester, Database db) async {
    // الداش بورد أطول من سطح الاختبار الافتراضي (800×600) —
    // أزرار الوصول السريع تقع تحت الطية فيفشل النقر بصمت
    // (نفس صنف عطل سطح الاختبار في المرحلة 5: تلفون حقيقي
    // أطول بكثير، والداش بورد تمرّر أصلًا).
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      StartupGate(openDatabase: () async => db),
    );
    // تحميل الداش بورد 4 استعلامات متتالية — خطوات إضافية
    // للتأكد من اكتمال السلسلة قبل أي توقع.
    await flushRealAsyncChain(tester, steps: 8);
  }

  Future<void> pumpEmptyApp(WidgetTester tester) async {
    final db = (await tester.runAsync(openMemoryDb))!;
    addTearDown(db.close);
    await pumpAppWithDb(tester, db);
  }

  /// الانتقال من الداش بورد لشاشة بزرها: ضغطة، ثم تفريغ
  /// سلسلة التحميل، ثم إكمال الانتقال بعد اكتمال التحميل
  /// (بلا مؤشر يدور ولا حقل مركّز — قاعدة المرحلة 5).
  Future<void> goTo(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
  }

  /// يوم كامل مزروع: سكر (تكلفة 10، قطاعي 30، جملة 25) رصيد 100،
  /// بيع 20 قطاعي + 10 جملة، ومصروف إيجار 500.
  /// الإيراد 850، القطاعي 600، الجملة 250، التكلفة 300،
  /// المصروفات 500، الصافي 50 (كلها بالجنيه).
  Future<void> seedFullDay(Database db) async {
    final items = SqfliteItemRepository();
    final ledger = SqfliteLedgerRepository();
    final item = await AddItemUseCase(items, ledger)(
      db,
      name: 'سكر',
      retailPricePiasters: 3000,
      wholesalePricePiasters: 2500,
      initialQuantityMilli: 100000,
      purchasePricePiasters: 1000,
    );
    await RecordSaleUseCase(items, ledger)(db, [
      SaleLineInput(
        itemId: item.id,
        quantityMilli: 20000,
        saleType: SaleType.retail,
      ),
      SaleLineInput(
        itemId: item.id,
        quantityMilli: 10000,
        saleType: SaleType.wholesale,
      ),
    ]);
    await RecordExpenseUseCase(ledger)(
      db,
      amountPiasters: 50000,
      description: 'إيجار',
    );
  }

  /// يقيّد البحث داخل شاشة معيّنة — أرقام اليوم نفسها تظهر
  /// في الداش بورد (خارج الشاشة في المسار) وفي التقرير،
  /// فالتوقع بلا تقييد يجد النص مرتين (قاعدة المرحلة 7).
  Finder inReports(Finder finder) => find.descendant(
        of: find.byType(ReportsScreen),
        matching: finder,
      );

  Finder inBackup(Finder finder) => find.descendant(
        of: find.byType(BackupScreen),
        matching: finder,
      );

  testWidgets('الداش بورد تعرض زرّي التقارير والنسخ الاحتياطي',
      (tester) async {
    await pumpEmptyApp(tester);
    expect(find.text(StringsAr.reports), findsOneWidget);
    expect(find.text(StringsAr.backup), findsOneWidget);
  });

  testWidgets(
      'شاشة التقارير تعرض ملخص اليوم من السجل: الإيراد والتقسيم والمصروفات والصافي',
      (tester) async {
    final db = await openSeededDb(tester, seedFullDay);
    await pumpAppWithDb(tester, db);
    await goTo(tester, StringsAr.reports);

    expect(
      inReports(find.text('850 ${StringsAr.currencySymbol}')),
      findsOneWidget,
    );
    expect(
      inReports(find.textContaining('قطاعي 600 ${StringsAr.currencySymbol}')),
      findsOneWidget,
    );
    expect(
      inReports(find.textContaining('جملة 250 ${StringsAr.currencySymbol}')),
      findsOneWidget,
    );
    expect(
      inReports(find.text('500 ${StringsAr.currencySymbol}')),
      findsOneWidget,
    );
    expect(
      inReports(find.text('50 ${StringsAr.currencySymbol}')),
      findsOneWidget,
    );
    expect(inReports(find.textContaining('تقرير اليوم:')), findsOneWidget);
    expect(
      inReports(find.textContaining('الأصناف: 1')),
      findsOneWidget,
    );
    expect(inReports(find.textContaining('ناقص: 0')), findsOneWidget);
    expect(
      inReports(find.text(StringsAr.reportsScopeNote)),
      findsOneWidget,
    );
  });

  testWidgets('شاشة التقارير الفارغة تعرض أصفار اليوم بلا أخطاء',
      (tester) async {
    await pumpEmptyApp(tester);
    await goTo(tester, StringsAr.reports);

    expect(
      inReports(find.text('0 ${StringsAr.currencySymbol}')),
      findsNWidgets(3),
    );
    expect(inReports(find.textContaining('الأصناف: 0')), findsOneWidget);
  });

  testWidgets('شاشة النسخ الاحتياطي تعرض الشرح والزرّين بلا منتقي ملفات',
      (tester) async {
    await pumpEmptyApp(tester);
    await goTo(tester, StringsAr.backup);

    expect(
      inBackup(find.text(StringsAr.backupExplanation)),
      findsOneWidget,
    );
    expect(inBackup(find.text(StringsAr.backupCreate)), findsOneWidget);
    expect(inBackup(find.text(StringsAr.backupRestore)), findsOneWidget);
    // لا رسالة نجاح ولا خطأ قبل أي ضغطة.
    expect(inBackup(find.text(StringsAr.backupFailed)), findsNothing);
    expect(
      inBackup(find.text(StringsAr.backupRestoreFailed)),
      findsNothing,
    );
  });
}
