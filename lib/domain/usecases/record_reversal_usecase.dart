import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/ids.dart';
import '../../core/quantity.dart';
import '../entities/ledger_entry.dart';
import '../repositories/repositories.dart';

/// المرتجع والإلغاء — سجلات عكسية جديدة، لا حذف صامت أبدًا.
///
/// - المرتجع يعيد الكمية إلى المخزون ويخفض الإيراد بنفس سعر البيع
///   الأصلي (ولقطة التكلفة نفسها، فيصفّى ربح السطر المرتجع).
/// - الإلغاء يعكس مجموعة بيع كاملة (كل سطر لم يُرتجع/يُلغَ بعد).
/// - لا يمكن إرجاع أكثر مما بيع: المتبقي = المباع − المرتجع − الملغى
///   **لكل سطر على حدة**، بمطابقة المرتجعات/الإلغاءات على
///   (الصنف + نوع البيع + سعر السطر) — سطران لنفس الصنف بسعرين
///   مختلفين في المجموعة نفسها لهما متبقٍّ مستقل (إصلاح D1).
///   واجهة البيع تدمج نفس الصنف ونفس نوع البيع في سطر واحد،
///   وإن وُجد سطران متطابقان تمامًا يبقى الإجمالي صحيحًا.
/// - عدم التكرار: إعادة المحاولة بنفس المفتاح تعيد السجل الموجود؛
///   وإن كان المفتاح مستعملًا لعملية أخرى يُرفض بخطأ (إصلاح D8).
class RecordReversalUseCase {
  RecordReversalUseCase(this._ledger);

  final LedgerRepository _ledger;

  /// المتبقي القابل للإرجاع من سطر بيع واحد.
  Future<int> _remainingForLine(
    DatabaseExecutor txn,
    String groupId,
    LedgerEntry saleLine,
  ) async {
    final sold = -(saleLine.quantityMilli ?? 0);
    final reversed = await _ledger.reversedQuantityForLine(
      txn,
      groupId,
      saleLine.itemId ?? '',
      saleLine.saleType ?? SaleType.retail,
      saleLine.unitPricePiasters ?? 0,
    );
    return sold - reversed;
  }

  /// مرتجع سطر بيع — كاملًا افتراضيًا، أو جزئيًا بـ [quantityMilli].
  Future<LedgerEntry> returnSaleLine(
    Database db,
    String ledgerEntryId, {
    int? quantityMilli,
    String? idempotencyKey,
    String? note,
  }) async {
    final key = idempotencyKey ?? newId();
    return db.transaction((txn) async {
      final existing = await _ledger.findByIdempotencyKey(txn, key);
      if (existing != null) {
        if (existing.kind != LedgerKind.return_) {
          throw const InvalidInputException(
            'مفتاح عدم التكرار مستعمل لعملية أخرى',
          );
        }
        return existing;
      }

      final original = await _ledger.getById(txn, ledgerEntryId);
      if (original == null) {
        throw NotFoundException('سطر البيع غير موجود: $ledgerEntryId');
      }
      if (original.kind != LedgerKind.sale) {
        throw const InvalidInputException('المرتجع يكون لسطر بيع فقط');
      }
      final groupId = original.saleGroupId ?? '';
      final itemId = original.itemId ?? '';
      if (groupId.isEmpty || itemId.isEmpty) {
        throw const InvalidInputException('سطر البيع بلا مجموعة أو صنف');
      }
      // المتبقي لهذا السطر وحده — لا لمجموع سطري الصنف في المجموعة.
      final remaining = await _remainingForLine(txn, groupId, original);
      final lineQty = -(original.quantityMilli ?? 0);
      final qty = quantityMilli ??
          (lineQty < remaining ? lineQty : remaining);
      if (qty <= 0) {
        throw const InvalidInputException('لا يوجد ما يُرتجع من هذا السطر');
      }
      if (qty > remaining) {
        throw const InvalidInputException('الكمية أكبر من المتبقي من البيع');
      }
      final unitPrice = original.unitPricePiasters ?? 0;
      final refund = Quantity.lineTotalFor(qty, unitPrice);
      final entry = LedgerEntry(
        id: newId(),
        idempotencyKey: key,
        saleGroupId: groupId,
        itemId: itemId,
        kind: LedgerKind.return_,
        saleType: original.saleType,
        quantityMilli: qty,
        unitPricePiasters: unitPrice,
        costPricePiasters: original.costPricePiasters,
        lineTotalPiasters: -refund,
        paymentMethod: original.paymentMethod,
        note: note,
        createdAt: DateTime.now().toIso8601String(),
      );
      await _ledger.insert(txn, entry);
      return entry;
    });
  }

  /// إلغاء مجموعة بيع كاملة: يعكس كل سطر لم يُرتجع/يُلغَ بعد.
  /// إن كانت المجموعة ملغاة بالكامل أصلًا، يعيد سطور الإلغاء الموجودة.
  ///
  /// [idempotencyKey] اختياري: مفتاح أساس تُشتق منه مفاتيح
  /// السطور (`'$idempotencyKey:${line.id}'`)؛ الافتراضي يبقى
  /// المفتاح الحتمي `'cancel:${line.id}'` لكل سطر.
  Future<List<LedgerEntry>> cancelSale(
    Database db,
    String saleGroupId, {
    String? note,
    String? idempotencyKey,
  }) async {
    return db.transaction((txn) async {
      final group = await _ledger.entriesByGroup(txn, saleGroupId);
      final saleLines =
          group.where((e) => e.kind == LedgerKind.sale).toList();
      if (saleLines.isEmpty) {
        throw NotFoundException(
          'مجموعة البيع غير موجودة: $saleGroupId',
        );
      }

      final now = DateTime.now().toIso8601String();
      final inserted = <LedgerEntry>[];
      for (final line in saleLines) {
        // المتبقي لهذا السطر وحده بمطابقة السعر — لا يُوزَّع
        // متبقي الصنف على السطور بالترتيب فيُلغى سطر الجملة
        // بسعر القطاعي (إصلاح D1).
        final remaining = await _remainingForLine(txn, saleGroupId, line);
        if (remaining <= 0) continue;
        final qty = remaining;
        final unitPrice = line.unitPricePiasters ?? 0;
        final refund = Quantity.lineTotalFor(qty, unitPrice);
        final key = idempotencyKey == null
            ? 'cancel:${line.id}'
            : '$idempotencyKey:${line.id}';
        // حماية ثانية: إن كان هذا السطر أُلغي من قبل، يُتخطى.
        final already = await _ledger.findByIdempotencyKey(txn, key);
        if (already != null) {
          if (already.kind != LedgerKind.cancel) {
            throw const InvalidInputException(
              'مفتاح عدم التكرار مستعمل لعملية أخرى',
            );
          }
          continue;
        }
        final entry = LedgerEntry(
          id: newId(),
          idempotencyKey: key,
          saleGroupId: saleGroupId,
          itemId: line.itemId,
          kind: LedgerKind.cancel,
          saleType: line.saleType,
          quantityMilli: qty,
          unitPricePiasters: unitPrice,
          costPricePiasters: line.costPricePiasters,
          lineTotalPiasters: -refund,
          paymentMethod: line.paymentMethod,
          note: note,
          createdAt: now,
        );
        await _ledger.insert(txn, entry);
        inserted.add(entry);
      }
      if (inserted.isEmpty) {
        return group.where((e) => e.kind == LedgerKind.cancel).toList();
      }
      return inserted;
    });
  }
}
