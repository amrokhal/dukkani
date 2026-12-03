import 'ledger_entry.dart';

/// سطر بيع واحد داخل مجموعة بيع — مع ما رُجع/أُلغي منه.
///
/// الكميات موجبة دائمًا هنا (المباع والمُرتجع)، لا بإشارة السجل.
/// المطابقة للمرتجع/الإلغاء على (الصنف + نوع البيع + سعر السطر)
/// — إصلاح D1 في المرحلة 9: سطران لنفس الصنف بسعرين مختلفين
/// في المجموعة نفسها لهما متبقٍّ مستقل لكل منهما.
class SaleGroupLine {
  const SaleGroupLine({
    required this.lineId,
    required this.itemId,
    required this.itemName,
    required this.quantityMilli,
    required this.returnedMilli,
    required this.unitPricePiasters,
    required this.lineTotalPiasters,
    required this.saleType,
  });

  /// معرّف سطر البيع في السجل.
  final String lineId;

  final String itemId;

  final String itemName;

  /// المباع بالملي-وحدات، موجب.
  final int quantityMilli;

  /// المرتجع/الملغى already بالملي-وحدات، موجب.
  final int returnedMilli;

  /// سعر الوحدة وقت البيع، بالقروش.
  final int unitPricePiasters;

  /// إجمالي السطر الأصلي، موجب.
  final int lineTotalPiasters;

  /// نوع البيع — بنفس نوع حقل [LedgerEntry.saleType] تمامًا.
  final SaleType? saleType;

  /// المتبقي القابل للإرجاع من هذا السطر.
  int get remainingMilli => quantityMilli - returnedMilli;
}

/// مجموعة بيع واحدة (سلة) — لشاشة المرتجع/الإلغاء.
class SaleGroupSummary {
  const SaleGroupSummary({
    required this.saleGroupId,
    required this.soldAt,
    required this.lines,
    required this.totalPiasters,
    required this.returnedTotalPiasters,
  });

  final String saleGroupId;

  /// وقت البيع (وقت أول سطر في المجموعة).
  final DateTime soldAt;

  final List<SaleGroupLine> lines;

  /// الإجمالي الأصلي للمجموعة، بالقروش.
  final int totalPiasters;

  /// ما رُجع/أُلغي من المجموعة، بالقروش.
  final int returnedTotalPiasters;

  /// الصافي بعد المرتجع/الإلغاء.
  int get netTotalPiasters => totalPiasters - returnedTotalPiasters;

  /// صحيح إن لم يبقَ في أي سطر ما يُرتجع.
  bool get fullyReversed =>
      lines.every((line) => line.remainingMilli <= 0);
}
