import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
import 'package:dukkani/l10n/strings_ar.dart';
import 'package:dukkani/presentation/screens/items_stock_screen.dart';
import 'package:flutter/foundation.dart';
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

  Future<void> goToItems(WidgetTester tester) async {
    await tester.tap(find.text(StringsAr.itemsAndStock));
    // إكمال حركة الانتقال أولًا (ضخة بلا مدة لا تقدّم زمن
    // الرسوم المتحركة، فيبقى الدفع نصف مكتمل ويُبتلع الرجوع).
    await tester.pump(const Duration(milliseconds: 500));
    // تحميل القائمة عمل قرص حقيقي — منحها وقتًا لتكتمل.
    // لا `pumpAndSettle` هنا أبدًا: مؤشر التحميل يدور بلا نهاية
    // في async المزيفة حتى يكتمل التحميل، فيتوقف الاختبار
    // (نفس صنف عطل بوابة الإقلاع في المرحلة 2).
    await flushRealAsyncChain(tester);
  }

  Future<void> openAddDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('addItemButton')));
    await tester.pumpAndSettle();
  }

  /// إكمال حركة إغلاق نافذة منبثقة بعد حفظ أو إلغاء.
  ///
  /// ضخة واحدة بمدة لا تكفي: `pump(Duration)` تقدّم الزمن لكن
  /// الرسوم المتحركة لا تتحرك إلا في الضخة التالية، وضخة بلا مدة
  /// لا تقدّم الزمن أصلًا — فتبقى النافذة في الشجرة وتجدها
  /// `find` رغم إغلاقها (ظهر في اختبار الإلغاء).
  Future<void> pumpDialogClose(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('حالة الفراغ تعلّم التاجر وزر الإضافة ظاهر', (tester) async {
    await pumpApp(tester);
    await goToItems(tester);

    expect(find.text(StringsAr.itemsStockEmptyTitle), findsOneWidget);
    expect(find.text(StringsAr.itemsStockEmptyBody), findsOneWidget);
    expect(find.byKey(const Key('addItemButton')), findsOneWidget);
    expect(find.byKey(const Key('itemsSearchField')), findsOneWidget);
  });

  testWidgets('تدفق إضافة أول صنف مكتمل: 3 خانات فقط', (tester) async {
    await pumpApp(tester);
    await goToItems(tester);

    await openAddDialog(tester);
    await tester.enterText(
      find.byKey(const Key('itemNameField')),
      'سكر',
    );
    await tester.enterText(
      find.byKey(const Key('retailPriceField')),
      '30',
    );
    await tester.enterText(
      find.byKey(const Key('quantityField')),
      '100',
    );
    await tester.tap(find.byKey(const Key('itemFormSaveButton')));
    await flushRealAsyncChain(tester);
    // إكمال حركة إغلاق النافذة قبل التأكد — وإلا بقي حقل الاسم
    // ظاهرًا في الشجرة أثناء خروج النافذة.
    await pumpDialogClose(tester);

    expect(find.text('سكر'), findsOneWidget);
    expect(find.textContaining('100 حبة'), findsOneWidget);
    expect(find.textContaining('30 ج.س'), findsOneWidget);
    // بلا سعر جملة: يُعرض «نفس القطاعي» بصراحة.
    expect(find.textContaining(StringsAr.wholesaleSameAsRetail),
        findsOneWidget);
  });

  testWidgets('الحقول الإلزامية تُرفض فارغة ولا يُحفظ شيء',
      (tester) async {
    await pumpApp(tester);
    await goToItems(tester);

    await openAddDialog(tester);
    await tester.tap(find.byKey(const Key('itemFormSaveButton')));
    await tester.pump();

    expect(find.text(StringsAr.requiredField), findsNWidgets(3));

    await tester.tap(find.text(StringsAr.cancel));
    await pumpDialogClose(tester);
    // زر الإلغاء موجود في النافذة فقط (عنوانها «إضافة صنف» هو
    // نفسه نص زر الإضافة في الشاشة فلا يصلح للتحقق من الإغلاق).
    expect(find.text(StringsAr.cancel), findsNothing);
    expect(find.text(StringsAr.itemsStockEmptyTitle), findsOneWidget);
  });

  testWidgets('الخيارات الإضافية: وحدة وسعر جملة وسعر شراء',
      (tester) async {
    // فتح القاعدة عمل قرص حقيقي — في async حقيقية لا مزيفة،
    // حتى لا يتجمد في منطقة الاختبار المزيفة.
    final sharedDb = (await tester.runAsync(openMemoryDb))!;
    addTearDown(sharedDb.close);
    await pumpApp(tester, sharedDb: sharedDb);
    await goToItems(tester);

    await openAddDialog(tester);
    await tester.enterText(
      find.byKey(const Key('itemNameField')),
      'سكر',
    );
    await tester.enterText(
      find.byKey(const Key('retailPriceField')),
      '30',
    );
    await tester.enterText(
      find.byKey(const Key('quantityField')),
      '100',
    );
    await tester.tap(find.text(StringsAr.moreOptions));
    // لا `pumpAndSettle` بعد إدخال نص: مؤشر النص الوامض يجدول
    // إطارات بلا نهاية فيدور `pumpAndSettle` حتى مهلة 10 دقائق.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(
      find.byKey(const Key('unitField')),
      'شوال',
    );
    await tester.enterText(
      find.byKey(const Key('wholesalePriceField')),
      '25',
    );
    await tester.enterText(
      find.byKey(const Key('purchasePriceField')),
      '20',
    );
    await tester.tap(find.byKey(const Key('itemFormSaveButton')));
    await flushRealAsyncChain(tester);
    await pumpDialogClose(tester);

    expect(find.textContaining('100 شوال'), findsOneWidget);
    expect(find.textContaining('25 ج.س'), findsOneWidget);
    // سعر الشراء الافتتاحي أصبح متوسط التكلفة.
    final items = SqfliteItemRepository();
    final saved = (await tester.runAsync(() => items.list(sharedDb)))!.single;
    expect(saved.costPricePiasters, 2000);
    expect(saved.unit, 'شوال');
  });

  testWidgets('البحث العربي: همزات وتاء مربوطة وبادئة', (tester) async {
    final addItem = AddItemUseCase(
      SqfliteItemRepository(),
      SqfliteLedgerRepository(),
    );
    // البذر عمل قاعدة بيانات متعدد الخطوات — في async حقيقية
    // لا مزيفة، حتى لا يتجمد في منطقة الاختبار المزيفة.
    final sharedDb = (await tester.runAsync(() async {
      final db = await openMemoryDb();
      await addItem.call(
        db,
        name: 'أرز',
        retailPricePiasters: 4000,
        initialQuantityMilli: 50000,
      );
      await addItem.call(
        db,
        name: 'قهوة',
        retailPricePiasters: 6000,
        initialQuantityMilli: 20000,
      );
      await addItem.call(
        db,
        name: 'سكر',
        retailPricePiasters: 3000,
        initialQuantityMilli: 100000,
      );
      return db;
    }))!;
    addTearDown(sharedDb.close);

    await pumpApp(tester, sharedDb: sharedDb);
    await goToItems(tester);
    expect(find.text('أرز'), findsOneWidget);
    expect(find.text('قهوة'), findsOneWidget);
    expect(find.text('سكر'), findsOneWidget);

    // همزة الألف: «ارز» تجد «أرز».
    await tester.enterText(
      find.byKey(const Key('itemsSearchField')),
      'ارز',
    );
    await flushRealAsyncChain(tester);
    expect(find.text('أرز'), findsOneWidget);
    expect(find.text('قهوة'), findsNothing);
    expect(find.text('سكر'), findsNothing);

    // تاء مربوطة/هاء: «قهوه» تجد «قهوة».
    await tester.enterText(
      find.byKey(const Key('itemsSearchField')),
      'قهوه',
    );
    await flushRealAsyncChain(tester);
    expect(find.text('قهوة'), findsOneWidget);
    expect(find.text('أرز'), findsNothing);

    // بادئة: «سك» تجد «سكر».
    await tester.enterText(
      find.byKey(const Key('itemsSearchField')),
      'سك',
    );
    await flushRealAsyncChain(tester);
    expect(find.text('سكر'), findsOneWidget);

    // بلا نتائج: رسالة صريحة لا قائمة فارغة صامتة.
    await tester.enterText(
      find.byKey(const Key('itemsSearchField')),
      'شاي',
    );
    await flushRealAsyncChain(tester);
    expect(find.text(StringsAr.noResultsFor('شاي')), findsOneWidget);

    // مسح البحث يعيد القائمة كاملة.
    await tester.enterText(
      find.byKey(const Key('itemsSearchField')),
      '',
    );
    await tester.pump();
    expect(find.text('أرز'), findsOneWidget);
    expect(find.text('قهوة'), findsOneWidget);
    expect(find.text('سكر'), findsOneWidget);
  });

  testWidgets('الناقص مميّز: رصيد 3 يظهر ناقصًا ورصيد 70 لا',
      (tester) async {
    final addItem = AddItemUseCase(
      SqfliteItemRepository(),
      SqfliteLedgerRepository(),
    );
    final sharedDb = (await tester.runAsync(() async {
      final db = await openMemoryDb();
      await addItem.call(
        db,
        name: 'سكر',
        retailPricePiasters: 3000,
        initialQuantityMilli: 70000,
      );
      await addItem.call(
        db,
        name: 'ملح',
        retailPricePiasters: 1000,
        initialQuantityMilli: 3000,
      );
      return db;
    }))!;
    addTearDown(sharedDb.close);

    await pumpApp(tester, sharedDb: sharedDb);
    await goToItems(tester);

    expect(find.text(StringsAr.lowStock), findsOneWidget);
    // النطاق شاشة الأصناف وحدها: الداش بورد خلفها في الشجرة
    // وتعرض نفس الرصيد في تنبيهات الناقص («المتبقي: 3 حبة»)،
    // فالبحث بلا نطاق يجد النص مرتين (قاعدة المرحلة 5).
    final itemsScreen = find.byType(ItemsStockScreen);
    expect(
      find.descendant(
        of: itemsScreen,
        matching: find.textContaining('3 حبة'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: itemsScreen,
        matching: find.textContaining('70 حبة'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('استلام بضاعة يزيد المخزون ويحدّث متوسط التكلفة',
      (tester) async {
    final addItem = AddItemUseCase(
      SqfliteItemRepository(),
      SqfliteLedgerRepository(),
    );
    final sharedDb = (await tester.runAsync(() async {
      final db = await openMemoryDb();
      await addItem.call(
        db,
        name: 'سكر',
        retailPricePiasters: 3000,
        initialQuantityMilli: 70000,
        purchasePricePiasters: 2000,
      );
      return db;
    }))!;
    addTearDown(sharedDb.close);

    await pumpApp(tester, sharedDb: sharedDb);
    await goToItems(tester);
    expect(find.textContaining('70 حبة'), findsOneWidget);

    await tester.tap(find.text(StringsAr.receiveGoods));
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.receiveGoodsFor('سكر')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('receiveQuantityField')),
      '30',
    );
    await tester.enterText(
      find.byKey(const Key('receivePriceField')),
      '25',
    );
    await tester.tap(find.byKey(const Key('receiveSaveButton')));
    await flushRealAsyncChain(tester);
    await pumpDialogClose(tester);

    expect(find.textContaining('100 حبة'), findsOneWidget);
    // متوسط التكلفة: (70×2000 + 30×2500) / 100 = 2150.
    // عمل القاعدة المباشر في جسم الاختبار يتجمد في async المزيفة.
    final items = SqfliteItemRepository();
    final saved =
        (await tester.runAsync(() => items.list(sharedDb)))!.single;
    expect(saved.costPricePiasters, 2150);
  });

  testWidgets('تعديل الصنف يغيّر السعر ويبقي المخزون', (tester) async {
    final addItem = AddItemUseCase(
      SqfliteItemRepository(),
      SqfliteLedgerRepository(),
    );
    final sharedDb = (await tester.runAsync(() async {
      final db = await openMemoryDb();
      await addItem.call(
        db,
        name: 'سكر',
        retailPricePiasters: 3000,
        initialQuantityMilli: 70000,
      );
      return db;
    }))!;
    addTearDown(sharedDb.close);

    await pumpApp(tester, sharedDb: sharedDb);
    await goToItems(tester);

    await tester.tap(find.text(StringsAr.editItem));
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.editItemTitle), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('retailPriceField')),
      '35',
    );
    await tester.tap(find.byKey(const Key('itemFormSaveButton')));
    await flushRealAsyncChain(tester);
    await pumpDialogClose(tester);

    expect(find.textContaining('35 ج.س'), findsOneWidget);
    expect(find.textContaining('70 حبة'), findsOneWidget);
  });

  testWidgets('استلام بضاعة بلا سعر شراء يزيد المخزون بلا تكلفة',
      (tester) async {
    final addItem = AddItemUseCase(
      SqfliteItemRepository(),
      SqfliteLedgerRepository(),
    );
    late final String itemId;
    final sharedDb = (await tester.runAsync(() async {
      final db = await openMemoryDb();
      final item = await addItem.call(
        db,
        name: 'سكر',
        retailPricePiasters: 3000,
        initialQuantityMilli: 50000,
      );
      itemId = item.id;
      return db;
    }))!;
    addTearDown(sharedDb.close);

    await pumpApp(tester, sharedDb: sharedDb);
    await goToItems(tester);

    await tester.tap(find.text(StringsAr.receiveGoods));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('receiveQuantityField')),
      '10',
    );
    await tester.tap(find.byKey(const Key('receiveSaveButton')));
    await flushRealAsyncChain(tester);
    await pumpDialogClose(tester);

    expect(find.textContaining('60 حبة'), findsOneWidget);
    final items = SqfliteItemRepository();
    final saved =
        await tester.runAsync(() => items.getById(sharedDb, itemId));
    // بلا سعر شراء تبقى التكلفة غير معروفة والربح «—».
    expect(saved!.costPricePiasters, isNull);
  });
}
