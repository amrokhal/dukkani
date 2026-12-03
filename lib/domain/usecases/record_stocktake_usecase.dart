import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/ids.dart';
import '../entities/ledger_entry.dart';
import '../repositories/repositories.dart';

/// نتيجة جرد صنف واحد.
class StocktakeResult {
  const StocktakeResult({
    required this.entry,
    required this.expectedMilli,
    required this.deltaMilli,
  });

  /// سطر الجرد المسجَّل.
  final LedgerEntry entry;

  /// المتوقع من السجل قبل الجرد (بالملي-وحدات).
  final int expectedMilli;

  /// الفرق = المعدود − المتوقع (سالب = عجز، موجب = زيادة، صفر = مطابق).
  final int deltaMilli;

  bool get isMatch => deltaMilli == 0;
  bool get isShortage => deltaMilli < 0;
  bool get isSurplus => deltaMilli > 0;
}

/// تسجيل جرد صنف: المتوقع مقابل المعدود.
///
/// سطر الجرد كميته = المعدود − المتوقع، وإجماليه 0 — فيعدّل المخزون
/// ويسجَّل العملية دون حذف صامت. الجرد المطابق (فرق صفر) يُسجَّل
/// أيضًا ليبقى تاريخ العدّ في السجل.
/// الصنف غير النشط يُرفض كما في البيع (إصلاح D2).
/// إعادة التشغيل بنفس المفتاح تعيد النتيجة المخزّنة، والمتوقع
/// يُعاد حسابه من (المخزون الحالي − الدلتا المخزّنة) لا من القيمة
/// الممررة الجديدة (إصلاح D19).
class RecordStocktakeUseCase {
  RecordStocktakeUseCase(this._items, this._ledger);

  final ItemRepository _items;
  final LedgerRepository _ledger;

  /// جرد صنف واحد داخل معاملة قائمة — مشترك بين [call] و[recordBatch].
  Future<StocktakeResult> _recordOne(
    DatabaseExecutor txn, {
    required String itemId,
    required int countedMilli,
    required String key,
    String? note,
  }) async {
    if (countedMilli < 0) {
      throw const InvalidInputException('المعدود لا يكون سالبًا');
    }
    final existing = await _ledger.findByIdempotencyKey(txn, key);
    if (existing != null) {
      if (existing.kind != LedgerKind.stocktake) {
        throw const InvalidInputException(
          'مفتاح عدم التكرار مستعمل لعملية أخرى',
        );
      }
      final delta = existing.quantityMilli ?? 0;
      // المتوقع الأصلي = المخزون الحالي (وفيه الدلتا المخزّنة
      // أصلًا) − الدلتا المخزّنة — لا من المعدود الممرر الآن.
      final currentStock = await _ledger.stockForItem(txn, itemId);
      return StocktakeResult(
        entry: existing,
        expectedMilli: currentStock - delta,
        deltaMilli: delta,
      );
    }

    final item = await _items.getById(txn, itemId);
    if (item == null) {
      throw NotFoundException('الصنف غير موجود: $itemId');
    }
    if (!item.isActive) {
      throw const InvalidInputException('الصنف غير نشط');
    }
    final expected = await _ledger.stockForItem(txn, itemId);
    final delta = countedMilli - expected;
    final entry = LedgerEntry(
      id: newId(),
      idempotencyKey: key,
      itemId: item.id,
      kind: LedgerKind.stocktake,
      quantityMilli: delta,
      lineTotalPiasters: 0,
      note: note,
      createdAt: DateTime.now().toIso8601String(),
    );
    await _ledger.insert(txn, entry);
    return StocktakeResult(
      entry: entry,
      expectedMilli: expected,
      deltaMilli: delta,
    );
  }

  Future<StocktakeResult> call(
    Database db, {
    required String itemId,
    required int countedMilli,
    String? idempotencyKey,
    String? note,
  }) async {
    if (countedMilli < 0) {
      throw const InvalidInputException('المعدود لا يكون سالبًا');
    }
    final key = idempotencyKey ?? newId();
    return db.transaction(
      (txn) => _recordOne(
        txn,
        itemId: itemId,
        countedMilli: countedMilli,
        key: key,
        note: note,
      ),
    );
  }

  /// جرد دفعة أصناف في معاملة واحدة: إما تُحفظ كلها أو لا شيء.
  ///
  /// مفتاح عدم تكرار كل صنف `'$idempotencyKey:$itemId'`، ونفس
  /// التحقق كـ [call] (المعدود ≥ 0، الصنف موجود ونشط)؛ عند إعادة
  /// التشغيل تعود النتائج المخزّنة (المتوقع حسب إصلاح D19).
  /// صنف فاشل واحد يتراجع عن الدفعة كلها بلا حفظ جزئي.
  Future<List<StocktakeResult>> recordBatch(
    Database db, {
    required Map<String, int> counts,
    required String idempotencyKey,
  }) async {
    if (counts.isEmpty) {
      throw const InvalidInputException('لا أصناف للجرد');
    }
    return db.transaction((txn) async {
      final results = <StocktakeResult>[];
      for (final entry in counts.entries) {
        results.add(
          await _recordOne(
            txn,
            itemId: entry.key,
            countedMilli: entry.value,
            key: '$idempotencyKey:${entry.key}',
          ),
        );
      }
      return results;
    });
  }
}
