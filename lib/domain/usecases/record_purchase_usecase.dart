import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/ids.dart';
import '../../core/quantity.dart';
import '../entities/ledger_entry.dart';
import '../repositories/repositories.dart';

/// تسجيل شراء / استلام بضاعة وصلت — في معاملة واحدة.
///
/// القواعد:
/// - الكمية موجبة، والإجمالي = تكلفة الشراء `(qty × price + 500) / 1000`
///   (معلومة فقط، ولا تُحسب ضمن «مصروفات اليوم»).
/// - سعر شراء بلا سعر معروف (رصيد افتتاحي بلا تكلفة): `unitPricePiasters`
///   يكون NULL والإجمالي 0 — ولا تُحدَّث التكلفة حينها.
/// - سعر الشراء 0 يُعامل كـ «غير معروف» (NULL) لا «مجاني»: لا يدخل
///   في متوسط التكلفة ولا يضبطها نحو الصفر (إصلاح D15).
/// - متوسط التكلفة: عند استلام بضاعة بسعر جديد P وكمية Q، والمخزون
///   الحالي S بتكلفة قديمة C:
///   إن كان المخزون صفرًا أو التكلفة القديمة فارغة → التكلفة الجديدة = P.
///   وإلا → `(S × C + Q × P) / (S + Q)` (قسمة صحيحة) — تُحسب
///   بـ [BigInt] داخليًا فلا تلتف فوق 64 بت (إصلاح D7).
///   لقطات التكلفة في سطور البيع القديمة لا تتغير.
/// - الصنف غير النشط يُرفض كما في البيع (إصلاح D2).
/// - عدم التكرار: إعادة المحاولة بنفس `idempotencyKey` تعيد السجل
///   الموجود دون سطر ثانٍ؛ وإن كان المفتاح مستعملًا لعملية أخرى
///   يُرفض بخطأ (إصلاح D8).
class RecordPurchaseUseCase {
  RecordPurchaseUseCase(this._items, this._ledger);

  final ItemRepository _items;
  final LedgerRepository _ledger;

  Future<LedgerEntry> call(
    Database db, {
    required String itemId,
    required int quantityMilli,
    int? unitPricePiasters,
    String? idempotencyKey,
    String? note,
  }) async {
    if (quantityMilli <= 0) {
      throw const InvalidInputException('الكمية يجب أن تكون أكبر من صفر');
    }
    if (unitPricePiasters != null && unitPricePiasters < 0) {
      throw const InvalidInputException('سعر الشراء لا يكون سالبًا');
    }
    // سعر 0 = «غير معروف» لا «مجاني» (إصلاح D15).
    final price =
        unitPricePiasters == 0 ? null : unitPricePiasters;
    final key = idempotencyKey ?? newId();
    return db.transaction((txn) async {
      final existing = await _ledger.findByIdempotencyKey(txn, key);
      if (existing != null) {
        if (existing.kind != LedgerKind.purchase) {
          throw const InvalidInputException(
            'مفتاح عدم التكرار مستعمل لعملية أخرى',
          );
        }
        return existing;
      }

      final item = await _items.getById(txn, itemId);
      if (item == null) {
        throw NotFoundException('الصنف غير موجود: $itemId');
      }
      if (!item.isActive) {
        throw const InvalidInputException('الصنف غير نشط');
      }
      final stock = await _ledger.stockForItem(txn, itemId);
      final now = DateTime.now().toIso8601String();
      final lineTotal = price == null
          ? 0
          : Quantity.lineTotalFor(quantityMilli, price);
      final entry = LedgerEntry(
        id: newId(),
        idempotencyKey: key,
        itemId: item.id,
        kind: LedgerKind.purchase,
        quantityMilli: quantityMilli,
        unitPricePiasters: price,
        lineTotalPiasters: lineTotal,
        note: note,
        createdAt: now,
      );
      await _ledger.insert(txn, entry);

      if (price != null) {
        final oldCost = item.costPricePiasters;
        final int newCost;
        if (stock <= 0 || oldCost == null) {
          newCost = price;
        } else {
          // متوسط التكلفة بـ BigInt: `stock * oldCost` قد يتجاوز
          // 64 بت بقيم ضخمة فيلتف بصمت — يُرفض بدل قيمة ملتفّة.
          final numerator = BigInt.from(stock) * BigInt.from(oldCost) +
              BigInt.from(quantityMilli) * BigInt.from(price);
          final denominator =
              BigInt.from(stock) + BigInt.from(quantityMilli);
          final result = numerator ~/ denominator;
          if (result > BigInt.from(Quantity.maxInt64)) {
            throw ArgumentError('متوسط التكلفة يتجاوز الحد الأقصى');
          }
          newCost = result.toInt();
        }
        await _items.update(
          txn,
          item.copyWith(costPricePiasters: newCost, updatedAt: now),
        );
      }
      return entry;
    });
  }
}
