import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dukkani/data/repositories/item_repository_impl.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/data/repositories/settings_repository_impl.dart';
import 'package:dukkani/data/repositories/synonym_repository_impl.dart';
import 'package:dukkani/domain/entities/ledger_entry.dart';
import 'package:dukkani/domain/usecases/add_item_usecase.dart';
import 'package:dukkani/domain/usecases/backup_usecase.dart';
import 'package:dukkani/domain/usecases/record_expense_usecase.dart';
import 'package:dukkani/domain/usecases/record_sale_usecase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  final items = SqfliteItemRepository();
  final ledger = SqfliteLedgerRepository();
  final settings = SqfliteSettingsRepository();
  final synonyms = SqfliteSynonymRepository();

  BackupUseCase backup() => BackupUseCase(items, ledger, settings, synonyms);

  /// قاعدة في الذاكرة تُغلق في نهاية الاختبار.
  Future<Database> freshDb() async {
    final db = await openMemoryDb();
    addTearDown(db.close);
    return db;
  }

  /// يوم كامل مزروع: سكر (تكلفة 10، قطاعي 30، جملة 25) رصيد 100،
  /// بيع 20 قطاعي + 10 جملة، مصروف إيجار 500، اسم دكان، ومرادف.
  Future<void> seedFullDay(Database db) async {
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
    await settings.setShopName(db, 'دكان الحاج');
    await synonyms.add(db, word: 'شاي', synonym: 'شاهي');
  }

  /// يبني ملف ZIP يحوي `backup.json` بالمحتوى المعطى.
  Uint8List zipWithJson(Object? json) {
    final text = json is String ? json : jsonEncode(json);
    final textBytes = utf8.encode(text);
    final archive = Archive()
      ..addFile(ArchiveFile('backup.json', textBytes.length, textBytes));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  test('التصدير ينتج ZIP فيه backup.json بالترويسة والجداول الأربعة',
      () async {
    final db = await freshDb();
    await seedFullDay(db);

    final bytes = await backup().exportBackup(db);
    final archive = ZipDecoder().decodeBytes(bytes);
    final file = archive.findFile('backup.json');
    expect(file, isNotNull);
    final data =
        jsonDecode(utf8.decode(file!.content as List<int>))
            as Map<String, Object?>;
    expect(data['app'], 'dukkani');
    expect(data['version'], 1);
    expect(data['created_at'], isA<String>());
    expect((data['items'] as List).length, 1);
    // الاستلام + سطرا البيع + المصروف = 4 سطور.
    expect((data['ledger_entries'] as List).length, 4);
    expect(
      (data['settings'] as Map)['shop_name'],
      'دكان الحاج',
    );
    expect((data['synonyms'] as List).length, 1);
  });

  test('الرحلة الكاملة: تصدير ثم استعادة في قاعدة جديدة — كل العدّادات متطابقة',
      () async {
    // المصدر يُفتح بلا tearDown لأنه يُغلق يدويًا قبل فتح الهدف.
    final source = await openMemoryDb();
    await seedFullDay(source);
    final bytes = await backup().exportBackup(source);
    final beforeItems = await items.list(source);
    final beforeEntries = await ledger.listAll(source);
    final beforeStock = await ledger.stockForItem(
      source,
      beforeItems.first.id,
    );
    // sqflite يخزّن القواعد المفتوحة بالمسار — إغلاق المصدر
    // قبل فتح الهدف ضروري وإلا عاد نفس مثيل `:memory:`.
    await source.close();

    final target = await freshDb();
    final result = await backup().importBackup(target, bytes);

    expect(result.itemsImported, 1);
    expect(result.entriesImported, 4);
    expect(result.entriesSkipped, 0);
    expect(result.settingsRestored, true);
    final afterItems = await items.list(target);
    expect(afterItems.length, beforeItems.length);
    expect(afterItems.first.name, 'سكر');
    expect((await ledger.listAll(target)).length, beforeEntries.length);
    expect(
      await ledger.stockForItem(target, afterItems.first.id),
      beforeStock,
    );
    expect(beforeStock, 70000); // 100 − 20 − 10 = 70 شوال.
    expect(await settings.getShopName(target), 'دكان الحاج');
    expect(await settings.getCurrency(target), 'SDG');
    expect(await synonyms.synonymsFor(target, 'شاي'), ['شاهي']);
    // ملخص اليوم بعد الاستعادة يساوي ملخص المصدر.
    final summary = await ledger.daySummary(target, DateTime.now());
    expect(summary.revenuePiasters, 85000);
    expect(summary.expensesPiasters, 50000);
    expect(summary.netProfitPiasters, 5000);
  });

  test('الاستعادة الثانية لنفس الملف لا تكرر السجل — دمج لا نسخ', () async {
    final source = await openMemoryDb();
    await seedFullDay(source);
    final bytes = await backup().exportBackup(source);
    await source.close();

    final target = await freshDb();
    final first = await backup().importBackup(target, bytes);
    expect(first.entriesImported, 4);
    final second = await backup().importBackup(target, bytes);
    expect(second.entriesImported, 0);
    expect(second.entriesSkipped, 4);
    expect((await ledger.listAll(target)).length, 4);
    expect((await items.list(target)).length, 1);
  });

  test('استعادة فوق قاعدة فيها الصنف باسم قديم تحدّث الاسم بلا تكرار',
      () async {
    // المصدر يُفتح بلا tearDown لأنه يُغلق يدويًا قبل فتح الهدف.
    final source = await openMemoryDb();
    await seedFullDay(source);
    final bytes = await backup().exportBackup(source);
    await source.close();

    // الهدف استعاد النسخة نفسها أولًا (نفس المعرّفات)،
    // ثم غُيّر اسم الصنف فيها — الاستعادة الثانية يجب أن
    // تعيد الاسم الأصلي بلا صنف مكرر.
    final target = await freshDb();
    await backup().importBackup(target, bytes);
    final targetItem = (await items.list(target)).first;
    await items.update(
      target,
      targetItem.copyWith(name: 'سكر قديم'),
    );
    expect((await items.list(target)).first.name, 'سكر قديم');

    final result = await backup().importBackup(target, bytes);
    expect(result.itemsImported, 1);
    expect((await items.list(target)).length, 1);
    expect((await items.list(target)).first.name, 'سكر');
  });

  test('بايتات عشوائية ليست ZIP — خطأ صيغة', () async {
    final target = await freshDb();
    expect(
      () => backup().importBackup(
        target,
        Uint8List.fromList([1, 2, 3, 4, 5]),
      ),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.kind,
          'kind',
          BackupFormatKind.notArchive,
        ),
      ),
    );
  });

  test('ZIP بلا backup.json — خطأ صيغة', () async {
    final target = await freshDb();
    final archive = Archive()
      ..addFile(ArchiveFile('other.txt', 3, [1, 2, 3]));
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
    expect(
      () => backup().importBackup(target, bytes),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.kind,
          'kind',
          BackupFormatKind.notBackupFile,
        ),
      ),
    );
  });

  test('ملف نسخة من تطبيق آخر — خطأ تطبيق', () async {
    final target = await freshDb();
    final bytes = zipWithJson({
      'version': 1,
      'app': 'other-app',
      'items': [],
      'ledger_entries': [],
    });
    expect(
      () => backup().importBackup(target, bytes),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.kind,
          'kind',
          BackupFormatKind.wrongApp,
        ),
      ),
    );
  });

  test('إصدار ملف غير مدعوم — خطأ إصدار', () async {
    final target = await freshDb();
    final bytes = zipWithJson({
      'version': 99,
      'app': 'dukkani',
      'items': [],
      'ledger_entries': [],
    });
    expect(
      () => backup().importBackup(target, bytes),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.kind,
          'kind',
          BackupFormatKind.unsupportedVersion,
        ),
      ),
    );
  });

  test('JSON تالف داخل backup.json — خطأ بيانات', () async {
    final target = await freshDb();
    final bytes = zipWithJson('هذا ليس JSON {');
    expect(
      () => backup().importBackup(target, bytes),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.kind,
          'kind',
          BackupFormatKind.corruptData,
        ),
      ),
    );
  });

  test('جدول ناقص في الملف — خطأ بيانات', () async {
    final target = await freshDb();
    final bytes = zipWithJson({
      'version': 1,
      'app': 'dukkani',
      'items': [],
    });
    expect(
      () => backup().importBackup(target, bytes),
      throwsA(isA<BackupFormatException>()),
    );
  });
}
