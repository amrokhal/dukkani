import 'package:dukkani/core/ids.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/data/repositories/settings_repository_impl.dart';
import 'package:dukkani/data/repositories/synonym_repository_impl.dart';
import 'package:dukkani/domain/entities/item.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
import 'package:dukkani/domain/usecases/record_purchase_usecase.dart';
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
}) {
  final now = DateTime.now().toIso8601String();
  return Item.create(
    id: id,
    name: name,
    retailPricePiasters: retail,
    wholesalePricePiasters: wholesale,
    costPricePiasters: cost,
    alertThresholdMilli: threshold,
    createdAt: now,
  );
}

LedgerEntry purchaseEntry({
  required String itemId,
  required int quantityMilli,
  int? unitPrice,
}) {
  return LedgerEntry(
    id: newId(),
    idempotencyKey: newId(),
    itemId: itemId,
    kind: LedgerKind.purchase,
    quantityMilli: quantityMilli,
    unitPricePiasters: unitPrice,
    lineTotalPiasters: 0,
    createdAt: DateTime.now().toIso8601String(),
  );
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

  setUp(() async {
    db = await openMemoryDb();
  });

  tearDown(() async {
    await db.close();
  });

  group('ItemRepository', () {
    test('إنشاء واسترجاع وقائمة', () async {
      await items.create(db, makeItem(id: 'sugar', name: 'سكر'));
      final got = await items.getById(db, 'sugar');
      expect(got, isNotNull);
      expect(got!.name, 'سكر');
      expect(got.nameNormalized, 'سكر');
      expect(got.unit, 'حبة');
      expect(await items.getById(db, 'missing'), isNull);
      expect((await items.list(db)).length, 1);
    });

    test('تحديث السعر وحذف ناعم', () async {
      await items.create(db, makeItem(id: 'sugar', name: 'سكر'));
      final updated = (await items.getById(db, 'sugar'))!
          .copyWith(retailPricePiasters: 6000);
      await items.update(db, updated);
      expect(
        (await items.getById(db, 'sugar'))!.retailPricePiasters,
        6000,
      );
      await items.deactivate(db, 'sugar');
      expect((await items.list(db)).isEmpty, isTrue);
      expect((await items.list(db, includeInactive: true)).length, 1);
    });

    test('المخزون يُحسب من السجل لا من عمود مخزَّن', () async {
      await items.create(db, makeItem(id: 'sugar', name: 'سكر'));
      expect(await items.stockForItem(db, 'sugar'), 0);
      await ledger.insert(
        db,
        purchaseEntry(itemId: 'sugar', quantityMilli: 10000),
      );
      await ledger.insert(
        db,
        purchaseEntry(itemId: 'sugar', quantityMilli: 5000),
      );
      expect(await items.stockForItem(db, 'sugar'), 15000);
      final stocks = await items.allStocks(db);
      expect(stocks, {'sugar': 15000});
    });

    test('الأصناف الناقصة: المخزون ≤ حد التنبيه', () async {
      await items.create(
        db,
        makeItem(id: 'low', name: 'شاي', threshold: 5000),
      );
      await items.create(
        db,
        makeItem(id: 'ok', name: 'سكر', threshold: 5000),
      );
      await items.create(
        db,
        makeItem(id: 'zero', name: 'أرز', threshold: 5000),
      );
      await ledger.insert(
        db,
        purchaseEntry(itemId: 'low', quantityMilli: 3000),
      );
      await ledger.insert(
        db,
        purchaseEntry(itemId: 'ok', quantityMilli: 6000),
      );
      final low = await items.lowStockItems(db);
      expect(low.map((e) => e.$1.id).toSet(), {'low', 'zero'});
      expect(low.firstWhere((e) => e.$1.id == 'low').$2, 3000);
      expect(low.firstWhere((e) => e.$1.id == 'zero').$2, 0);
    });
  });

  group('البحث العربي', () {
    setUp(() async {
      await items.create(db, makeItem(id: 'sugar', name: 'سكر'));
      await items.create(db, makeItem(id: 'sugar-white', name: 'سكر أبيض'));
      await items.create(db, makeItem(id: 'tea', name: 'شاي'));
      await items.create(db, makeItem(id: 'rice', name: 'أرز بسمتي'));
    });

    test('المطابقة التامة أولًا ثم البادئة', () async {
      final results = await items.search(db, 'سكر');
      expect(results.map((i) => i.id).toList(), [
        'sugar',
        'sugar-white',
      ]);
    });

    test('التشكيل والهمزات لا تمنع المطابقة', () async {
      expect(
        (await items.search(db, 'سُكَّر')).map((i) => i.id),
        contains('sugar'),
      );
      expect(
        (await items.search(db, 'أرز')).map((i) => i.id),
        contains('rice'),
      );
    });

    test('المرادفات: البحث بـ «شاهي» يجد «شاي»', () async {
      await synonyms.add(db, word: 'شاي', synonym: 'شاهي');
      final results = await items.search(db, 'شاهي');
      expect(results.map((i) => i.id), contains('tea'));
    });

    test('البحث الفارغ و% لا يطابقان كل شيء', () async {
      expect(await items.search(db, ''), isEmpty);
      expect(await items.search(db, '%'), isEmpty);
      expect(await items.search(db, 'zzz'), isEmpty);
    });
  });

  group('SettingsRepository', () {
    test('العملة الافتراضية SDG واسم الدكان يُحفظ ويُسترجع', () async {
      expect(await settings.getCurrency(db), 'SDG');
      expect(await settings.getShopName(db), '');
      await settings.setShopName(db, 'دكان الحاج أحمد');
      expect(await settings.getShopName(db), 'دكان الحاج أحمد');
      await settings.setShopName(db, '  دكان النور  ');
      expect(await settings.getShopName(db), 'دكان النور');
    });
  });

  group('SynonymRepository', () {
    test('إضافة واسترجاع في الاتجاهين، والتكرار يُتجاهل', () async {
      await synonyms.add(db, word: 'شاي', synonym: 'شاهي');
      await synonyms.add(db, word: 'شاي', synonym: 'شاهي');
      expect(await synonyms.synonymsFor(db, 'شاي'), ['شاهي']);
      expect(await synonyms.wordsHavingSynonym(db, 'شاهي'), ['شاي']);
      expect(await synonyms.synonymsFor(db, 'شاهي'), isEmpty);
      await synonyms.add(db, word: 'شاي', synonym: 'شاي');
      expect(await synonyms.synonymsFor(db, 'شاي'), ['شاهي']);
    });
  });

  group('متوسط التكلفة عبر RecordPurchaseUseCase', () {
    test('الشراء بسعر جديد يحدّث متوسط التكلفة', () async {
      final purchase = RecordPurchaseUseCase(items, ledger);
      await items.create(
        db,
        makeItem(id: 'sugar', name: 'سكر', cost: 4000),
      );
      await purchase(
        db,
        itemId: 'sugar',
        quantityMilli: 10000,
        unitPricePiasters: 4000,
      );
      await purchase(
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
  });
}
