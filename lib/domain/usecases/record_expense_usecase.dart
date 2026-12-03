import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/ids.dart';
import '../entities/ledger_entry.dart';
import '../repositories/repositories.dart';

/// تسجيل مصروف — مبلغ خرج من الدكان (إيجار، كهرباء، مواصلات...).
///
/// المصروف سطر بلا صنف ولا كمية، إجماليه سالب (−المبلغ)، فتُحسب
/// مصروفات اليوم = `−SUM(line_total)` حيث kind = 'expense'.
/// الشراء ليس مصروفًا — تكلفة الشراء معلومة فقط ولا تدخل هنا.
class RecordExpenseUseCase {
  RecordExpenseUseCase(this._ledger);

  final LedgerRepository _ledger;

  Future<LedgerEntry> call(
    Database db, {
    required int amountPiasters,
    required String description,
    String? idempotencyKey,
    DateTime? at,
  }) async {
    if (amountPiasters <= 0) {
      throw const InvalidInputException('المبلغ يجب أن يكون أكبر من صفر');
    }
    final note = description.trim();
    if (note.isEmpty) {
      throw const InvalidInputException('وصف المصروف مطلوب');
    }
    final key = idempotencyKey ?? newId();
    return db.transaction((txn) async {
      final existing = await _ledger.findByIdempotencyKey(txn, key);
      if (existing != null) {
        if (existing.kind != LedgerKind.expense) {
          throw const InvalidInputException(
            'مفتاح عدم التكرار مستعمل لعملية أخرى',
          );
        }
        return existing;
      }

      final entry = LedgerEntry(
        id: newId(),
        idempotencyKey: key,
        kind: LedgerKind.expense,
        lineTotalPiasters: -amountPiasters,
        note: note,
        createdAt: (at ?? DateTime.now()).toIso8601String(),
      );
      await _ledger.insert(txn, entry);
      return entry;
    });
  }
}
