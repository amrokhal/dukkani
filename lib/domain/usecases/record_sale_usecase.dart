import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/ids.dart';
import '../../core/quantity.dart';
import '../entities/ledger_entry.dart';
import '../repositories/repositories.dart';

/// سطر واحد في سلة البيع.
class SaleLineInput {
  const SaleLineInput({
    required this.itemId,
    required this.quantityMilli,
    this.saleType = SaleType.retail,
    this.paymentMethod = PaymentMethod.cash,
  });

  final String itemId;

  /// الكمية بالملي-وحدات (> 0).
  final int quantityMilli;

  /// القطاعي هو الافتراضي، و«جملة» فقط عند الحاجة.
  final SaleType saleType;

  /// كاش هو الافتراضي. لا بيع آجل (دين) في v1 — لا قيمة «آجل» هنا.
  final PaymentMethod paymentMethod;
}

/// نتيجة بيع مسجّل.
class RecordSaleResult {
  const RecordSaleResult({
    required this.saleGroupId,
    required this.lines,
    required this.totalPiasters,
  });

  /// معرّف المجموعة — هو نفسه مفتاح عدم التكرار الممرَّر (أو مولَّد).
  final String saleGroupId;

  /// سطور البيع المسجلة (سطر لكل صنف).
  final List<LedgerEntry> lines;

  /// إجمالي البيع بالقروش.
  final int totalPiasters;
}

/// تسجيل بيع — سلة كاملة في معاملة واحدة.
///
/// القواعد:
/// - القطاعي هو السعر الافتراضي؛ الجملة بسعر الجملة (أو القطاعي
///   إن لم يُحدَّد سعر جملة)، ولا يُعرض خيار الجملة إلا عند بلوغ
///   الحد الأدنى للكمية إن وُجد.
/// - البيع يُرفض قبل الحفظ إذا كانت الكمية أكبر من المخزون
///   ([InsufficientStockException]) — لا بيع بالسالب أبدًا.
/// - إجمالي السطر بالقاعدة `(qty × price + 500) / 1000`.
/// - لقطة تكلفة الصنف وقت البيع تُحفظ في السطر (قد تكون NULL).
/// - عدم التكرار: إعادة المحاولة بنفس `idempotencyKey` تعيد البيع
///   الموجود دون سطر ثانٍ.
class RecordSaleUseCase {
  RecordSaleUseCase(this._items, this._ledger);

  final ItemRepository _items;
  final LedgerRepository _ledger;

  Future<RecordSaleResult> call(
    Database db,
    List<SaleLineInput> lines, {
    String? idempotencyKey,
    String? note,
  }) async {
    if (lines.isEmpty) {
      throw const InvalidInputException('سلة البيع فارغة');
    }
    final key = idempotencyKey ?? newId();
    return db.transaction((txn) async {
      // عدم التكرار: سطر المفتاح «key:0» موجود = البيع مسجَّل أصلًا.
      // وإن كان المفتاح مستعملًا لعملية أخرى يُرفض بخطأ (إصلاح D8).
      final existing = await _ledger.findByIdempotencyKey(txn, '$key:0');
      if (existing != null) {
        if (existing.kind != LedgerKind.sale) {
          throw const InvalidInputException(
            'مفتاح عدم التكرار مستعمل لعملية أخرى',
          );
        }
        final groupLines = await _ledger.entriesByGroup(txn, key);
        final saleLines =
            groupLines.where((e) => e.kind == LedgerKind.sale).toList();
        final total =
            saleLines.fold<int>(0, (sum, e) => sum + e.lineTotalPiasters);
        return RecordSaleResult(
          saleGroupId: key,
          lines: saleLines,
          totalPiasters: total,
        );
      }

      final now = DateTime.now().toIso8601String();
      final inserted = <LedgerEntry>[];
      var total = 0;
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.quantityMilli <= 0) {
          throw const InvalidInputException(
            'الكمية يجب أن تكون أكبر من صفر',
          );
        }
        final item = await _items.getById(txn, line.itemId);
        if (item == null) {
          throw NotFoundException('الصنف غير موجود: ${line.itemId}');
        }
        if (!item.isActive) {
          throw const InvalidInputException('الصنف غير نشط');
        }
        if (line.saleType == SaleType.wholesale &&
            !item.wholesaleAllowedFor(line.quantityMilli)) {
          throw const InvalidInputException('الكمية أقل من حد الجملة');
        }
        final unitPrice = line.saleType == SaleType.wholesale
            ? item.effectiveWholesalePrice
            : item.retailPricePiasters;
        final stock = await _ledger.stockForItem(txn, line.itemId);
        if (line.quantityMilli > stock) {
          throw InsufficientStockException(
            'الكمية أكبر من الموجود',
            currentStockMilli: stock,
          );
        }
        final lineTotal =
            Quantity.lineTotalFor(line.quantityMilli, unitPrice);
        final entry = LedgerEntry(
          id: newId(),
          idempotencyKey: '$key:$i',
          saleGroupId: key,
          itemId: item.id,
          kind: LedgerKind.sale,
          saleType: line.saleType,
          quantityMilli: -line.quantityMilli,
          unitPricePiasters: unitPrice,
          costPricePiasters: item.costPricePiasters,
          lineTotalPiasters: lineTotal,
          paymentMethod: line.paymentMethod,
          note: note,
          createdAt: now,
        );
        await _ledger.insert(txn, entry);
        inserted.add(entry);
        // تراكم الإجمالي محمي من الفيض (إصلاح D9) — دفاعًا في العمق:
        // حارس `lineTotalFor` يحدّ كل سطر وحده، لكن مجموع سطور
        // كثيرة ضخمة قد يتجاوز 64 بت.
        if (lineTotal > 0 && total > Quantity.maxInt64 - lineTotal) {
          throw ArgumentError('إجمالي البيع يتجاوز الحد الأقصى');
        }
        total += lineTotal;
      }
      return RecordSaleResult(
        saleGroupId: key,
        lines: inserted,
        totalPiasters: total,
      );
    });
  }
}
