import 'package:dukkani/core/errors.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/entities/item.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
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

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Database db;
  final items = SqfliteItemRepository();
  final ledger = SqfliteLedgerRepository();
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

  /// سكر: 100 شوال، قطاعي 50 جنيهًا، جملة 45، تكلفة 40.
  Future<void> stockSugar({int quantityMilli = 100000}) async {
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

  group('المثال المثبت: 100 − 20 − 10 = 70', () {
    test('جملة وقطاعي يخصمان من نفس الرصيد', () async {
      await stockSugar();
      expect(await ledger.stockForItem(db, 'sugar'), 100000);

      final retail = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 20000),
      ]);
      expect(retail.totalPiasters, 100000); // 20 × 5000
      expect(await ledger.stockForItem(db, 'sugar'), 80000);

      final wholesale = await recordSale(db, [
        const SaleLineInput(
          itemId: 'sugar',
          quantityMilli: 10000,
          saleType: SaleType.wholesale,
        ),
      ]);
      expect(wholesale.totalPiasters, 45000); // 10 × 4500
      expect(await ledger.stockForItem(db, 'sugar'), 70000);

      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 145000);
      expect(summary.retailRevenuePiasters, 100000);
      expect(summary.wholesaleRevenuePiasters, 45000);
      expect(summary.cogsPiasters, 120000); // 30 × 4000
      expect(summary.expensesPiasters, 0);
      expect(summary.netProfitPiasters, 25000);
      expect(summary.hasUnknownCost, isFalse);
    });

    test('سلة متعددة الأصناف في مجموعة واحدة', () async {
      await stockSugar();
      await items.create(db, makeItem(id: 'tea', name: 'شاي', retail: 2000));
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 5000,
        unitPricePiasters: 1500,
      );
      final result = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 1000),
        const SaleLineInput(itemId: 'tea', quantityMilli: 2000),
      ]);
      expect(result.lines.length, 2);
      expect(result.totalPiasters, 5000 + 4000);
      expect(
        result.lines.map((e) => e.saleGroupId).toSet(),
        {result.saleGroupId},
      );
      expect(await ledger.stockForItem(db, 'sugar'), 99000);
      expect(await ledger.stockForItem(db, 'tea'), 3000);
    });
  });

  group('قواعد المال والكميات', () {
    test('تقريب إجمالي السطر: 1.5 كجم × 333 = 500 قرش', () async {
      await items.create(
        db,
        makeItem(id: 'rice', name: 'أرز', retail: 333, unit: 'كجم'),
      );
      await recordPurchase(
        db,
        itemId: 'rice',
        quantityMilli: 10000,
        unitPricePiasters: 300,
      );
      final result = await recordSale(db, [
        const SaleLineInput(itemId: 'rice', quantityMilli: 1500),
      ]);
      expect(result.lines.single.lineTotalPiasters, 500);
    });

    test('سعر الجملة الافتراضي هو القطاعي إن لم يُحدَّد', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي', retail: 2000));
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 5000,
        unitPricePiasters: 1500,
      );
      final result = await recordSale(db, [
        const SaleLineInput(
          itemId: 'tea',
          quantityMilli: 1000,
          saleType: SaleType.wholesale,
        ),
      ]);
      expect(result.totalPiasters, 2000);
    });

    test('حد الجملة الأدنى: أقل منه يُرفض', () async {
      await items.create(
        db,
        makeItem(
          id: 'tea',
          name: 'شاي',
          retail: 2000,
          wholesale: 1800,
          minWholesaleQty: 12000,
        ),
      );
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 50000,
        unitPricePiasters: 1500,
      );
      expect(
        () => recordSale(db, [
          const SaleLineInput(
            itemId: 'tea',
            quantityMilli: 10000,
            saleType: SaleType.wholesale,
          ),
        ]),
        throwsA(isA<InvalidInputException>()),
      );
      final ok = await recordSale(db, [
        const SaleLineInput(
          itemId: 'tea',
          quantityMilli: 12000,
          saleType: SaleType.wholesale,
        ),
      ]);
      expect(ok.totalPiasters, 12 * 1800);
    });
  });

  group('متوسط التكلفة', () {
    test('شراء بسعر جديد يحدّث المتوسط', () async {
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
      await recordPurchase(
        db,
        itemId: 'sugar',
        quantityMilli: 10000,
        unitPricePiasters: 5000,
      );
      expect(
        (await items.getById(db, 'sugar'))!.costPricePiasters,
        4500,
      );
    });

    test('بلا تكلفة قديمة أو مخزون صفر: التكلفة = سعر الشراء', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 5000,
        unitPricePiasters: 3000,
      );
      expect(
        (await items.getById(db, 'tea'))!.costPricePiasters,
        3000,
      );
    });

    test('لقطات التكلفة القديمة لا تتغير بعد تغيّر التكلفة', () async {
      await stockSugar(quantityMilli: 10000);
      final first = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 1000),
      ]);
      expect(first.lines.single.costPricePiasters, 4000);
      await recordPurchase(
        db,
        itemId: 'sugar',
        quantityMilli: 9000,
        unitPricePiasters: 5000,
      );
      // المتوسط بعد البيع: المخزون 9000 بتكلفة 4000 + 9000 بسعر 5000.
      expect(
        (await items.getById(db, 'sugar'))!.costPricePiasters,
        4500,
      );
      final entries = await ledger.entriesForItem(db, 'sugar');
      final oldSale = entries.firstWhere(
        (e) => e.kind == LedgerKind.sale,
      );
      expect(oldSale.costPricePiasters, 4000);
    });
  });

  group('لا رصيد سالب', () {
    test('بيع أكبر من المخزون يُرفض ولا يُسجَّل شيء', () async {
      await stockSugar(quantityMilli: 5000);
      expect(
        () => recordSale(db, [
          const SaleLineInput(itemId: 'sugar', quantityMilli: 6000),
        ]),
        throwsA(
          isA<InsufficientStockException>().having(
            (e) => e.currentStockMilli,
            'currentStockMilli',
            5000,
          ),
        ),
      );
      expect(await ledger.stockForItem(db, 'sugar'), 5000);
      expect(await ledger.entriesForItem(db, 'sugar'), hasLength(1));
    });

    test('بيع صنف غير موجود أو غير نشط يُرفض', () async {
      expect(
        () => recordSale(db, [
          const SaleLineInput(itemId: 'ghost', quantityMilli: 1000),
        ]),
        throwsA(isA<NotFoundException>()),
      );
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await items.deactivate(db, 'tea');
      expect(
        () => recordSale(db, [
          const SaleLineInput(itemId: 'tea', quantityMilli: 1000),
        ]),
        throwsA(isA<InvalidInputException>()),
      );
    });
  });

  group('عدم التكرار', () {
    test('نفس مفتاح البيع مرتين = بيع واحد', () async {
      await stockSugar();
      final first = await recordSale(
        db,
        [const SaleLineInput(itemId: 'sugar', quantityMilli: 1000)],
        idempotencyKey: 'sale-1',
      );
      final second = await recordSale(
        db,
        [const SaleLineInput(itemId: 'sugar', quantityMilli: 1000)],
        idempotencyKey: 'sale-1',
      );
      expect(second.saleGroupId, first.saleGroupId);
      expect(second.lines.length, 1);
      expect(await ledger.stockForItem(db, 'sugar'), 99000);
      final all = await ledger.entriesByGroup(db, 'sale-1');
      expect(all.length, 1);
    });

    test('نفس مفتاح الشراء والمصروف مرتين = سجل واحد', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 5000,
        unitPricePiasters: 1500,
        idempotencyKey: 'buy-1',
      );
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 5000,
        unitPricePiasters: 1500,
        idempotencyKey: 'buy-1',
      );
      expect(await ledger.stockForItem(db, 'tea'), 5000);
      await recordExpense(
        db,
        amountPiasters: 2000,
        description: 'إيجار',
        idempotencyKey: 'exp-1',
      );
      await recordExpense(
        db,
        amountPiasters: 2000,
        description: 'إيجار',
        idempotencyKey: 'exp-1',
      );
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.expensesPiasters, 2000);
    });
  });

  group('المصروفات وصافي الربح', () {
    test('المصروف يخفض الصافي والشراء لا يُحسب مصروفًا', () async {
      await stockSugar();
      await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 10000),
      ]);
      await recordExpense(db, amountPiasters: 2000, description: 'إيجار');
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 50000);
      expect(summary.cogsPiasters, 40000);
      expect(summary.expensesPiasters, 2000);
      expect(summary.netProfitPiasters, 8000);
    });

    test('مصروف بمبلغ صفر أو وصف فارغ يُرفض', () async {
      expect(
        () => recordExpense(db, amountPiasters: 0, description: 'إيجار'),
        throwsA(isA<InvalidInputException>()),
      );
      expect(
        () => recordExpense(db, amountPiasters: 100, description: '   '),
        throwsA(isA<InvalidInputException>()),
      );
    });
  });

  group('الجرد', () {
    test('عجز وزيادة ومطابق', () async {
      await stockSugar(quantityMilli: 70000);
      final shortage = await recordStocktake(
        db,
        itemId: 'sugar',
        countedMilli: 68000,
      );
      expect(shortage.deltaMilli, -2000);
      expect(shortage.isShortage, isTrue);
      expect(await ledger.stockForItem(db, 'sugar'), 68000);

      final surplus = await recordStocktake(
        db,
        itemId: 'sugar',
        countedMilli: 75000,
      );
      expect(surplus.deltaMilli, 7000);
      expect(surplus.isSurplus, isTrue);
      expect(await ledger.stockForItem(db, 'sugar'), 75000);

      final match = await recordStocktake(
        db,
        itemId: 'sugar',
        countedMilli: 75000,
      );
      expect(match.deltaMilli, 0);
      expect(match.isMatch, isTrue);
      expect(await ledger.stockForItem(db, 'sugar'), 75000);
      // الجرد المطابق يُسجَّل أيضًا (تاريخ العدّ).
      expect(
        (await ledger.entriesForItem(db, 'sugar'))
            .where((e) => e.kind == LedgerKind.stocktake)
            .length,
        3,
      );
    });
  });

  group('المرتجع والإلغاء', () {
    test('مرتجع جزئي ثم كامل: الإيراد والتكلفة يصفّيان صفرًا', () async {
      await stockSugar(quantityMilli: 10000);
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 5000),
      ]);
      final line = sale.lines.single;
      expect(await ledger.stockForItem(db, 'sugar'), 5000);

      await recordReversal.returnSaleLine(db, line.id, quantityMilli: 2000);
      expect(await ledger.stockForItem(db, 'sugar'), 7000);
      var summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 15000);
      expect(summary.cogsPiasters, 12000);
      expect(summary.netProfitPiasters, 3000);

      await recordReversal.returnSaleLine(db, line.id);
      expect(await ledger.stockForItem(db, 'sugar'), 10000);
      summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 0);
      expect(summary.cogsPiasters, 0);
      expect(summary.netProfitPiasters, 0);
    });

    test('إرجاع أكثر مما بيع يُرفض', () async {
      await stockSugar(quantityMilli: 10000);
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 5000),
      ]);
      final line = sale.lines.single;
      await recordReversal.returnSaleLine(db, line.id, quantityMilli: 4000);
      expect(
        () => recordReversal.returnSaleLine(
          db,
          line.id,
          quantityMilli: 2000,
        ),
        throwsA(isA<InvalidInputException>()),
      );
      expect(await ledger.stockForItem(db, 'sugar'), 9000);
    });

    test('إلغاء مجموعة كاملة يعيد كل شيء، والثانية لا تُضاعف', () async {
      await stockSugar(quantityMilli: 10000);
      await items.create(db, makeItem(id: 'tea', name: 'شاي', retail: 2000));
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 5000,
        unitPricePiasters: 1500,
      );
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 2000),
        const SaleLineInput(itemId: 'tea', quantityMilli: 1000),
      ]);
      expect(await ledger.stockForItem(db, 'sugar'), 8000);
      final cancelled = await recordReversal.cancelSale(db, sale.saleGroupId);
      expect(cancelled.length, 2);
      expect(await ledger.stockForItem(db, 'sugar'), 10000);
      expect(await ledger.stockForItem(db, 'tea'), 5000);
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 0);
      expect(summary.cogsPiasters, 0);

      final again = await recordReversal.cancelSale(db, sale.saleGroupId);
      expect(again.length, 2);
      expect(await ledger.stockForItem(db, 'sugar'), 10000);
    });

    test('إلغاء بعد مرتجع جزئي يلغي المتبقي فقط', () async {
      await stockSugar(quantityMilli: 10000);
      final sale = await recordSale(db, [
        const SaleLineInput(itemId: 'sugar', quantityMilli: 5000),
      ]);
      await recordReversal.returnSaleLine(
        db,
        sale.lines.single.id,
        quantityMilli: 2000,
      );
      final cancelled = await recordReversal.cancelSale(db, sale.saleGroupId);
      expect(cancelled.length, 1);
      expect(cancelled.single.quantityMilli, 3000);
      expect(await ledger.stockForItem(db, 'sugar'), 10000);
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 0);
    });
  });

  group('ملخص اليوم', () {
    test('تكلفة غير معروفة: الربح «—» والإيراد صحيح', () async {
      await items.create(db, makeItem(id: 'tea', name: 'شاي', retail: 2000));
      // رصيد افتتاحي بلا سعر شراء معروف.
      await recordPurchase(db, itemId: 'tea', quantityMilli: 5000);
      expect(
        (await items.getById(db, 'tea'))!.costPricePiasters,
        isNull,
      );
      await recordSale(db, [
        const SaleLineInput(itemId: 'tea', quantityMilli: 1000),
      ]);
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.revenuePiasters, 2000);
      expect(summary.hasUnknownCost, isTrue);
      expect(summary.cogsPiasters, isNull);
      expect(summary.netProfitPiasters, isNull);
    });

    test('عدد الأصناف والناقص وأحدث الحركات', () async {
      await stockSugar(quantityMilli: 3000); // ناقص (حد التنبيه 5000)
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await recordPurchase(
        db,
        itemId: 'tea',
        quantityMilli: 10000,
        unitPricePiasters: 1500,
      );
      await recordExpense(db, amountPiasters: 1000, description: 'مواصلات');
      final summary = await ledger.daySummary(db, DateTime.now());
      expect(summary.itemCount, 2);
      expect(summary.lowStockCount, 1);

      final recent = await ledger.recentEntries(db, limit: 10);
      expect(recent.length, 3);
      expect(recent.first.$1.kind, LedgerKind.expense);
      expect(recent.first.$2, isNull); // المصروف بلا صنف
      expect(recent.last.$2, 'سكر');
    });
  });

  group('لا بيع آجل — قرار نهائي', () {
    test('طرق الدفع كاش وتحويل فقط، بلا «آجل»', () {
      expect(PaymentMethod.values, [PaymentMethod.cash, PaymentMethod.transfer]);
    });
  });
}
