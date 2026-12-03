/// ملخص يوم واحد — يُحسب دائمًا من سجل الحركات، لا يُخزَّن.
///
/// صافي الربح = الإيراد − تكلفة البضاعة المباعة − المصروفات.
/// إن كان أي سطر بيع في اليوم بلا لقطة تكلفة، فتكلفة البضاعة
/// المباعة غير معروفة كاملةً: `cogsPiasters` و`netProfitPiasters`
/// يكونان NULL، و`hasUnknownCost` صحيح — والواجهة تعرض «—»
/// بدل رقم ناقص.
class DaySummary {
  const DaySummary({
    required this.day,
    required this.revenuePiasters,
    required this.retailRevenuePiasters,
    required this.wholesaleRevenuePiasters,
    required this.cogsPiasters,
    required this.expensesPiasters,
    required this.netProfitPiasters,
    required this.hasUnknownCost,
    required this.itemCount,
    required this.lowStockCount,
  });

  /// اليوم (بتاريخ محلي، وقت منتصف الليل).
  final DateTime day;

  /// إيراد المبيعات بالقروش (المرتجع والإلغاء سالبان فيدخلان تلقائيًا).
  final int revenuePiasters;

  /// منه: مبيعات القطاعي.
  final int retailRevenuePiasters;

  /// منه: مبيعات الجملة.
  final int wholesaleRevenuePiasters;

  /// تكلفة البضاعة المباعة بالقروش؛ NULL إن وُجد سطر بيع بلا تكلفة.
  final int? cogsPiasters;

  /// مصروفات اليوم بالقروش (مبلغ موجب).
  final int expensesPiasters;

  /// صافي ربح اليوم بالقروش؛ NULL إن كانت التكلفة غير معروفة.
  final int? netProfitPiasters;

  /// صحيح إن وُجد سطر بيع/مرتجع/إلغاء في اليوم بلا لقطة تكلفة.
  final bool hasUnknownCost;

  /// عدد الأصناف النشطة.
  final int itemCount;

  /// عدد الأصناف الناقصة (المخزون ≤ حد التنبيه).
  final int lowStockCount;

  @override
  String toString() =>
      'DaySummary($day, revenue=$revenuePiasters, '
      'cogs=$cogsPiasters, expenses=$expensesPiasters, '
      'net=$netProfitPiasters)';
}
