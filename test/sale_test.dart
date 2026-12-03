import 'package:dukkani/core/ids.dart';
import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/entities/item.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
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
  Future<void> pumpApp(WidgetTester tester, {Database? sharedDb}) async {
    // `runAsync` يرجع قيمة قابلة للنول — والقاعدة هنا لا تكون نولًا أبدًا.
    final db = sharedDb ?? (await tester.runAsync(openMemoryDb))!;
    if (sharedDb == null) {
      // قاعدة الذاكرة `:memory:` واحدة مشتركة في العزلة: إن لم
      // تُغلق تبقى مفتوحة في ذاكرة sqflite فيراها الاختبار التالي
      // بنفس البيانات (تلوث بين الاختبارات). إغلاقها هنا يعيد
      // فتحًا جديدًا فارغًا للاختبار التالي.
      addTearDown(db.close);
    }
    await tester.pumpWidget(
      StartupGate(openDatabase: () async => db),
    );
    await flushRealAsyncChain(tester);
  }

  Future<void> goToSale(WidgetTester tester) async {
    await tester.tap(find.text(StringsAr.sale));
    // إكمال حركة الانتقال أولًا (ضخة بلا مدة لا تقدّم زمن
    // الرسوم المتحركة، فيبقى الدفع نصف مكتمل ويُبتلع الرجوع).
    await tester.pump(const Duration(milliseconds: 500));
    // تحميل القائمة عمل قرص حقيقي — منحها وقتًا لتكتمل.
    // لا `pumpAndSettle` هنا أبدًا: مؤشر التحميل يدور بلا نهاية
    // في async المزيفة حتى يكتمل التحميل، فيتوقف الاختبار
    // (نفس صنف عطل بوابة الإقلاع في المرحلة 2).
    await flushRealAsyncChain(tester);
    // إكمال حركة الانتقال بعد التحميل: ضخات `flushRealAsyncChain`
    // بلا مدة لا تقدّم ساعة الاختبار المزيفة، فتبقى حركة الانتقال
    // عالقة عند 75% (الصفحة مزاحة 200px) — وهدف ضغطة قصير على
    // الحافة اليمنى (اسم صنف) يخرج من الشاشة. بعد اكتمال التحميل
    // لا مؤشر يدور ولا حقل مركّز، فـ `pumpAndSettle` آمن هنا.
    await tester.pumpAndSettle();
  }

  /// إكمال حركة إغلاق نافذة منبثقة بعد حفظ أو إلغاء.
  ///
  /// ضخة واحدة بمدة لا تكفي: `pump(Duration)` تقدّم الزمن لكن
  /// الرسوم المتحركة لا تتحرك إلا في الضخة التالية، وضخة بلا مدة
  /// لا تقدّم الزمن أصلًا — فتبقى النافذة في الشجرة وتجدها
  /// `find` رغم إغلاقها (ظهر في اختبار الإلغاء في المرحلة 4).
  Future<void> pumpDialogClose(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// قاعدة مزروعة: سكر (قطاعي 30، جملة 25 من 12 حبة، تكلفة 20،
  /// رصيد 100 حبة) + ملح (قطاعي 10، رصيد 50 حبة، بلا سعر جملة
  /// ولا تكلفة). الأرز برصيد صفر اختياري (بلا سطر شراء أصلًا).
  Future<Database> seedSaleDb(
    WidgetTester tester, {
    bool includeZeroStock = false,
  }) async {
    final addItem = AddItemUseCase(
      SqfliteItemRepository(),
      SqfliteLedgerRepository(),
    );
    final db = (await tester.runAsync(() async {
      final db = await openMemoryDb();
      await addItem.call(
        db,
        name: 'سكر',
        retailPricePiasters: 3000,
        wholesalePricePiasters: 2500,
        minWholesaleQtyMilli: 12000,
        purchasePricePiasters: 2000,
        initialQuantityMilli: 100000,
      );
      await addItem.call(
        db,
        name: 'ملح',
        retailPricePiasters: 1000,
        initialQuantityMilli: 50000,
      );
      if (includeZeroStock) {
        await SqfliteItemRepository().create(
          db,
          Item.create(
            id: newId(),
            name: 'أرز',
            retailPricePiasters: 4000,
            createdAt: DateTime.now().toIso8601String(),
          ),
        );
      }
      return db;
    }))!;
    return db;
  }

  /// فتح نافذة إضافة سطر لصنف بالاسم.
  Future<void> openSaleDialog(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.saleLineTitle(name)), findsOneWidget);
  }

  /// إضافة سطر للسلة من النافذة: كمية ثم «أضف للسلة».
  Future<void> addLineFromDialog(
    WidgetTester tester,
    String quantity,
  ) async {
    await tester.enterText(
      find.byKey(const Key('saleQuantityField')),
      quantity,
    );
    await tester.tap(find.byKey(const Key('saleAddToBasketButton')));
    await pumpDialogClose(tester);
    await tester.pump();
  }

  Future<String> itemIdByName(
    WidgetTester tester,
    Database db,
    String name,
  ) async {
    final items = SqfliteItemRepository();
    final list = (await tester.runAsync(() => items.list(db)))!;
    return list.firstWhere((i) => i.name == name).id;
  }

  Future<int> stockOf(WidgetTester tester, Database db, String name) async {
    final ledger = SqfliteLedgerRepository();
    final id = await itemIdByName(tester, db, name);
    return (await tester.runAsync(() => ledger.stockForItem(db, id)))!;
  }

  testWidgets('حالة الفراغ تعلّم التاجر وزر الذهاب للأصناف يعمل',
      (tester) async {
    await pumpApp(tester);
    await goToSale(tester);

    expect(find.text(StringsAr.saleEmptyTitle), findsOneWidget);
    expect(find.text(StringsAr.saleEmptyBody), findsOneWidget);
    expect(find.byKey(const Key('saleSearchField')), findsOneWidget);

    await tester.tap(find.byKey(const Key('saleGoToItemsButton')));
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    // إكمال حركة الانتقال بعد التحميل (انظر تعليق `goToSale`).
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.addItem), findsOneWidget);
    expect(find.text(StringsAr.itemsStockEmptyTitle), findsOneWidget);
  });

  testWidgets('تدفق البيع المعتاد: دوس الصنف ← اكتب العدد ← أضف للسلة',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    // الكمية الافتراضية 1، والقطاعي هو المختار.
    await addLineFromDialog(tester, '20');

    expect(find.textContaining('سكر (قطاعي)'), findsOneWidget);
    expect(
      find.textContaining('20 حبة × 30 ج.س = 600 ج.س'),
      findsOneWidget,
    );
    expect(find.textContaining('الإجمالي: 600 ج.س'), findsOneWidget);
    // المدفوع يُعبَّأ بالإجمالي تلقائيًا — فالباقي صفر بلا كتابة.
    expect(find.textContaining('الباقي: 0 ج.س'), findsOneWidget);
  });

  testWidgets('الجملة معطّلة دون حدها الأدنى ومتاحة عنده',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    expect(find.text(StringsAr.wholesaleMinHint('12 حبة')),
        findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('saleQuantityField')),
      '5',
    );
    await tester.pump();
    // جملة معطّلة عند 5 (الحد 12) — النقر عليها لا يغيّر شيئًا.
    await tester.tap(find.text(StringsAr.wholesalePriceLabel));
    await tester.pump();
    expect(find.textContaining('الإجمالي: 150 ج.س'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('saleQuantityField')),
      '12',
    );
    await tester.pump();
    await tester.tap(find.text(StringsAr.wholesalePriceLabel));
    await tester.pump();
    expect(find.textContaining('الإجمالي: 300 ج.س'), findsOneWidget);

    await tester.tap(find.byKey(const Key('saleAddToBasketButton')));
    await pumpDialogClose(tester);
    await tester.pump();
    expect(find.textContaining('سكر (جملة)'), findsOneWidget);
    expect(
      find.textContaining('12 حبة × 25 ج.س = 300 ج.س'),
      findsOneWidget,
    );
  });

  testWidgets('الباقي حي: دفع أكثر يظهر الباقي ودفع أقل يعطّل البيع',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    await addLineFromDialog(tester, '20');
    expect(find.textContaining('الإجمالي: 600 ج.س'), findsOneWidget);

    // دفع 1000 → الباقي 400، وزر البيع مفعّل.
    await tester.enterText(
      find.byKey(const Key('salePaidField')),
      '1000',
    );
    await tester.pump();
    expect(find.textContaining('الباقي: 400 ج.س'), findsOneWidget);
    final sellButton = find.byKey(const Key('saleConfirmButton'));
    expect(tester.widget<FilledButton>(sellButton).onPressed, isNotNull);

    // دفع 500 → ناقص 100، وزر البيع معطّل.
    await tester.enterText(
      find.byKey(const Key('salePaidField')),
      '500',
    );
    await tester.pump();
    expect(find.textContaining('المبلغ ناقص: 100 ج.س'), findsOneWidget);
    expect(tester.widget<FilledButton>(sellButton).onPressed, isNull);
  });

  testWidgets('إتمام بيع كاش: نافذة نجاح بالباقي وخصم المخزون',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    await addLineFromDialog(tester, '20');
    await tester.enterText(
      find.byKey(const Key('salePaidField')),
      '1000',
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('saleConfirmButton')));
    await flushRealAsyncChain(tester);
    await tester.pump();

    expect(find.text(StringsAr.saleSuccessTitle), findsOneWidget);
    expect(find.textContaining('الإجمالي: 600 ج.س'), findsWidgets);
    expect(find.textContaining('الباقي: 400 ج.س'), findsWidgets);

    await tester.tap(find.byKey(const Key('saleNewSaleButton')));
    await pumpDialogClose(tester);
    await tester.pump();
    await flushRealAsyncChain(tester);

    // السلة فارغة، والمخزون خصم: 100 − 20 = 80.
    expect(find.text(StringsAr.basketEmpty), findsOneWidget);
    expect(find.textContaining('80 حبة'), findsOneWidget);
    expect(await stockOf(tester, sharedDb, 'سكر'), 80000);
  });

  testWidgets('بيع بالتحويل: بلا خانة مدفوع وبلا باقي',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    await addLineFromDialog(tester, '10');

    await tester.tap(find.text(StringsAr.transfer));
    await tester.pump();
    expect(find.byKey(const Key('salePaidField')), findsNothing);
    expect(find.textContaining('الباقي:'), findsNothing);

    await tester.tap(find.byKey(const Key('saleConfirmButton')));
    await flushRealAsyncChain(tester);
    await tester.pump();

    expect(find.text(StringsAr.saleSuccessTitle), findsOneWidget);
    expect(find.textContaining('الباقي:'), findsNothing);

    await tester.tap(find.byKey(const Key('saleNewSaleButton')));
    await pumpDialogClose(tester);
    await tester.pump();
    await flushRealAsyncChain(tester);
    expect(await stockOf(tester, sharedDb, 'سكر'), 90000);
  });

  testWidgets('كمية فوق المخزون تُرفض في النافذة ولا يُسجَّل شيء',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    await tester.enterText(
      find.byKey(const Key('saleQuantityField')),
      '200',
    );
    await tester.tap(find.byKey(const Key('saleAddToBasketButton')));
    await tester.pump();

    // الخطأ يظهر والنافذة ما زالت مفتوحة.
    expect(find.text(StringsAr.quantityExceedsStock), findsOneWidget);
    expect(find.text(StringsAr.saleLineTitle('سكر')), findsOneWidget);

    await tester.tap(find.text(StringsAr.cancel));
    await pumpDialogClose(tester);
    await tester.pump();
    expect(find.text(StringsAr.basketEmpty), findsOneWidget);
    expect(await stockOf(tester, sharedDb, 'سكر'), 100000);
  });

  testWidgets('السلة: دمج نفس الصنف وزيادة ونقصان وحذف',
      (tester) async {
    // سطح اختبار أطول: بعد إضافة أول سطر تكبر منطقة الدفع
    // فتضغط قائمة الأصناف إلى ~71px على سطح 600px، فيخرج
    // الصنف الثاني من الشجرة (ListView.builder لا يبنيه) —
    // وعلى تلفون حقيقي الشاشة أطول بكثير فلا تحدث هذه المشكلة.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    await addLineFromDialog(tester, '10');
    await openSaleDialog(tester, 'ملح');
    await addLineFromDialog(tester, '5');
    await openSaleDialog(tester, 'سكر');
    await addLineFromDialog(tester, '5');

    // نفس الصنف ونفس النوع يُدمجان: سكر 15، ملح 5.
    expect(find.textContaining('15 حبة × 30 ج.س = 450 ج.س'),
        findsOneWidget);
    expect(find.textContaining('5 حبة × 10 ج.س = 50 ج.س'),
        findsOneWidget);
    expect(find.textContaining('الإجمالي: 500 ج.س'), findsOneWidget);

    // زيادة سكر بوحدة → 16 حبة، والإجمالي 530.
    final sugarId = await itemIdByName(tester, sharedDb, 'سكر');
    await tester.tap(
      find.byKey(Key('basketIncrease-$sugarId-retail')),
    );
    await tester.pump();
    expect(find.textContaining('16 حبة × 30 ج.س = 480 ج.س'),
        findsOneWidget);
    expect(find.textContaining('الإجمالي: 530 ج.س'), findsOneWidget);

    // نقصان سكر بوحدة → يعود 15.
    await tester.tap(
      find.byKey(Key('basketDecrease-$sugarId-retail')),
    );
    await tester.pump();
    expect(find.textContaining('15 حبة × 30 ج.س = 450 ج.س'),
        findsOneWidget);

    // حذف ملح → يبقى سكر فقط بإجمالي 450.
    final saltId = await itemIdByName(tester, sharedDb, 'ملح');
    await tester.tap(
      find.byKey(Key('basketRemove-$saltId-retail')),
    );
    await tester.pump();
    expect(find.textContaining('ملح'), findsOneWidget);
    expect(find.textContaining('الإجمالي: 450 ج.س'), findsOneWidget);
  });

  testWidgets('البحث العربي في شاشة البيع يصفّي الأصناف',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await tester.enterText(
      find.byKey(const Key('saleSearchField')),
      'سك',
    );
    await flushRealAsyncChain(tester);
    expect(find.text('سكر'), findsOneWidget);
    expect(find.text('ملح'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('saleSearchField')),
      '',
    );
    await tester.pump();
    expect(find.text('سكر'), findsOneWidget);
    expect(find.text('ملح'), findsOneWidget);
  });

  testWidgets('الصنف النافد يظهر بلا ضغطة ولا نافذة',
      (tester) async {
    final sharedDb = await seedSaleDb(tester, includeZeroStock: true);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    expect(find.text('أرز'), findsOneWidget);
    expect(find.text(StringsAr.outOfStock), findsOneWidget);

    await tester.tap(find.text('أرز'));
    await tester.pump();
    expect(find.text(StringsAr.saleLineTitle('أرز')), findsNothing);
    expect(find.text(StringsAr.basketEmpty), findsOneWidget);
  });

  testWidgets('النقر على كمية سلة كيلو يعدّلها إلى 2.5 من النافذة',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    // صنف بالكيلو: أرز 10 كيلو، قطاعي 20 جنيه.
    await tester.runAsync(() async {
      await AddItemUseCase(
        SqfliteItemRepository(),
        SqfliteLedgerRepository(),
      )(
        sharedDb,
        name: 'أرز',
        unit: 'كيلو',
        retailPricePiasters: 2000,
        initialQuantityMilli: 10000,
      );
    });
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'أرز');
    await addLineFromDialog(tester, '1');
    expect(
      find.textContaining('1 كيلو × 20 ج.س = 20 ج.س'),
      findsOneWidget,
    );

    // النقر على نص الكمية يفتح النافذة مملوءة بالكمية الحالية.
    final riceId = await itemIdByName(tester, sharedDb, 'أرز');
    await tester.tap(find.byKey(Key('basketEdit-$riceId-retail')));
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.saleLineTitle('أرز')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('saleQuantityField')),
      '2.5',
    );
    await tester.tap(find.byKey(const Key('saleAddToBasketButton')));
    await pumpDialogClose(tester);
    await tester.pump();

    // زرّا +/− لا يصلان إلى 2.5 — النافذة وصلت.
    expect(
      find.textContaining('2.5 كيلو × 20 ج.س = 50 ج.س'),
      findsOneWidget,
    );
    expect(find.textContaining('الإجمالي: 50 ج.س'), findsOneWidget);
  });

  testWidgets('زرّا كاش/تحويل وقطاعي/جملة بارتفاع 48dp على الأقل',
      (tester) async {
    final sharedDb = await seedSaleDb(tester);
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToSale(tester);

    await openSaleDialog(tester, 'سكر');
    // نافذة السطر: قطاعي/جملة.
    final dialogSegments = find.byType(SegmentedButton<SaleType>);
    expect(dialogSegments, findsOneWidget);
    expect(tester.getSize(dialogSegments).height, greaterThanOrEqualTo(48));
    await addLineFromDialog(tester, '1');

    // شاشة البيع: كاش/تحويل.
    final paySegments = find.byType(SegmentedButton<PaymentMethod>);
    expect(paySegments, findsOneWidget);
    expect(tester.getSize(paySegments).height, greaterThanOrEqualTo(48));
  });
}
