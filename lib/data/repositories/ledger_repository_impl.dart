import 'package:sqflite/sqflite.dart';

import '../../core/quantity.dart';
import '../../domain/entities/day_summary.dart';
import '../../domain/entities/ledger_entry.dart';
import '../../domain/entities/sale_group_summary.dart';
import '../../domain/repositories/repositories.dart';

/// تنفيذ [LedgerRepository] فوق SQLite.
///
/// كل الرصيد يُحسب من السجل في استعلامات تجميعية — لا قيمة مخزَّنة.
/// تكلفة البضاعة المباعة تشمل سطور البيع والمرتجع والإلغاء التي لها
/// لقطة تكلفة (المرتجع يعيد البضاعة فيخفض التكلفة كما يخفض الإيراد،
/// فيصفّى ربح البيع المرتجع صفرًا — انظر ملاحظات المرحلة 3).
class SqfliteLedgerRepository implements LedgerRepository {
  /// أنواع الحركات التي تؤثر في المخزون.
  static const _stockKinds =
      "'sale', 'purchase', 'return', 'cancel', 'stocktake'";

  /// أنواع الحركات التي تؤثر في الإيراد (المرتجع والإلغاء سالبان).
  static const _revenueKinds = "'sale', 'return', 'cancel'";

  @override
  Future<void> insert(DatabaseExecutor db, LedgerEntry entry) async {
    await db.insert('ledger_entries', entry.toMap());
  }

  @override
  Future<LedgerEntry?> findByIdempotencyKey(
    DatabaseExecutor db,
    String idempotencyKey,
  ) async {
    final rows = await db.query(
      'ledger_entries',
      where: 'idempotency_key = ?',
      whereArgs: [idempotencyKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LedgerEntry.fromMap(rows.first);
  }

  @override
  Future<List<LedgerEntry>> entriesByGroup(
    DatabaseExecutor db,
    String saleGroupId,
  ) async {
    final rows = await db.query(
      'ledger_entries',
      where: 'sale_group_id = ?',
      whereArgs: [saleGroupId],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  @override
  Future<LedgerEntry?> getById(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      'ledger_entries',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LedgerEntry.fromMap(rows.first);
  }

  @override
  Future<int> stockForItem(DatabaseExecutor db, String itemId) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(quantity_milli), 0) AS stock '
      'FROM ledger_entries '
      'WHERE item_id = ? AND kind IN ($_stockKinds)',
      [itemId],
    );
    return rows.first['stock'] as int;
  }

  @override
  Future<Map<String, int>> allStocks(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      'SELECT item_id, COALESCE(SUM(quantity_milli), 0) AS stock '
      'FROM ledger_entries '
      'WHERE kind IN ($_stockKinds) '
      'GROUP BY item_id',
    );
    return {
      for (final row in rows)
        row['item_id'] as String: row['stock'] as int,
    };
  }

  @override
  Future<DaySummary> daySummary(DatabaseExecutor db, DateTime day) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final startIso = start.toIso8601String();
    final endIso = end.toIso8601String();

    final rows = await db.rawQuery(
      'SELECT '
      "COALESCE(SUM(CASE WHEN kind IN ($_revenueKinds) THEN line_total_piasters ELSE 0 END), 0) AS revenue, "
      "COALESCE(SUM(CASE WHEN kind IN ($_revenueKinds) AND sale_type = 'retail' THEN line_total_piasters ELSE 0 END), 0) AS retail_revenue, "
      "COALESCE(SUM(CASE WHEN kind IN ($_revenueKinds) AND sale_type = 'wholesale' THEN line_total_piasters ELSE 0 END), 0) AS wholesale_revenue, "
      // تكلفة البضاعة المباعة: مقدار كل سطر يُقرَّب أولًا ثم تُطبَّق
      // الإشارة — فالقسمة الصحيحة في SQLite تقطع نحو الصفر، والبسط
      // هنا غير سالب دائمًا في الفرعين.
      "COALESCE(SUM(CASE WHEN kind IN ($_revenueKinds) AND cost_price_piasters IS NOT NULL THEN "
      'CASE WHEN quantity_milli < 0 THEN '
      '((-quantity_milli * cost_price_piasters + 500) / 1000) '
      'WHEN quantity_milli > 0 THEN '
      '-((quantity_milli * cost_price_piasters + 500) / 1000) '
      'ELSE 0 END '
      'ELSE 0 END), 0) AS cogs, '
      // الأصناف مجهولة التكلفة: صنف يُعدّ مجهولًا فقط إن كان صافي
      // كمياته (بيع − مرتجع − إلغاء) بلا لقطة تكلفة ≠ 0 في اليوم.
      // بيعٌ بلا تكلفة يُرتجع كاملًا في اليوم نفسه يصفّى أثره
      // فلا يبقي الربح «—» (إصلاح D1 في المرحلة 9).
      "(SELECT COUNT(*) FROM (SELECT item_id FROM ledger_entries "
      'WHERE created_at >= ? AND created_at < ? '
      "AND kind IN ($_revenueKinds) AND cost_price_piasters IS NULL "
      'GROUP BY item_id '
      'HAVING COALESCE(SUM(quantity_milli), 0) != 0)) '
      'AS unknown_cost_lines, '
      "COALESCE(SUM(CASE WHEN kind = 'expense' THEN -line_total_piasters ELSE 0 END), 0) AS expenses "
      'FROM ledger_entries '
      'WHERE created_at >= ? AND created_at < ?',
      [startIso, endIso, startIso, endIso],
    );
    final row = rows.first;
    final unknownCostLines = (row['unknown_cost_lines'] as int?) ?? 0;
    final hasUnknownCost = unknownCostLines > 0;
    final revenue = row['revenue'] as int;
    final cogsRaw = row['cogs'] as int;
    final expenses = row['expenses'] as int;
    final cogs = hasUnknownCost ? null : cogsRaw;
    final net = hasUnknownCost ? null : revenue - cogsRaw - expenses;

    final counts = await db.rawQuery(
      'SELECT COUNT(*) AS item_count, '
      'COALESCE(SUM(CASE WHEN COALESCE(s.stock, 0) <= i.alert_threshold_milli THEN 1 ELSE 0 END), 0) AS low_count '
      'FROM items i '
      'LEFT JOIN ('
      '  SELECT item_id, SUM(quantity_milli) AS stock '
      '  FROM ledger_entries '
      '  WHERE kind IN ($_stockKinds) '
      '  GROUP BY item_id'
      ') s ON s.item_id = i.id '
      'WHERE i.is_active = 1',
    );
    final countRow = counts.first;

    return DaySummary(
      day: start,
      revenuePiasters: revenue,
      retailRevenuePiasters: row['retail_revenue'] as int,
      wholesaleRevenuePiasters: row['wholesale_revenue'] as int,
      cogsPiasters: cogs,
      expensesPiasters: expenses,
      netProfitPiasters: net,
      hasUnknownCost: hasUnknownCost,
      itemCount: countRow['item_count'] as int,
      lowStockCount: countRow['low_count'] as int,
    );
  }

  @override
  Future<List<LedgerEntry>> listAll(DatabaseExecutor db) async {
    final rows = await db.query(
      'ledger_entries',
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  @override
  Future<List<(LedgerEntry, String?)>> recentEntries(
    DatabaseExecutor db, {
    int limit = 10,
  }) async {
    final rows = await db.rawQuery(
      'SELECT le.*, i.name AS item_name '
      'FROM ledger_entries le '
      'LEFT JOIN items i ON i.id = le.item_id '
      'ORDER BY le.created_at DESC, le.id DESC '
      'LIMIT ?',
      [limit],
    );
    return [
      for (final row in rows)
        (LedgerEntry.fromMap(row), row['item_name'] as String?),
    ];
  }

  @override
  Future<List<LedgerEntry>> expensesForDay(
    DatabaseExecutor db,
    DateTime day,
  ) async {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await db.query(
      'ledger_entries',
      where: "kind = 'expense' AND created_at >= ? AND created_at < ?",
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  @override
  Future<List<LedgerEntry>> entriesForItem(
    DatabaseExecutor db,
    String itemId, {
    int limit = 100,
  }) async {
    final rows = await db.query(
      'ledger_entries',
      where: 'item_id = ?',
      whereArgs: [itemId],
      orderBy: 'created_at DESC, id DESC',
      limit: limit,
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  @override
  Future<int> reversedQuantityFor(
    DatabaseExecutor db,
    String saleGroupId,
    String itemId,
  ) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(quantity_milli), 0) AS reversed_qty '
      'FROM ledger_entries '
      "WHERE sale_group_id = ? AND item_id = ? "
      "AND kind IN ('return', 'cancel')",
      [saleGroupId, itemId],
    );
    return rows.first['reversed_qty'] as int;
  }

  @override
  Future<int> reversedQuantityForLine(
    DatabaseExecutor db,
    String saleGroupId,
    String itemId,
    SaleType saleType,
    int unitPricePiasters,
  ) async {
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(quantity_milli), 0) AS reversed_qty '
      'FROM ledger_entries '
      "WHERE sale_group_id = ? AND item_id = ? "
      "AND kind IN ('return', 'cancel') "
      'AND sale_type = ? AND unit_price_piasters = ?',
      [saleGroupId, itemId, saleType.name, unitPricePiasters],
    );
    return rows.first['reversed_qty'] as int;
  }

  @override
  Future<List<SaleGroupSummary>> recentSaleGroups(
    DatabaseExecutor db, {
    int limit = 20,
  }) async {
    final groupRows = await db.rawQuery(
      'SELECT sale_group_id, MAX(created_at) AS sold_at '
      'FROM ledger_entries '
      "WHERE kind = 'sale' AND sale_group_id IS NOT NULL "
      'GROUP BY sale_group_id '
      'ORDER BY sold_at DESC, sale_group_id DESC '
      'LIMIT ?',
      [limit],
    );
    final summaries = <SaleGroupSummary>[];
    for (final groupRow in groupRows) {
      final groupId = groupRow['sale_group_id'] as String;
      final entries = await entriesByGroup(db, groupId);
      final saleLines =
          entries.where((e) => e.kind == LedgerKind.sale).toList();
      if (saleLines.isEmpty) continue;
      // أسماء الأصناف — استعلام واحد لكل صنف مميز في المجموعة.
      final names = <String, String>{};
      for (final line in saleLines) {
        final itemId = line.itemId;
        if (itemId == null || names.containsKey(itemId)) continue;
        final itemRows = await db.query(
          'items',
          columns: ['name'],
          where: 'id = ?',
          whereArgs: [itemId],
          limit: 1,
        );
        names[itemId] =
            itemRows.isEmpty ? '' : itemRows.first['name'] as String;
      }
      final lines = <SaleGroupLine>[];
      var total = 0;
      var returnedTotal = 0;
      for (final line in saleLines) {
        final soldQty = -(line.quantityMilli ?? 0);
        final unitPrice = line.unitPricePiasters ?? 0;
        final returned = await reversedQuantityForLine(
          db,
          groupId,
          line.itemId ?? '',
          line.saleType ?? SaleType.retail,
          unitPrice,
        );
        // المبلغ المرتجع من السطر بنفس تقريب إجمالي السطر.
        final returnedAmount = Quantity.lineTotalFor(returned, unitPrice);
        lines.add(
          SaleGroupLine(
            lineId: line.id,
            itemId: line.itemId ?? '',
            itemName: names[line.itemId] ?? '',
            quantityMilli: soldQty,
            returnedMilli: returned,
            unitPricePiasters: unitPrice,
            lineTotalPiasters: line.lineTotalPiasters,
            saleType: line.saleType,
          ),
        );
        total += line.lineTotalPiasters;
        returnedTotal += returnedAmount;
      }
      summaries.add(
        SaleGroupSummary(
          saleGroupId: groupId,
          soldAt: DateTime.parse(saleLines.first.createdAt),
          lines: lines,
          totalPiasters: total,
          returnedTotalPiasters: returnedTotal,
        ),
      );
    }
    return summaries;
  }
}
