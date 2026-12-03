import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
import 'package:dukkani/domain/usecases/record_expense_usecase.dart';
import 'package:dukkani/domain/usecases/record_sale_usecase.dart';
import 'package:dukkani/l10n/strings_ar.dart';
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

  Future<void> goToExpenses(WidgetTester tester) async {
    await tester.tap(find.text(StringsAr.expenses));
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    // بعد اكتمال التحميل لا مؤشر يدور ولا حقل مركّز، فإكمال
    // الانتقال بـ `pumpAndSettle` آمن (قاعدة المرحلة 5).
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

  testWidgets(
      'كل رقم في الداش بورد يساوي الحساب من السجل: الإيراد والتقسيم والمصروفات والصافي',
      (tester) async {
    final db = await openSeededDb(tester, seedFullDay);
    await pumpAppWithDb(tester, db);

    expect(find.text('850 ${StringsAr.currencySymbol}'), findsOneWidget);
    expect(
      find.textContaining('قطاعي 600 ${StringsAr.currencySymbol}'),
      findsOneWidget,
    );
    expect(
      find.textContaining('جملة 250 ${StringsAr.currencySymbol}'),
      findsOneWidget,
    );
    expect(find.text('500 ${StringsAr.currencySymbol}'), findsOneWidget);
    expect(find.text('50 ${StringsAr.currencySymbol}'), findsOneWidget);
    expect(find.textContaining('الأصناف: 1'), findsOneWidget);
    expect(find.textContaining('ناقص: 0'), findsOneWidget);
    // سطرا البيع (قطاعي وجملة) + الاستلام + المصروف.
    expect(find.text('بيع سكر'), findsNWidgets(2));
    expect(find.text('استلام سكر'), findsOneWidget);
    expect(find.text('مصروف: إيجار'), findsOneWidget);
    // لا ناقص في هذا اليوم — قسم التنبيهات لا يظهر أصلًا.
    expect(find.text(StringsAr.lowStockAlertsTitle), findsNothing);
  });

  testWidgets('الربح يظهر «—» إن كان أي بيع اليوم بلا تكلفة',
      (tester) async {
    final db = await openSeededDb(tester, (db) async {
      final items = SqfliteItemRepository();
      final ledger = SqfliteLedgerRepository();
      final item = await AddItemUseCase(items, ledger)(
        db,
        name: 'شاي',
        retailPricePiasters: 2000,
        initialQuantityMilli: 10000,
        // بلا سعر شراء — التكلفة غير معروفة.
      );
      await RecordSaleUseCase(items, ledger)(db, [
        SaleLineInput(itemId: item.id, quantityMilli: 1000),
      ]);
    });
    await pumpAppWithDb(tester, db);

    expect(find.text('20 ${StringsAr.currencySymbol}'), findsOneWidget);
    expect(find.text(StringsAr.noDataYet), findsOneWidget);
  });

  testWidgets('تنبيهات الناقص تظهر الصنف الناقص وعدده', (tester) async {
    final db = await openSeededDb(tester, (db) async {
      final items = SqfliteItemRepository();
      final ledger = SqfliteLedgerRepository();
      await AddItemUseCase(items, ledger)(
        db,
        name: 'أرز',
        retailPricePiasters: 1000,
        initialQuantityMilli: 3000,
        // حد التنبيه الافتراضي 5 — فالرصيد 3 ناقص.
      );
    });
    await pumpAppWithDb(tester, db);

    expect(find.text(StringsAr.lowStockAlertsTitle), findsOneWidget);
    expect(find.text('أرز'), findsOneWidget);
    expect(find.textContaining('ناقص: 1'), findsOneWidget);
  });

  testWidgets('شاشة المصروفات فارغة أولًا وتعلّم التاجر', (tester) async {
    await pumpEmptyApp(tester);
    await goToExpenses(tester);

    expect(find.text(StringsAr.expensesEmptyTitle), findsOneWidget);
    expect(find.text(StringsAr.expensesEmptyBody), findsOneWidget);
    expect(
      find.byKey(const Key('expenseAmountField')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('expenseDescriptionField')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('recordExpenseButton')),
      findsOneWidget,
    );
  });

  testWidgets('تسجيل مصروف يظهر في قائمة اليوم مع إجماليها',
      (tester) async {
    await pumpEmptyApp(tester);
    await goToExpenses(tester);

    await tester.enterText(
      find.byKey(const Key('expenseAmountField')),
      '500',
    );
    await tester.enterText(
      find.byKey(const Key('expenseDescriptionField')),
      'إيجار',
    );
    await tester.tap(find.byKey(const Key('recordExpenseButton')));
    await flushRealAsyncChain(tester);
    await tester.pump();

    expect(find.text('إيجار'), findsOneWidget);
    expect(find.text('500 ${StringsAr.currencySymbol}'), findsOneWidget);
    expect(
      find.textContaining(StringsAr.expensesTotalLabel),
      findsOneWidget,
    );
    expect(find.text(StringsAr.expensesEmptyTitle), findsNothing);
  });

  testWidgets('المصروف الفارغ أو الصفر يُرفض ولا يُحفظ شيء',
      (tester) async {
    await pumpEmptyApp(tester);
    await goToExpenses(tester);

    await tester.tap(find.byKey(const Key('recordExpenseButton')));
    await tester.pump();

    expect(find.text(StringsAr.invalidAmount), findsOneWidget);
    expect(find.text(StringsAr.requiredField), findsOneWidget);
    expect(find.text(StringsAr.expensesEmptyTitle), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('expenseAmountField')),
      '0',
    );
    await tester.enterText(
      find.byKey(const Key('expenseDescriptionField')),
      'كهرباء',
    );
    await tester.tap(find.byKey(const Key('recordExpenseButton')));
    await tester.pump();

    expect(find.text(StringsAr.invalidAmount), findsOneWidget);
    expect(find.text(StringsAr.expensesEmptyTitle), findsOneWidget);
  });

  testWidgets('الداش بورد تتحدث عند العودة من شاشة المصروفات',
      (tester) async {
    await pumpEmptyApp(tester);
    await goToExpenses(tester);

    await tester.enterText(
      find.byKey(const Key('expenseAmountField')),
      '300',
    );
    await tester.enterText(
      find.byKey(const Key('expenseDescriptionField')),
      'كهرباء',
    );
    await tester.tap(find.byKey(const Key('recordExpenseButton')));
    await flushRealAsyncChain(tester);
    await tester.pump();
    expect(find.text('كهرباء'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    // إعادة التحميل بعد العودة عمل قرص حقيقي — منحها وقتًا.
    await flushRealAsyncChain(tester);
    // إكمال حركة الرجوع تمامًا قبل التوقع: شاشة المصروفات
    // تبقى في الشجرة أثناء خروجها، وصفها «300 ج.س» يطابق
    // بطاقة المصروفات في الداش بورد فيجده `find` مرتين.
    await tester.pumpAndSettle();

    expect(find.text('300 ${StringsAr.currencySymbol}'), findsOneWidget);
  });
}
