import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dukkani/core/errors.dart';
import 'package:dukkani/core/money.dart';
import 'package:dukkani/core/quantity.dart';
import 'package:dukkani/core/search/normalize.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/data/repositories/settings_repository_impl.dart';
import 'package:dukkani/data/repositories/synonym_repository_impl.dart';
import 'package:dukkani/domain/entities/item.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
import 'package:dukkani/domain/usecases/backup_usecase.dart';
import 'package:dukkani/domain/usecases/record_expense_usecase.dart';
import 'package:dukkani/domain/usecases/record_purchase_usecase.dart';
import 'package:dukkani/domain/usecases/record_reversal_usecase.dart';
import 'package:dukkani/domain/usecases/record_sale_usecase.dart';
import 'package:dukkani/domain/usecases/record_stocktake_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

Item makeItem({
  required String id,
  required String name,
  int retail = 5000,
  int? wholesale,
  int? cost,
  int threshold = 5000,
  int? minWholesaleQty,
  String unit = 'حبة',
}) {
  final now = DateTime.now().toIso8601String();
  return Item.create(
    id: id,
    name: name,
    unit: unit,
    retailPricePiasters: retail,
    wholesalePricePiasters: wholesale,
    costPricePiasters: cost,
    alertThresholdMilli: threshold,
    minWholesaleQtyMilli: minWholesaleQty,
    createdAt: now,
  );
}

/// يبني ملف ZIP يحوي `backup.json` بالمحتوى المعطى.
Uint8List zipWithJson(Map<String, Object?> json) {
  final textBytes = utf8.encode(jsonEncode(json));
  final archive = Archive()
    ..addFile(ArchiveFile('backup.json', textBytes.length, textBytes));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Database db;
  final items = SqfliteItemRepository();
  final ledger = SqfliteLedgerRepository();
  final settings = SqfliteSettingsRepository();
  final synonyms = SqfliteSynonymRepository();
  late RecordSaleUseCase recordSale;
  late RecordPurchaseUseCase recordPurchase;
  late RecordExpenseUseCase recordExpense;
  late RecordStocktakeUseCase recordStocktake;
  late RecordReversalUseCase recordReversal;

  setUp(() async {
    db = await openMemoryDb();
    recordSale = RecordSaleUseCase(items, ledger);
    recordPurchase = RecordPurchaseUseCase(items, ledger);
    recordExpense = RecordExpenseUseCase(ledger);
    recordStocktake = RecordStocktakeUseCase(items, ledger);
    recordReversal = RecordReversalUseCase(ledger);
  });

  tearDown(() async {
    await db.close();
  });

  /// سكر: قطاعي 50 جنيهًا، جملة 45، تكلفة 40 — رصيد 10 وحدات.
  Future<void> stockSugar({int quantityMilli = 10000}) async {
    await items.create(
      db,
      makeItem(
        id: 'sugar',
        name: 'سكر',
        retail: 5000,
        wholesale: 4500,
        cost: 4000,
        unit: 'شوال',
      ),
    );
    await recordPurchase(
      db,
      itemId: 'sugar',
      quantityMilli: quantityMilli,
      unitPricePiasters: 4000,
    );
  }

  group('D1 — المتبقي لكل سطر على حدة', () {
    test('(أ) سطران لنفس الصنف بسعرين مختلفين ثم إرجاع أحدهما مرتين', () async {
      await stockSugar();
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 5000),
        const SaleLineInput(
          itemId: 'sugar',
          quantityMilli: 5000,
          saleType: SaleType.wholesale,
        ),
      ]);
      expect(sale.totalPiasters, 47500); // 25000 + 22500
      final retailLine = sale.lines.firstWhere(
        (e) => e.saleType == SaleType.retail,
      );
      final returned = await recordReversal.returnSaleLine(db, retailLine.id);
      expect(returned.lineTotalPiasters, -25000);
      expect(await ledger.stockForItem(db, 'sugar'), 5000);
      // الإرجاع الثاني لنفس السطر مرفوض — المتبقي لسطر
      // القطاعي صفر، مع أن سطر الجملة لم يُرجع بعد.
      expect(
        () => recordReversal.returnSaleLine(db, retailLine.id),
        throwsA(isA<InvalidInputException>()),
      );
      expect(await ledger.stockForItem(db, 'sugar'), 5000);
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 22500);
    });

    test('(ب) إرجاع جزئي لسطر ثم إلغاء المجموعة — المسترد = الإيراد تمامًا',
        () async {
      await stockSugar();
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 5000),
        const SaleLineInput(
          itemId: 'sugar',
          quantityMilli: 5000,
          saleType: SaleType.wholesale,
        ),
      ]);
      final retailLine = sale.lines.firstWhere(
        (e) => e.saleType == SaleType.retail,
      );
      final partial = await recordReversal.returnSaleLine(
        db,
        retailLine.id,
        quantityMilli: 2000,
      );
      expect(partial.lineTotalPiasters, -10000);
      final cancelled = await recordReversal.cancelSale(db, sale.saleGroupId);
      expect(cancelled.length, 2);
      final cancelledRefund = cancelled.fold<int>(
        0,
        (sum, e) => sum + (-e.lineTotalPiasters),
      );
      // المتبقي: قطاعي 3000 × 5000 = 15000، جملة 5000 × 4500 = 22500.
      expect(cancelledRefund, 37500);
      expect(-partial.lineTotalPiasters + cancelledRefund, 47500);
      expect(await ledger.stockForItem(db, 'sugar'), 10000);
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 0);
      expect(summary.cogsPiasters, 0);
      expect(summary.netProfitPiasters, 0);
    });
  });

  group('D2 — الشراء والجرد يرفضان الصنف غير النشط', () {
    test('شراء صنف غير نشط يُرفض', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await items.deactivate(db, 'tea');
      expect(
        () => recordPurchase(
          db,
          itemId: 'tea',
          quantityMilli: 1000,
          unitPricePiasters: 1500,
        ),
        throwsA(isA<InvalidInputException>()),
      );
    });

    test('جرد صنف غير نشط يُرفض — مفردًا ودفعة', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await items.deactivate(db, 'tea');
      expect(
        () => recordStocktake(db, itemId: 'tea', countedMilli: 0),
        throwsA(isA<InvalidInputException>()),
      );
      expect(
        () => recordStocktake.recordBatch(
          db,
          counts: {'tea': 0},
          idempotencyKey: 'batch-1',
        ),
        throwsA(isA<InvalidInputException>()),
      );
    });
  });

  group('D3 — الاستعادة تتحقق من ثوابت الأعمال', () {
    test('سطر بيع بكمية موجبة يرفض الملف كله', () async {
      final target = await openMemoryDb();
      addTearDown(target.close);
      final sugar = makeItem(id: 'sugar', name: 'سكر');
      final badSale = LedgerEntry(
        id: 'bad-1',
        idempotencyKey: 'bad-key-1',
        saleGroupId: 'g1',
        itemId: 'sugar',
        kind: LedgerKind.sale,
        saleType: SaleType.retail,
        quantityMilli: 1000, // البيع سالب — هذا موجب.
        unitPricePiasters: 5000,
        lineTotalPiasters: 5000,
        createdAt: DateTime.now().toIso8601String(),
      );
      final bytes = zipWithJson({
        'version': 1,
        'app': 'dukkani',
        'items': [sugar.toMap()],
        'ledger_entries': [badSale.toMap()],
      });
      expect(
        () => BackupUseCase(items, ledger, settings, synonyms)
            .importBackup(target, bytes),
        throwsA(isA<BackupFormatException>()),
      );
      // الرفض يرتدّ بكل شيء: حتى الصنف لم يُستورد.
      expect(await items.list(target), isEmpty);
    });

    test('سطر يشير لصنف غير موجود يرفض الملف كله', () async {
      final target = await openMemoryDb();
      addTearDown(target.close);
      final ghost = LedgerEntry(
        id: 'ghost-1',
        idempotencyKey: 'ghost-key-1',
        itemId: 'ghost',
        kind: LedgerKind.purchase,
        quantityMilli: 1000,
        unitPricePiasters: 1000,
        lineTotalPiasters: 1000,
        createdAt: DateTime.now().toIso8601String(),
      );
      final bytes = zipWithJson({
        'version': 1,
        'app': 'dukkani',
        'items': [],
        'ledger_entries': [ghost.toMap()],
      });
      expect(
        () => BackupUseCase(items, ledger, settings, synonyms)
            .importBackup(target, bytes),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('معرّف مكرر بمفتاح عدم تكرار مختلف يرفض الملف كله', () async {
      await items.create(db, makeItem(id: 'sugar', name: 'سكر'));
      await ledger.insert(
        db,
        LedgerEntry(
          id: 'e1',
          idempotencyKey: 'k1',
          itemId: 'sugar',
          kind: LedgerKind.purchase,
          quantityMilli: 1000,
          lineTotalPiasters: 0,
          createdAt: DateTime.now().toIso8601String(),
        ),
      );
      final clash = LedgerEntry(
        id: 'e1',
        idempotencyKey: 'k2', // نفس المعرّف، مفتاح مختلف.
        itemId: 'sugar',
        kind: LedgerKind.purchase,
        quantityMilli: 1000,
        lineTotalPiasters: 0,
        createdAt: DateTime.now().toIso8601String(),
      );
      final bytes = zipWithJson({
        'version': 1,
        'app': 'dukkani',
        'items': [(await items.getById(db, 'sugar'))!.toMap()],
        'ledger_entries': [clash.toMap()],
      });
      expect(
        () => BackupUseCase(items, ledger, settings, synonyms)
            .importBackup(db, bytes),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });

  group('D4 — الاستعادة لا تكتب فوق بيانات أحدث', () {
    test('صنف محلي أحدث من نسخة الاحتياط يُحفظ ويُتخطى', () async {
      final target = await openMemoryDb();
      addTearDown(target.close);
      final local = Item.create(
        id: 'sugar',
        name: 'سكر جديد',
        retailPricePiasters: 5000,
        createdAt: '2030-01-01T00:00:00.000',
      );
      await items.create(target, local);
      final oldMap = Item.create(
        id: 'sugar',
        name: 'سكر قديم',
        retailPricePiasters: 5000,
        createdAt: '2026-01-01T00:00:00.000',
      ).toMap();
      final bytes = zipWithJson({
        'version': 1,
        'app': 'dukkani',
        'items': [oldMap],
        'ledger_entries': [],
      });
      final result = await BackupUseCase(items, ledger, settings, synonyms)
          .importBackup(target, bytes);
      expect(result.itemsImported, 0);
      expect((await items.getById(target, 'sugar'))!.name, 'سكر جديد');
    });
  });

  group('D5 + D6 + D22 — الفاصلة والخانات العشرية والتدوين العلمي', () {
    test('الفاصلة فاصل آلاف في المال والكميات معًا', () {
      expect(Quantity.fromDecimalString('1,250').milli, 1250000);
      expect(Quantity.fromDecimalString('1,250.50').milli, 1250500);
      expect(Money.tryParsePoundsToPiasters('1,250'), 125000);
      expect(Money.tryParsePoundsToPiasters('1,250.50'), 125050);
      // الفاصلة الواحدة القديمة تبقى عشرية.
      expect(Quantity.fromDecimalString('1,5').milli, 1500);
      expect(Money.tryParsePoundsToPiasters('30,5'), 3050);
    });

    test('أكثر من 3 خانات عشرية في الكمية مرفوضة', () {
      expect(
        () => Quantity.fromDecimalString('1.2345'),
        throwsFormatException,
      );
      expect(Quantity.fromDecimalString('1.234').milli, 1234);
    });

    test('التدوين العلمي مرفوض في المال', () {
      expect(Money.tryParsePoundsToPiasters('1e3'), isNull);
      expect(Money.tryParsePoundsToPiasters('1E3'), isNull);
      expect(Money.tryParsePoundsToPiasters('3e2'), isNull);
    });
  });

  group('D7 — متوسط التكلفة بلا التفاف فوق 64 بت', () {
    test('قيم ضخمة: المتوسط الدقيق لا قيمة ملتفّة', () async {
      // الوسيط `stock * oldCost` يتجاوز int64 هنا (9e18 × 9e18)،
      // فالكود القديم كان يلتف بصمت ويخزّن متوسطًا خاطئًا
      // (وقد يرفضه CHECK التكلفة في المخطط). المتوسط المرجّح
      // لمدخلات ضمن int64 يبقى ضمنه رياضيًا، فالفحص بـ BigInt
      // يعطي القيمة الدقيقة — وحارس ArgumentError يبقى دفاعًا
      // في العمق لما لو تجاوزت النتيجة النطاق يومًا.
      const huge = 9000000000000000000; // 9e18 < maxInt64.
      await items.create(
        db,
        makeItem(id: 'gold', name: 'ذهب', cost: huge),
      );
      await ledger.insert(
        db,
        LedgerEntry(
          id: 'seed-huge',
          idempotencyKey: 'seed-huge-key',
          itemId: 'gold',
          kind: LedgerKind.purchase,
          quantityMilli: huge,
          lineTotalPiasters: 0,
          createdAt: DateTime.now().toIso8601String(),
        ),
      );
      expect(await ledger.stockForItem(db, 'gold'), huge);
      await recordPurchase(
        db,
        itemId: 'gold',
        quantityMilli: 1000,
        unitPricePiasters: 100,
      );
      final expected =
          (BigInt.from(huge) * BigInt.from(huge) +
                  BigInt.from(1000) * BigInt.from(100)) ~/
              (BigInt.from(huge) + BigInt.from(1000));
      expect(
        (await items.getById(db, 'gold'))!.costPricePiasters,
        expected.toInt(),
      );
      expect(await ledger.stockForItem(db, 'gold'), huge + 1000);
    });
  });

  group('D8 — مفاتيح عدم التكرار مسمّاة بنوع العملية', () {
    test('تصادم مفتاح بين شراء ومصروف يُرفض', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 1000,
        unitPricePiasters: 1500,
        idempotencyKey: 'shared-key',
      );
      expect(
        () => recordExpense(
          db,
          amountPiasters: 1000,
          description: 'إيجار',
          idempotencyKey: 'shared-key',
        ),
        throwsA(isA<InvalidInputException>()),
      );
      expect(
        () => recordStocktake(
          db,
          itemId: 'tea',
          countedMilli: 1000,
          idempotencyKey: 'shared-key',
        ),
        throwsA(isA<InvalidInputException>()),
      );
      // إعادة المحاولة بنفس المفتاح ونفس النوع تعيد السجل.
      final again = await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 1000,
        unitPricePiasters: 1500,
        idempotencyKey: 'shared-key',
      );
      expect(again.kind, LedgerKind.purchase);
      expect(await ledger.stockForItem(db, 'tea'), 1000);
    });
  });

  group('D9 + D10 + D11 — فيض المال وإشارات القيم دون الوحدة', () {
    test('جمع/طرح Money عند حد 64 بت يُرمى لا يلتفّ', () {
      expect(
        () => const Money(9223372036854775807) + const Money(1),
        throwsArgumentError,
      );
      expect(
        () => const Money(-9223372036854775808) - const Money(1),
        throwsArgumentError,
      );
      expect(
        () => -const Money(-9223372036854775808),
        throwsArgumentError,
      );
      expect(
        (const Money(9223372036854775807) + const Money(0)).piasters,
        9223372036854775807,
      );
    });

    test('lineTotalFor يرفض الكمية أو السعر السالب', () {
      expect(() => Quantity.lineTotalFor(-100, 100), throwsArgumentError);
      expect(() => Quantity.lineTotalFor(100, -100), throwsArgumentError);
      expect(Quantity.lineTotalFor(0, 100), 0);
    });

    test('الإشارة تبقى للقيم السالبة دون الوحدة', () {
      expect(Money.poundsString(-50), '-0.50');
      expect(Money.poundsString(-1050), '-10.50');
      expect(Money.poundsString(50), '0.50');
      expect(const Quantity(-500).format(), '-0.5');
      expect(const Quantity(-1500).format(), '-1.5');
      expect(const Quantity(-1000).format(), '-1');
      expect(const Quantity(500).format(), '0.5');
    });
  });

  group('D12 — «—» للربح تصفّى بإرجاع كامل لبيع مجهول التكلفة', () {
    test('بيع شاي بلا تكلفة ثم إرجاعه كاملًا → الصافي رقم لا «—»', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي', retail: 2000));
      await recordPurchase(db, itemId: 'tea', quantityMilli: 5000);
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'tea', quantityMilli: 1000),
      ]);
      var summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.hasUnknownCost, isTrue);
      expect(summary.netProfitPiasters, isNull);
      await recordReversal.returnSaleLine(db, sale.lines.single.id);
      summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.hasUnknownCost, isFalse);
      expect(summary.revenuePiasters, 0);
      expect(summary.cogsPiasters, 0);
      expect(summary.netProfitPiasters, 0);
    });
  });

  group('D13 — التطبيع يشمل علامات عربية نادرة', () {
    test('المدّة والهمزات وعلامات القرآن تُزال', () {
      expect(normalizeArabic('س\u0653كر'), 'سكر');
      expect(normalizeArabic('ب\u0610سم'), 'بسم');
      expect(normalizeArabic('ق\u0654راءة'), 'قراءه');
      expect(normalizeArabic('ا\u0655'), 'ا');
      expect(normalizeArabic('م\u0617درسة'), 'مدرسه');
    });
  });

  group('D14 — الاستيراد يعيد حساب name_normalized', () {
    test('نسخة فيها name_normalized مخالف → البحث يعمل بعد الاستعادة',
        () async {
      final target = await openMemoryDb();
      addTearDown(target.close);
      final badMap = makeItem(id: 'sugar', name: 'سكر').toMap()
        ..['name_normalized'] = 'xxx';
      final bytes = zipWithJson({
        'version': 1,
        'app': 'dukkani',
        'items': [badMap],
        'ledger_entries': [],
      });
      await BackupUseCase(items, ledger, settings, synonyms)
          .importBackup(target, bytes);
      final stored = (await items.getById(target, 'sugar'))!;
      expect(stored.nameNormalized, 'سكر');
      expect(
        (await items.search(target, 'سكر')).map((i) => i.id),
        contains('sugar'),
      );
    });
  });

  group('D15 — سعر شراء 0 «غير معروف» لا «مجاني»', () {
    test('شراء بسعر 0 لا يخفّض متوسط التكلفة', () async {
      await items.create(
        db,
        makeItem(id: 'sugar', name: 'سكر', cost: 4000),
      );
      await recordPurchase(
        db,
        itemId: 'sugar',
        quantityMilli: 10000,
        unitPricePiasters: 4000,
      );
      final entry = await recordPurchase(
        db,
        itemId: 'sugar',
        quantityMilli: 10000,
        unitPricePiasters: 0,
      );
      expect(entry.unitPricePiasters, isNull);
      expect(entry.lineTotalPiasters, 0);
      expect(
        (await items.getById(db, 'sugar'))!.costPricePiasters,
        4000,
      );
      expect(await ledger.stockForItem(db, 'sugar'), 20000);
    });

    test('إضافة صنف بسعر شراء 0 تبقي التكلفة غير معروفة', () async {
      final item = await AddItemUseCase(items, ledger)(
        db,
        name: 'شاي',
        retailPricePiasters: 2000,
        initialQuantityMilli: 5000,
        purchasePricePiasters: 0,
      );
      expect(item.costPricePiasters, isNull);
    });
  });

  group('D16 — قيود إشارة سطور السجل في المخطط', () {
    Future<void> seedItem() async {
      final now = DateTime.now().toIso8601String();
      await db.insert('items', {
        'id': 'sugar',
        'name': 'سكر',
        'name_normalized': 'سكر',
        'retail_price_piasters': 5000,
        'created_at': now,
        'updated_at': now,
      });
    }

    Map<String, Object?> row({
      required String id,
      required String key,
      required String kind,
      String? itemId,
      int? qty,
      int? price,
      required int total,
    }) {
      return {
        'id': id,
        'idempotency_key': key,
        'item_id': itemId,
        'kind': kind,
        'quantity_milli': qty,
        'unit_price_piasters': price,
        'line_total_piasters': total,
        'created_at': DateTime.now().toIso8601String(),
      };
    }

    test('بيع بكمية موجبة وشراء بكمية سالبة يُرفضان', () async {
      await seedItem();
      expect(
        () => db.insert(
          'ledger_entries',
          row(
            id: 'x1',
            key: 'k1',
            kind: 'sale',
            itemId: 'sugar',
            qty: 1000,
            price: 5000,
            total: 5000,
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        () => db.insert(
          'ledger_entries',
          row(
            id: 'x2',
            key: 'k2',
            kind: 'purchase',
            itemId: 'sugar',
            qty: -1000,
            price: 4000,
            total: 4000,
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('جرد بإجمالي غير صفر ومصروف بصنف يُرفضان', () async {
      await seedItem();
      expect(
        () => db.insert(
          'ledger_entries',
          row(
            id: 'x3',
            key: 'k3',
            kind: 'stocktake',
            itemId: 'sugar',
            qty: 1000,
            total: 5,
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(
        () => db.insert(
          'ledger_entries',
          row(
            id: 'x4',
            key: 'k4',
            kind: 'expense',
            itemId: 'sugar',
            total: -500,
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
    });

    test('سعر وحدة سالب يُرفض، والصحيح يُقبل', () async {
      await seedItem();
      expect(
        () => db.insert(
          'ledger_entries',
          row(
            id: 'x5',
            key: 'k5',
            kind: 'purchase',
            itemId: 'sugar',
            qty: 1000,
            price: -1,
            total: 0,
          ),
        ),
        throwsA(isA<DatabaseException>()),
      );
      // ضوابط: مصروف بلا صنف ولا كمية، وجرد بفرق صفر — يُقبلان.
      await db.insert(
        'ledger_entries',
        row(id: 'x6', key: 'k6', kind: 'expense', total: -500),
      );
      await db.insert(
        'ledger_entries',
        row(
          id: 'x7',
          key: 'k7',
          kind: 'stocktake',
          itemId: 'sugar',
          qty: 0,
          total: 0,
        ),
      );
      expect((await ledger.listAll(db)).length, 2);
    });

    test('الفهرس المكرر idx_ledger_idempotency غير موجود', () async {
      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index'",
      );
      final names = rows.map((r) => r['name'] as String).toSet();
      expect(names, isNot(contains('idx_ledger_idempotency')));
      // والـ UNIQUE ما زال يفرض التفرد — يغطيه اختبار
      // «مفتاح عدم التكرار فريد» في database_schema_test.
      expect(names, contains('sqlite_autoindex_ledger_entries_1'));
    });
  });

  group('D18 — العملة ثابتة SDG', () {
    test('setCurrency يرفض أي عملة غير SDG', () async {
      expect(() => settings.setCurrency(db, 'USD'), throwsArgumentError);
      expect(() => settings.setCurrency(db, ''), throwsArgumentError);
      await settings.setCurrency(db, 'SDG');
      expect(await settings.getCurrency(db), 'SDG');
    });

    test('استيراد نسخة بعملة غير SDG مرفوض كملف فاسد', () async {
      final target = await openMemoryDb();
      addTearDown(target.close);
      final bytes = zipWithJson({
        'version': 1,
        'app': 'dukkani',
        'items': [],
        'ledger_entries': [],
        'settings': {'shop_name': 'دكان', 'currency': 'USD'},
      });
      expect(
        () => BackupUseCase(items, ledger, settings, synonyms)
            .importBackup(target, bytes),
        throwsA(isA<BackupFormatException>()),
      );
      expect(await settings.getCurrency(target), 'SDG');
    });
  });

  group('D19 — إعادة تشغيل الجرد بمعدود مختلف تعيد النتيجة الأصلية', () {
    test('المتوقع يُعاد من المخزون الحالي − الدلتا المخزّنة', () async {
      await stockSugar(quantityMilli: 100000);
      final first = await recordStocktake(
        db,
        itemId: 'sugar',
        countedMilli: 98000,
        idempotencyKey: 'st-1',
      );
      expect(first.expectedMilli, 100000);
      expect(first.deltaMilli, -2000);
      final replay = await recordStocktake(
        db,
        itemId: 'sugar',
        countedMilli: 90000, // معدود مختلف تمامًا.
        idempotencyKey: 'st-1',
      );
      expect(replay.entry.id, first.entry.id);
      expect(replay.expectedMilli, 100000);
      expect(replay.deltaMilli, -2000);
      expect(await ledger.stockForItem(db, 'sugar'), 98000);
    });
  });

  group('D20 — اتجاه البحث الأمامي للمرادفات', () {
    test('«شاي» يجد صنفًا اسمه «شاهي»', () async {
      await items.create(db, makeItem(id: 'shahi', name: 'شاهي'));
      await synonyms.add(db, word: 'شاي', synonym: 'شاهي');
      final results = await items.search(db, 'شاي');
      expect(results.map((i) => i.id), contains('shahi'));
    });
  });

  group('D22 — مساواة الصنف تشمل التكلفة', () {
    test('صنفان بنفس المعرّف والاسم والسعر وتكلفة مختلفة غير متساويين',
        () {
      final a = makeItem(id: 'x', name: 'سكر', retail: 5000, cost: 4000);
      final b = makeItem(id: 'x', name: 'سكر', retail: 5000, cost: 4500);
      final c = makeItem(id: 'x', name: 'سكر', retail: 5000, cost: 4000);
      expect(a, isNot(b));
      expect(a, c);
      expect(a.hashCode, c.hashCode);
    });
  });

  group('عقد 1 — recentSaleGroups', () {
    test('سطران لنفس الصنف بسعرين + مرتجع جزئي: المرتجع والمتبقي لكل سطر',
        () async {
      await stockSugar();
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 5000),
        const SaleLineInput(
          itemId: 'sugar',
          quantityMilli: 5000,
          saleType: SaleType.wholesale,
        ),
      ]);
      final retailLine = sale.lines.firstWhere(
        (e) => e.saleType == SaleType.retail,
      );
      await recordReversal.returnSaleLine(
        db,
        retailLine.id,
        quantityMilli: 2000,
      );

      final groups = await ledger.recentSaleGroups(db);
      expect(groups.length, 1);
      final group = groups.single;
      expect(group.saleGroupId, sale.saleGroupId);
      expect(group.lines.length, 2);
      expect(group.totalPiasters, 47500);
      expect(group.returnedTotalPiasters, 10000);
      expect(group.netTotalPiasters, 37500);
      expect(group.fullyReversed, isFalse);

      final retail = group.lines.firstWhere(
        (l) => l.saleType == SaleType.retail,
      );
      expect(retail.lineId, retailLine.id);
      expect(retail.itemId, 'sugar');
      expect(retail.itemName, 'سكر');
      expect(retail.quantityMilli, 5000);
      expect(retail.returnedMilli, 2000);
      expect(retail.remainingMilli, 3000);
      expect(retail.unitPricePiasters, 5000);
      expect(retail.lineTotalPiasters, 25000);

      final wholesale = group.lines.firstWhere(
        (l) => l.saleType == SaleType.wholesale,
      );
      expect(wholesale.returnedMilli, 0);
      expect(wholesale.remainingMilli, 5000);

      // بعد إلغاء المتبقي: المجموعة ملغاة بالكامل.
      await recordReversal.cancelSale(db, sale.saleGroupId);
      final after = (await ledger.recentSaleGroups(db)).single;
      expect(after.fullyReversed, isTrue);
      expect(after.returnedTotalPiasters, 47500);
      expect(after.netTotalPiasters, 0);
    });
  });

  group('عقد 2 — recordBatch للجرد', () {
    Future<void> stockTwoItems() async {
      await items.create(
        db,
        makeItem(id: 'sugar', name: 'سكر', retail: 5000, unit: 'شوال'),
      );
      await recordPurchase(
        db,
        itemId: 'sugar',
        quantityMilli: 100000,
        unitPricePiasters: 4000,
      );
      await items.create(
        db,
        makeItem(id: 'rice', name: 'رز', retail: 2000, unit: 'كيلو'),
      );
      await recordPurchase(
        db,
        itemId: 'rice',
        quantityMilli: 50000,
        unitPricePiasters: 800,
      );
    }

    test('دفعة صنفين تُحفظ كلها', () async {
      await stockTwoItems();
      final results = await recordStocktake.recordBatch(
        db,
        counts: {'sugar': 98000, 'rice': 50000},
        idempotencyKey: 'batch-1',
      );
      expect(results.length, 2);
      expect(results[0].expectedMilli, 100000);
      expect(results[0].deltaMilli, -2000);
      expect(results[1].isMatch, isTrue);
      expect(await ledger.stockForItem(db, 'sugar'), 98000);
      expect(await ledger.stockForItem(db, 'rice'), 50000);
      expect(
        (await ledger.listAll(db))
            .where((e) => e.kind == LedgerKind.stocktake)
            .length,
        2,
      );
    });

    test('صنف فاشل يتراجع عن الدفعة كلها بلا حفظ جزئي', () async {
      await stockTwoItems();
      expect(
        () => recordStocktake.recordBatch(
          db,
          counts: {'sugar': 90000, 'ghost': 1000},
          idempotencyKey: 'batch-2',
        ),
        throwsA(isA<NotFoundException>()),
      );
      expect(await ledger.stockForItem(db, 'sugar'), 100000);
      expect(
        (await ledger.listAll(db))
            .where((e) => e.kind == LedgerKind.stocktake),
        isEmpty,
      );
    });

    test('إعادة التشغيل تعيد النتائج المخزّنة', () async {
      await stockTwoItems();
      final first = await recordStocktake.recordBatch(
        db,
        counts: {'sugar': 98000, 'rice': 50000},
        idempotencyKey: 'batch-3',
      );
      final replay = await recordStocktake.recordBatch(
        db,
        counts: {'sugar': 1, 'rice': 2}, // معدود مختلف تمامًا.
        idempotencyKey: 'batch-3',
      );
      expect(replay.length, 2);
      expect(replay[0].entry.id, first[0].entry.id);
      expect(replay[0].expectedMilli, 100000);
      expect(replay[0].deltaMilli, -2000);
      expect(replay[1].isMatch, isTrue);
      expect(await ledger.stockForItem(db, 'sugar'), 98000);
      expect(
        (await ledger.listAll(db))
            .where((e) => e.kind == LedgerKind.stocktake)
            .length,
        2,
      );
    });
  });
}
