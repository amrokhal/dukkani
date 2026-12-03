/// نوع سطر في سجل الحركات (مصدر الحقيقة الوحيد).
enum LedgerKind {
  /// بيع — الكمية سالبة، الإجمالي +إيراد.
  sale,

  /// شراء / استلام بضاعة — الكمية موجبة، الإجمالي +تكلفة الشراء
  /// (معلومة فقط، ولا تُحسب ضمن «مصروفات اليوم»).
  purchase,

  /// مصروف — بلا صنف ولا كمية، الإجمالي −المبلغ.
  expense,

  /// مرتجع بيع — الكمية موجبة (تعيد المخزون)، الإجمالي −المبلغ المسترد.
  return_,

  /// إلغاء بيع — عكس سطر بيع كاملًا أو جزئيًا.
  cancel,

  /// جرد — الكمية = المعدود − المتوقع، الإجمالي 0.
  stocktake,
}

/// نوع البيع: قطاعي هو الافتراضي، وجملة فقط عند الحاجة.
enum SaleType { retail, wholesale }

/// طريقة الدفع في البيع — كاش أو تحويل. لا بيع آجل (دين) في v1
/// بقرار نهائي من المستخدم (2026-12-03): لا قيمة «آجل» هنا أبدًا.
enum PaymentMethod { cash, transfer }

/// سطر واحد في سجل الحركات — إلحاقي فقط، لا حذف ولا تعديل.
///
/// القواعد (تحليل المرحلة الأولى §3):
/// - مخزون صنف = SUM(quantity_milli) حيث kind في
///   (sale, purchase, return, cancel, stocktake).
/// - إيراد اليوم = SUM(line_total_piasters) حيث kind في
///   (sale, return, cancel) — المرتجع والإلغاء سالبان فيدخلان تلقائيًا.
/// - لا يُحذف سجل أبدًا بصمت: الإلغاء والمرتجع والجرد سجلات جديدة
///   مقابلة (عكسية) وليست حذفًا.
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.idempotencyKey,
    this.saleGroupId,
    this.itemId,
    required this.kind,
    this.saleType,
    this.quantityMilli,
    this.unitPricePiasters,
    this.costPricePiasters,
    required this.lineTotalPiasters,
    this.paymentMethod,
    this.note,
    required this.createdAt,
  });

  final String id;

  /// مفتاح منع التكرار — إعادة المحاولة بنفس المفتاح لا تنشئ سجلًا ثانيًا.
  final String idempotencyKey;

  /// يجمّع سطور سلة واحدة في عملية بيع واحدة (وللمرتجع/الإلغاء
  /// نفس مجموعة البيع الأصلية لتصفّى معًا).
  final String? saleGroupId;

  /// NULL للمصروفات فقط.
  final String? itemId;

  final LedgerKind kind;

  /// للبيع (والمرتجع/الإلغاء المرتبط به) فقط.
  final SaleType? saleType;

  /// الكمية بالملي-وحدات، بإشارة: البيع سالب، الشراء موجب،
  /// الجرد = المعدود − المتوقع؛ NULL للمصروفات.
  final int? quantityMilli;

  /// سعر الوحدة وقت العملية؛ NULL للجرد والمصروف (وللشراء بلا سعر معروف).
  final int? unitPricePiasters;

  /// لقطة تكلفة الصنف وقت البيع — لحساب تكلفة البضاعة المباعة
  /// حتى لو تغيرت التكلفة لاحقًا.
  final int? costPricePiasters;

  /// الأثر المالي بإشارة: بيع = +إيراد، مصروف = −المبلغ،
  /// مرتجع/إلغاء = −المبلغ المسترد، شراء = +تكلفة الشراء، جرد = 0.
  final int lineTotalPiasters;

  /// للبيع فقط.
  final PaymentMethod? paymentMethod;

  /// سبب الجرد/المرتجع/الإلغاء، أو وصف المصروف.
  final String? note;

  /// ISO 8601 — كل الحسابات اليومية تُصفّى بهذا التاريخ.
  final String createdAt;

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'idempotency_key': idempotencyKey,
      'sale_group_id': saleGroupId,
      'item_id': itemId,
      'kind': kind.name == 'return_' ? 'return' : kind.name,
      'sale_type': saleType?.name,
      'quantity_milli': quantityMilli,
      'unit_price_piasters': unitPricePiasters,
      'cost_price_piasters': costPricePiasters,
      'line_total_piasters': lineTotalPiasters,
      'payment_method': paymentMethod?.name,
      'note': note,
      'created_at': createdAt,
    };
  }

  factory LedgerEntry.fromMap(Map<String, Object?> map) {
    final kindRaw = map['kind'] as String;
    final kind = kindRaw == 'return'
        ? LedgerKind.return_
        : LedgerKind.values.byName(kindRaw);
    final saleTypeRaw = map['sale_type'] as String?;
    final paymentRaw = map['payment_method'] as String?;
    return LedgerEntry(
      id: map['id'] as String,
      idempotencyKey: map['idempotency_key'] as String,
      saleGroupId: map['sale_group_id'] as String?,
      itemId: map['item_id'] as String?,
      kind: kind,
      saleType:
          saleTypeRaw == null ? null : SaleType.values.byName(saleTypeRaw),
      quantityMilli: map['quantity_milli'] as int?,
      unitPricePiasters: map['unit_price_piasters'] as int?,
      costPricePiasters: map['cost_price_piasters'] as int?,
      lineTotalPiasters: map['line_total_piasters'] as int,
      paymentMethod: paymentRaw == null
          ? null
          : PaymentMethod.values.byName(paymentRaw),
      note: map['note'] as String?,
      createdAt: map['created_at'] as String,
    );
  }

  @override
  String toString() =>
      'LedgerEntry($id, ${kind.name}, item=$itemId, qty=$quantityMilli, total=$lineTotalPiasters)';
}
