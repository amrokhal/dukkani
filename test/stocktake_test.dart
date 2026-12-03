import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/data/repositories/synonym_repository_impl.dart';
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
    // شاشة الجرد أطول من سطح الاختبار الافتراضي (800×600) —
    // زر التأكيد يقع تحت الطية فيفشل النقر بصمت (نفس صنف عطل
    // سطح الاختبار في المرحلة 5: تلفون حقيقي أطول بكثير،
    // والقائمة تمرّر أصلًا).
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      StartupGate(openDatabase: () async => db),
    );
    await flushRealAsyncChain(tester, steps: 8);
  }

  Future<void> pumpEmptyApp(WidgetTester tester) async {
    final db = (await tester.runAsync(openMemoryDb))!;
    addTearDown(db.close);
    await pumpAppWithDb(tester, db);
  }

  Future<void> goToStocktake(WidgetTester tester) async {
    await tester.tap(find.text(StringsAr.stocktake));
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    // بعد اكتمال التحميل لا مؤشر يدور ولا حقل مركّز، فإكمال
    // الانتقال بـ `pumpAndSettle` آمن (قاعدة المرحلة 5).
    await tester.pumpAndSettle();
  }

  /// إكمال حركة إغلاق نافذة منبثقة بعد الحفظ.
  ///
  /// ضخة واحدة بمدة لا تكفي: `pump(Duration)` تقدّم الزمن لكن
  /// الرسوم المتحركة لا تتحرك إلا في الضخة التالية، وضخة بلا مدة
  /// لا تقدّم الزمن أصلًا — فتبقى النافذة في الشجرة وتجدها
  /// `find` رغم إغلاقها (ظهر في اختبار الإلغاء في المرحلة 4).
  Future<void> pumpDialogClose(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// صنفان مزروعان: سكر (100 شوال، قطاعي 30، جملة 25، تكلفة 10)
  /// ورز (50 كيلو، قطاعي 20، تكلفة 8).
  Future<(Item, Item)> seedStocktakeItems(Database db) async {
    final items = SqfliteItemRepository();
    final ledger = SqfliteLedgerRepository();
    final sugar = await AddItemUseCase(items, ledger)(
      db,
      name: 'سكر',
      unit: 'شوال',
      retailPricePiasters: 3000,
      wholesalePricePiasters: 2500,
      initialQuantityMilli: 100000,
      purchasePricePiasters: 1000,
    );
    final rice = await AddItemUseCase(items, ledger)(
      db,
      name: 'رز',
      unit: 'كيلو',
      retailPricePiasters: 2000,
      initialQuantityMilli: 50000,
      purchasePricePiasters: 800,
    );
    return (sugar, rice);
  }

  Future<void> enterCounted(
    WidgetTester tester,
    String itemId,
    String value,
  ) async {
    await tester.enterText(
      find.byKey(Key('countedField_$itemId')),
      value,
    );
    // حقل مركّز — ضخة عادية فقط، لا `pumpAndSettle`
    // (مؤشر الإدخال الوامض لا يتوقف أبدًا).
    await tester.pump();
  }

  Future<void> tapConfirm(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('confirmStocktakeButton')));
    // الحفظ عمل قرص حقيقي ثم ظهور نافذة النجاح.
    await flushRealAsyncChain(tester);
  }

  testWidgets('المتوقع يظهر لكل صنف والزر معطّل قبل أي إدخال',
      (tester) async {
    Item? sugar;
    final db = await openSeededDb(tester, (db) async {
      final seeded = await seedStocktakeItems(db);
      sugar = seeded.$1;
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    expect(find.textContaining('المتوقع: 100 شوال'), findsOneWidget);
    expect(find.textContaining('المتوقع: 50 كيلو'), findsOneWidget);
    expect(find.byKey(Key('countedField_${sugar!.id}')), findsOneWidget);
    final confirm = find.byKey(const Key('confirmStocktakeButton'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
  });

  testWidgets('الفرق يظهر فورًا أثناء الكتابة: عجز ومطابق وزيادة',
      (tester) async {
    Item? sugar;
    Item? rice;
    final db = await openSeededDb(tester, (db) async {
      final seeded = await seedStocktakeItems(db);
      sugar = seeded.$1;
      rice = seeded.$2;
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await enterCounted(tester, sugar!.id, '98');
    expect(find.text('عجز: 2 شوال'), findsOneWidget);

    await enterCounted(tester, sugar!.id, '100');
    expect(find.text(StringsAr.stocktakeMatch), findsOneWidget);
    expect(find.text('عجز: 2 شوال'), findsNothing);

    await enterCounted(tester, rice!.id, '51');
    expect(find.text('زيادة: 1 كيلو'), findsOneWidget);
  });

  testWidgets('تأكيد الجرد يعدّل الرصيد ويسجّل الفرق في السجل',
      (tester) async {
    Item? sugar;
    Item? rice;
    final db = await openSeededDb(tester, (db) async {
      final seeded = await seedStocktakeItems(db);
      sugar = seeded.$1;
      rice = seeded.$2;
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await enterCounted(tester, sugar!.id, '98');
    await enterCounted(tester, rice!.id, '50');
    await tapConfirm(tester);

    expect(find.text(StringsAr.stocktakeSuccessTitle), findsOneWidget);
    expect(find.text('مطابق: 1'), findsOneWidget);
    expect(find.text('عجز: 1'), findsOneWidget);
    expect(find.text('زيادة: 0'), findsOneWidget);

    await tester.tap(find.byKey(const Key('stocktakeDoneButton')));
    await pumpDialogClose(tester);
    await flushRealAsyncChain(tester);

    // إعادة التحميل بعد التأكيد: المتوقع الجديد هو المعدود.
    expect(find.textContaining('المتوقع: 98 شوال'), findsOneWidget);
    expect(find.textContaining('المتوقع: 50 كيلو'), findsOneWidget);
    expect(find.text('عجز: 2 شوال'), findsNothing);

    // الرصيد من السجل، وسطرا الجرد في السجل (العجز −2000، والمطابق 0).
    final ledger = SqfliteLedgerRepository();
    final sugarStock =
        await tester.runAsync(() => ledger.stockForItem(db, sugar!.id));
    expect(sugarStock, 98000);
    final sugarEntries = (await tester
        .runAsync(() => ledger.entriesForItem(db, sugar!.id)))!;
    final sugarStocktake = sugarEntries.firstWhere(
      (e) => e.kind == LedgerKind.stocktake,
    );
    expect(sugarStocktake.quantityMilli, -2000);
    expect(sugarStocktake.lineTotalPiasters, 0);
    final riceEntries = (await tester
        .runAsync(() => ledger.entriesForItem(db, rice!.id)))!;
    final riceStocktake = riceEntries.firstWhere(
      (e) => e.kind == LedgerKind.stocktake,
    );
    expect(riceStocktake.quantityMilli, 0);
  });

  testWidgets('جرد صنف واحد فقط لا يمسّ الصنف الآخر', (tester) async {
    Item? sugar;
    Item? rice;
    final db = await openSeededDb(tester, (db) async {
      final seeded = await seedStocktakeItems(db);
      sugar = seeded.$1;
      rice = seeded.$2;
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await enterCounted(tester, rice!.id, '49');
    await tapConfirm(tester);
    expect(find.text(StringsAr.stocktakeSuccessTitle), findsOneWidget);
    expect(find.text('مطابق: 0'), findsOneWidget);
    expect(find.text('عجز: 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('stocktakeDoneButton')));
    await pumpDialogClose(tester);
    await flushRealAsyncChain(tester);

    final ledger = SqfliteLedgerRepository();
    final sugarStock =
        await tester.runAsync(() => ledger.stockForItem(db, sugar!.id));
    expect(sugarStock, 100000);
    final sugarEntries = (await tester
        .runAsync(() => ledger.entriesForItem(db, sugar!.id)))!;
    expect(
      sugarEntries.where((e) => e.kind == LedgerKind.stocktake),
      isEmpty,
    );
    final riceStock =
        await tester.runAsync(() => ledger.stockForItem(db, rice!.id));
    expect(riceStock, 49000);
  });

  testWidgets('العدد صفر صالح: نفاد الصنف عجز كامل', (tester) async {
    Item? sugar;
    final db = await openSeededDb(tester, (db) async {
      final seeded = await seedStocktakeItems(db);
      sugar = seeded.$1;
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await enterCounted(tester, sugar!.id, '0');
    expect(find.text('عجز: 100 شوال'), findsOneWidget);
    final confirm = find.byKey(const Key('confirmStocktakeButton'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

    await tapConfirm(tester);
    expect(find.text(StringsAr.stocktakeSuccessTitle), findsOneWidget);
    await tester.tap(find.byKey(const Key('stocktakeDoneButton')));
    await pumpDialogClose(tester);
    await flushRealAsyncChain(tester);

    final ledger = SqfliteLedgerRepository();
    final sugarStock =
        await tester.runAsync(() => ledger.stockForItem(db, sugar!.id));
    expect(sugarStock, 0);
    expect(find.textContaining('المتوقع: 0 شوال'), findsOneWidget);
  });

  testWidgets('إدخال غير صالح يظهر رسالة خطأ ويبقي الزر معطّلاً',
      (tester) async {
    Item? sugar;
    final db = await openSeededDb(tester, (db) async {
      final seeded = await seedStocktakeItems(db);
      sugar = seeded.$1;
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await enterCounted(tester, sugar!.id, 'abc');
    expect(find.text(StringsAr.stocktakeInvalidCount), findsOneWidget);
    final confirm = find.byKey(const Key('confirmStocktakeButton'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await enterCounted(tester, sugar!.id, '-5');
    expect(find.text(StringsAr.stocktakeInvalidCount), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    // تصحيح الإدخال يزيل الخطأ ويفعّل الزر.
    await enterCounted(tester, sugar!.id, '99');
    expect(find.text(StringsAr.stocktakeInvalidCount), findsNothing);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    expect(find.text('عجز: 1 شوال'), findsOneWidget);
  });

  testWidgets('حالة الفراغ تعلّم التاجر وزر الذهاب للأصناف ظاهر',
      (tester) async {
    await pumpEmptyApp(tester);
    await goToStocktake(tester);

    expect(find.text(StringsAr.stocktakeEmptyTitle), findsOneWidget);
    expect(find.text(StringsAr.stocktakeEmptyBody), findsOneWidget);
    expect(find.text(StringsAr.goToItems), findsOneWidget);
    final confirm = find.byKey(const Key('confirmStocktakeButton'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
  });

  testWidgets('البحث يصفّي القائمة أثناء الكتابة', (tester) async {
    final db = await openSeededDb(tester, seedStocktakeItems);
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await tester.enterText(
      find.byKey(const Key('stocktakeSearchField')),
      'سكر',
    );
    // البحث قراءة من قاعدة البيانات عبر المستودع (المرحلة 9) —
    // عمل قرص حقيقي يحتاج تفريغًا قبل التوقع.
    await flushRealAsyncChain(tester);
    await tester.pump();
    // «سكر» نفسه يظهر أيضًا في حقل البحث (الكلمة المكتوبة)،
    // فالتوقع على نص البطاقة المميز «المتوقع: 100 شوال».
    expect(find.textContaining('المتوقع: 100 شوال'), findsOneWidget);
    expect(find.text('رز'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('stocktakeSearchField')),
      'xyz',
    );
    await flushRealAsyncChain(tester);
    await tester.pump();
    expect(find.text(StringsAr.noResultsFor('xyz')), findsOneWidget);
  });

  testWidgets('مرادف يجده في الأصناف يجده في الجرد', (tester) async {
    final db = await openSeededDb(tester, (db) async {
      await seedStocktakeItems(db);
      // مرادف «شكر» للسكر — البحث به يجده في كلتا الشاشتين.
      await SqfliteSynonymRepository().add(
        db,
        word: 'سكر',
        synonym: 'شكر',
      );
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await tester.enterText(
      find.byKey(const Key('stocktakeSearchField')),
      'شكر',
    );
    await flushRealAsyncChain(tester);
    await tester.pump();
    expect(find.textContaining('المتوقع: 100 شوال'), findsOneWidget);
    expect(find.text('رز'), findsNothing);

    // الشاشة نفسها في الأصناف والمخزون تجد المرادف أيضًا.
    await pageBackAr(tester);
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text(StringsAr.itemsAndStock));
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('itemsSearchField')),
      'شكر',
    );
    await flushRealAsyncChain(tester);
    await tester.pump();
    expect(find.text('سكر'), findsOneWidget);
    expect(find.text('رز'), findsNothing);
  });

  testWidgets('تأكيد جرد صنفين في دفعة واحدة يسجّل الاثنين',
      (tester) async {
    Item? sugar;
    Item? rice;
    final db = await openSeededDb(tester, (db) async {
      final seeded = await seedStocktakeItems(db);
      sugar = seeded.$1;
      rice = seeded.$2;
    });
    await pumpAppWithDb(tester, db);
    await goToStocktake(tester);

    await enterCounted(tester, sugar!.id, '97');
    await enterCounted(tester, rice!.id, '52');
    await tapConfirm(tester);

    expect(find.text(StringsAr.stocktakeSuccessTitle), findsOneWidget);
    expect(find.text('مطابق: 0'), findsOneWidget);
    expect(find.text('عجز: 1'), findsOneWidget);
    expect(find.text('زيادة: 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('stocktakeDoneButton')));
    await pumpDialogClose(tester);
    await flushRealAsyncChain(tester);

    // السطران في السجل معًا (معاملة واحدة — بلا حفظ جزئي)،
    // والرصيدان محدَّثان.
    final ledger = SqfliteLedgerRepository();
    final sugarEntries = (await tester
        .runAsync(() => ledger.entriesForItem(db, sugar!.id)))!;
    final sugarStocktake = sugarEntries
        .where((e) => e.kind == LedgerKind.stocktake)
        .toList();
    expect(sugarStocktake, hasLength(1));
    expect(sugarStocktake.single.quantityMilli, -3000);
    final riceEntries = (await tester
        .runAsync(() => ledger.entriesForItem(db, rice!.id)))!;
    final riceStocktake = riceEntries
        .where((e) => e.kind == LedgerKind.stocktake)
        .toList();
    expect(riceStocktake, hasLength(1));
    expect(riceStocktake.single.quantityMilli, 2000);
    expect(
      await tester.runAsync(() => ledger.stockForItem(db, sugar!.id)),
      97000,
    );
    expect(
      await tester.runAsync(() => ledger.stockForItem(db, rice!.id)),
      52000,
    );
  });
}
