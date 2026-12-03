import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/ids.dart';
import '../../core/quantity.dart';
import '../entities/item.dart';
import '../entities/ledger_entry.dart';
import '../repositories/repositories.dart';

/// إضافة صنف جديد مع رصيده الافتتاحي — في معاملة واحدة.
///
/// القواعد (البرومبت §2 و§4 + قرار المستخدم 17:34 CAT):
/// - 3 خانات إلزامية فقط: الاسم + سعر القطاعي + الكمية.
///   الباقي اختياري بقيم افتراضية ذكية: الوحدة «حبة»، سعر الجملة
///   نفس القطاعي (NULL)، حد التنبيه 5 وحدات، التكلفة غير معروفة.
/// - الكمية يجب أن تكون أكبر من صفر: الصنف يُسجَّل برصيد افتتاحي،
///   وسجل الشراء الأول يدخل السجل في نفس المعاملة — فلا يوجد صنف
///   بلا رصيد في السجل أبدًا. استلام بضاعة لاحقًا يضيف للمخزون.
/// - سعر الشراء (اختياري) هو سعر الرصيد الافتتاحي: إن وُجد يصبح
///   متوسط التكلفة (المخزون كان صفرًا)، وإن لم يوجد تبقى التكلفة
///   غير معروفة (NULL) والربح يظهر «—» حتى أول شراء بسعر.
///   سعر الشراء 0 يُعامل كغيابه — «غير معروف» لا «مجاني» (D15).
/// - سعر الجملة إن وُجد يجب أن يكون أكبر من صفر؛ وإلا NULL.
/// - المعاملة واحدة: فشل تسجيل الشراء يمنع إنشاء الصنف أيضًا.
class AddItemUseCase {
  AddItemUseCase(this._items, this._ledger);

  final ItemRepository _items;
  final LedgerRepository _ledger;

  Future<Item> call(
    Database db, {
    required String name,
    String unit = 'حبة',
    required int retailPricePiasters,
    int? wholesalePricePiasters,
    required int initialQuantityMilli,
    int? purchasePricePiasters,
    int alertThresholdMilli = 5000,
    int? minWholesaleQtyMilli,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const InvalidInputException('اسم الصنف مطلوب');
    }
    if (retailPricePiasters <= 0) {
      throw const InvalidInputException(
        'سعر القطاعي يجب أن يكون أكبر من صفر',
      );
    }
    if (wholesalePricePiasters != null && wholesalePricePiasters <= 0) {
      throw const InvalidInputException(
        'سعر الجملة يجب أن يكون أكبر من صفر',
      );
    }
    if (initialQuantityMilli <= 0) {
      throw const InvalidInputException('الكمية يجب أن تكون أكبر من صفر');
    }
    if (purchasePricePiasters != null && purchasePricePiasters < 0) {
      throw const InvalidInputException('سعر الشراء لا يكون سالبًا');
    }
    if (alertThresholdMilli < 0) {
      throw const InvalidInputException('حد التنبيه لا يكون سالبًا');
    }
    if (minWholesaleQtyMilli != null && minWholesaleQtyMilli <= 0) {
      throw const InvalidInputException(
        'أقل كمية للجملة يجب أن تكون أكبر من صفر',
      );
    }

    final now = DateTime.now().toIso8601String();
    final trimmedUnit = unit.trim();
    // سعر الشراء 0 = «غير معروف» (NULL) لا «مجاني»: لا يضبط
    // التكلفة نحو الصفر (إصلاح D15).
    final effectivePurchasePrice =
        purchasePricePiasters == 0 ? null : purchasePricePiasters;
    final item = Item.create(
      id: newId(),
      name: trimmedName,
      unit: trimmedUnit.isEmpty ? 'حبة' : trimmedUnit,
      retailPricePiasters: retailPricePiasters,
      wholesalePricePiasters: wholesalePricePiasters,
      // المخزون كان صفرًا، فمتوسط التكلفة = سعر الشراء الافتتاحي.
      costPricePiasters: effectivePurchasePrice,
      alertThresholdMilli: alertThresholdMilli,
      minWholesaleQtyMilli: minWholesaleQtyMilli,
      createdAt: now,
    );

    return db.transaction((txn) async {
      await _items.create(txn, item);
      final entry = LedgerEntry(
        id: newId(),
        idempotencyKey: newId(),
        itemId: item.id,
        kind: LedgerKind.purchase,
        quantityMilli: initialQuantityMilli,
        unitPricePiasters: effectivePurchasePrice,
        lineTotalPiasters: effectivePurchasePrice == null
            ? 0
            : Quantity.lineTotalFor(
                initialQuantityMilli,
                effectivePurchasePrice,
              ),
        createdAt: now,
      );
      await _ledger.insert(txn, entry);
      return item;
    });
  }
}
