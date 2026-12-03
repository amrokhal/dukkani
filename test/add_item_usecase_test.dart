import 'package:dukkani/core/errors.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Database db;
  late AddItemUseCase addItem;
  late SqfliteItemRepository items;
  late SqfliteLedgerRepository ledger;

  setUp(() async {
    db = await openMemoryDb();
    items = SqfliteItemRepository();
    ledger = SqfliteLedgerRepository();
    addItem = AddItemUseCase(items, ledger);
  });

  tearDown(() async {
    await db.close();
  });

  test('إضافة صنف بـ3 خانات فقط: افتراضيات ذكية ورصيد افتتاحي', () async {
    final item = await addItem.call(
      db,
      name: 'سكر',
      retailPricePiasters: 3000,
      initialQuantityMilli: 100000,
    );

    expect(item.name, 'سكر');
    expect(item.nameNormalized, 'سكر');
    expect(item.unit, 'حبة');
    expect(item.retailPricePiasters, 3000);
    expect(item.wholesalePricePiasters, isNull);
    expect(item.costPricePiasters, isNull);
    expect(item.alertThresholdMilli, 5000);
    expect(item.minWholesaleQtyMilli, isNull);

    // الرصيد الافتتاحي في السجل — لا عمود رصيد مخزَّن.
    expect(await ledger.stockForItem(db, item.id), 100000);
    expect((await items.list(db)).length, 1);
  });

  test('سعر الشراء الافتتاحي يصبح التكلفة، والوحدة والجملة كما أُدخلا',
      () async {
    final item = await addItem.call(
      db,
      name: 'سكر',
      unit: 'شوال',
      retailPricePiasters: 3000,
      wholesalePricePiasters: 2500,
      initialQuantityMilli: 100000,
      purchasePricePiasters: 2000,
      alertThresholdMilli: 10000,
      minWholesaleQtyMilli: 12000,
    );

    expect(item.unit, 'شوال');
    expect(item.wholesalePricePiasters, 2500);
    expect(item.costPricePiasters, 2000);
    expect(item.alertThresholdMilli, 10000);
    expect(item.minWholesaleQtyMilli, 12000);
    expect(await ledger.stockForItem(db, item.id), 100000);
  });

  test('بلا سعر شراء: الرصيد يدخل بلا تكلفة والربح يبقى «—»', () async {
    final item = await addItem.call(
      db,
      name: 'سكر',
      retailPricePiasters: 3000,
      initialQuantityMilli: 50000,
    );
    expect(item.costPricePiasters, isNull);
    final entries = await ledger.entriesForItem(db, item.id);
    expect(entries.length, 1);
    expect(entries.first.unitPricePiasters, isNull);
    expect(entries.first.lineTotalPiasters, 0);
  });

  test('الإدخال غير الصالح يُرفض ولا يُسجَّل شيء', () async {
    await expectLater(
      addItem.call(db, name: '  ', retailPricePiasters: 3000,
          initialQuantityMilli: 1000),
      throwsA(isA<InvalidInputException>()),
    );
    await expectLater(
      addItem.call(db, name: 'سكر', retailPricePiasters: 0,
          initialQuantityMilli: 1000),
      throwsA(isA<InvalidInputException>()),
    );
    await expectLater(
      addItem.call(db, name: 'سكر', retailPricePiasters: 3000,
          initialQuantityMilli: 0),
      throwsA(isA<InvalidInputException>()),
    );
    await expectLater(
      addItem.call(db, name: 'سكر', retailPricePiasters: 3000,
          initialQuantityMilli: 1000, wholesalePricePiasters: 0),
      throwsA(isA<InvalidInputException>()),
    );
    expect(await items.list(db), isEmpty);
    expect(await ledger.allStocks(db), isEmpty);
  });
}
