import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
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
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      StartupGate(openDatabase: () async => db),
    );
    await flushRealAsyncChain(tester, steps: 8);
  }

  Future<void> goToReturns(WidgetTester tester) async {
    await tester.tap(find.text(StringsAr.returns));
    await tester.pump(const Duration(milliseconds: 500));
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
  }

  /// إكمال حركة إغلاق نافذة منبثقة بعد الحفظ أو الإلغاء.
  Future<void> pumpDialogClose(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// بيع مزروع: سكر 20 قطاعي (600 ج.س) + ملح 5 قطاعي (50 ج.س)
  /// في مجموعة واحدة بإجمالي 650 ج.س. سكر رصيده 100، ملح 50.
  Future<RecordSaleResult> seedSale(Database db) async {
    final items = SqfliteItemRepository();
    final ledger = SqfliteLedgerRepository();
    final sugar = await AddItemUseCase(items, ledger)(
      db,
      name: 'سكر',
      retailPricePiasters: 3000,
      initialQuantityMilli: 100000,
    );
    final salt = await AddItemUseCase(items, ledger)(
      db,
      name: 'ملح',
      retailPricePiasters: 1000,
      initialQuantityMilli: 50000,
    );
    return RecordSaleUseCase(items, ledger)(db, [
      SaleLineInput(itemId: sugar.id, quantityMilli: 20000),
      SaleLineInput(itemId: salt.id, quantityMilli: 5000),
    ]);
  }

  Future<int> stockOf(WidgetTester tester, Database db, String itemId) async {
    final ledger = SqfliteLedgerRepository();
    return (await tester.runAsync(() => ledger.stockForItem(db, itemId)))!;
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

  /// توسيع بطاقة المجموعة لتظهر سطورها.
  Future<void> expandGroup(WidgetTester tester, String groupId) async {
    await tester.tap(find.byKey(Key('returnGroup-$groupId')));
    await tester.pumpAndSettle();
  }

  testWidgets('قائمة المرتجع تعرض المجموعة بإجماليها الأصلي والصافي',
      (tester) async {
    RecordSaleResult? sale;
    final db = await openSeededDb(tester, (db) async {
      sale = await seedSale(db);
    });
    await pumpAppWithDb(tester, db);
    await goToReturns(tester);

    expect(
      find.textContaining('الإجمالي الأصلي: 650 ج.س'),
      findsOneWidget,
    );
    expect(
      find.textContaining('الصافي بعد المرتجع: 650 ج.س'),
      findsOneWidget,
    );

    await expandGroup(tester, sale!.saleGroupId);
    expect(find.text('سكر'), findsOneWidget);
    expect(find.text('ملح'), findsOneWidget);
    expect(find.textContaining('المباع: 20 حبة'), findsOneWidget);
    expect(find.textContaining('المتبقي: 20 حبة'), findsOneWidget);
  });

  testWidgets('حالة الفراغ تعلّم التاجر عند غياب المبيعات',
      (tester) async {
    final db = (await tester.runAsync(openMemoryDb))!;
    addTearDown(db.close);
    await pumpAppWithDb(tester, db);
    await goToReturns(tester);

    expect(find.text(StringsAr.returnsEmptyTitle), findsOneWidget);
    expect(find.text(StringsAr.returnsEmptyBody), findsOneWidget);
  });

  testWidgets('نافذة التأكيد تظهر قبل التنفيذ والإرجاع الجزئي يحدّث المتبقي',
      (tester) async {
    RecordSaleResult? sale;
    final db = await openSeededDb(tester, (db) async {
      sale = await seedSale(db);
    });
    final sugarId = await itemIdByName(tester, db, 'سكر');
    await pumpAppWithDb(tester, db);
    await goToReturns(tester);
    await expandGroup(tester, sale!.saleGroupId);

    final sugarLineId =
        sale!.lines.firstWhere((l) => l.itemId == sugarId).id;
    await tester.tap(find.byKey(Key('returnLineButton-$sugarLineId')));
    await tester.pumpAndSettle();

    // النافذة ظهرت قبل أي تنفيذ — والرصيد ما زال مخصومًا.
    expect(find.text(StringsAr.returnLineTitle), findsOneWidget);
    expect(find.byKey(const Key('returnQuantityField')), findsOneWidget);
    expect(await stockOf(tester, db, sugarId), 80000);

    // الخانة مملوءة بالمتبقي (20) — نرجع 5 فقط.
    await tester.enterText(
      find.byKey(const Key('returnQuantityField')),
      '5',
    );
    await tester.tap(find.byKey(const Key('returnConfirmButton')));
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.returnSuccess), findsOneWidget);
    // إعادة تحميل القائمة بعد الإلغاء (FutureProvider).
    await flushRealAsyncChain(tester);
    await tester.pump();

    // المتبقي صار 15، والرصيد عاد 85، والصافي 500.
    expect(find.textContaining('المتبقي: 15 حبة'), findsOneWidget);
    expect(find.textContaining('المرتجع: 5 حبة'), findsOneWidget);
    expect(await stockOf(tester, db, sugarId), 85000);
    expect(
      find.textContaining('الصافي بعد المرتجع: 500 ج.س'),
      findsOneWidget,
    );
  });

  testWidgets('إرجاع أكثر من المتبقي مرفوض في النافذة بلا تنفيذ',
      (tester) async {
    RecordSaleResult? sale;
    final db = await openSeededDb(tester, (db) async {
      sale = await seedSale(db);
    });
    final sugarId = await itemIdByName(tester, db, 'سكر');
    await pumpAppWithDb(tester, db);
    await goToReturns(tester);
    await expandGroup(tester, sale!.saleGroupId);

    final sugarLineId =
        sale!.lines.firstWhere((l) => l.itemId == sugarId).id;
    await tester.tap(find.byKey(Key('returnLineButton-$sugarLineId')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('returnQuantityField')),
      '25',
    );
    await tester.tap(find.byKey(const Key('returnConfirmButton')));
    await tester.pump();

    // الخطأ يظهر والنافذة ما زالت مفتوحة، والرصيد بلا تغيير.
    expect(find.text(StringsAr.invalidReturnQuantity), findsOneWidget);
    expect(find.text(StringsAr.returnLineTitle), findsOneWidget);
    expect(await stockOf(tester, db, sugarId), 80000);

    await tester.tap(find.text(StringsAr.cancel));
    await pumpDialogClose(tester);
    await tester.pump();
    expect(find.text(StringsAr.returnLineTitle), findsNothing);
    expect(await stockOf(tester, db, sugarId), 80000);
  });

  testWidgets(
      'إرجاع سطر كامل يحدّث المتبقي، وإرجاعه مرة ثانية مرفوض والزر معطّل',
      (tester) async {
    RecordSaleResult? sale;
    final db = await openSeededDb(tester, (db) async {
      sale = await seedSale(db);
    });
    final sugarId = await itemIdByName(tester, db, 'سكر');
    await pumpAppWithDb(tester, db);
    await goToReturns(tester);
    await expandGroup(tester, sale!.saleGroupId);

    final sugarLineId =
        sale!.lines.firstWhere((l) => l.itemId == sugarId).id;
    await tester.tap(find.byKey(Key('returnLineButton-$sugarLineId')));
    await tester.pumpAndSettle();
    // الخانة مملوءة بالمتبقي كاملًا (20) — تأكيد بلا تعديل.
    await tester.tap(find.byKey(const Key('returnConfirmButton')));
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.returnSuccess), findsOneWidget);
    // إعادة تحميل القائمة بعد الإلغاء (FutureProvider).
    await flushRealAsyncChain(tester);
    await tester.pump();

    expect(find.textContaining('المتبقي: 0 حبة'), findsOneWidget);
    expect(await stockOf(tester, db, sugarId), 100000);
    // زر الإرجاع اختفى وحلّ محله «مُرتجع بالكامل».
    expect(find.byKey(Key('returnLineButton-$sugarLineId')), findsNothing);
    expect(find.text(StringsAr.fullyReturned), findsOneWidget);
    // سطر الملح ما زال قابلًا للإرجاع.
    final saltId = await itemIdByName(tester, db, 'ملح');
    final saltLineId =
        sale!.lines.firstWhere((l) => l.itemId == saltId).id;
    expect(
      find.byKey(Key('returnLineButton-$saltLineId')),
      findsOneWidget,
    );
  });

  testWidgets('إلغاء مجموعة يعيد الكمية للمخزون كاملة', (tester) async {
    RecordSaleResult? sale;
    final db = await openSeededDb(tester, (db) async {
      sale = await seedSale(db);
    });
    final sugarId = await itemIdByName(tester, db, 'سكر');
    final saltId = await itemIdByName(tester, db, 'ملح');
    await pumpAppWithDb(tester, db);
    await goToReturns(tester);
    await expandGroup(tester, sale!.saleGroupId);

    await tester.tap(
      find.byKey(Key('cancelSaleButton-${sale!.saleGroupId}')),
    );
    await tester.pumpAndSettle();

    // نافذة التأكيد ظهرت قبل التنفيذ — والأرصدة ما زالت مخصومة.
    // (العنوان وزر التأكيد يحملان النص نفسه، فيُتحقق من الزر
    // بمفتاحه بدل النص.)
    expect(
      find.byKey(const Key('cancelSaleConfirmButton')),
      findsOneWidget,
    );
    expect(await stockOf(tester, db, sugarId), 80000);
    expect(await stockOf(tester, db, saltId), 45000);

    await tester.tap(find.byKey(const Key('cancelSaleConfirmButton')));
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    expect(find.text(StringsAr.cancelSaleSuccess), findsOneWidget);
    // إعادة تحميل القائمة بعد الإلغاء (FutureProvider).
    await flushRealAsyncChain(tester);
    await tester.pump();

    // الكميتان عادتا للمخزون، والصافي صفر.
    expect(await stockOf(tester, db, sugarId), 100000);
    expect(await stockOf(tester, db, saltId), 50000);
    expect(
      find.textContaining('الصافي بعد المرتجع: 0 ج.س'),
      findsOneWidget,
    );
    // سجلا الإلغاء في السجل.
    final ledger = SqfliteLedgerRepository();
    final entries = (await tester
        .runAsync(() => ledger.entriesByGroup(db, sale!.saleGroupId)))!;
    expect(
      entries.where((e) => e.kind == LedgerKind.cancel),
      hasLength(2),
    );
  });
}
