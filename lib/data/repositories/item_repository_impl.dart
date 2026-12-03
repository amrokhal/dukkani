import 'package:sqflite/sqflite.dart';

import '../../core/search/normalize.dart';
import '../../domain/entities/item.dart';
import '../../domain/repositories/repositories.dart';
import 'synonym_repository_impl.dart';

/// تنفيذ [ItemRepository] فوق SQLite.
///
/// المخزون يُحسب دائمًا من السجل — لا عمود رصيد مخزَّن.
/// البحث عربي: تطبيع + مرادفات، بترتيب مطابقة تامة ثم بادئة
/// ثم احتواء ثم مرادفات.
class SqfliteItemRepository implements ItemRepository {
  /// أنواع الحركات التي تؤثر في المخزون (كلها ما عدا المصروف —
  /// والمصروف بلا صنف أصلًا).
  static const _stockKinds =
      "'sale', 'purchase', 'return', 'cancel', 'stocktake'";

  @override
  Future<Item> create(DatabaseExecutor db, Item item) async {
    await db.insert('items', item.toMap());
    return item;
  }

  @override
  Future<Item?> getById(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      'items',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Item.fromMap(rows.first);
  }

  @override
  Future<List<Item>> list(
    DatabaseExecutor db, {
    bool includeInactive = false,
  }) async {
    final rows = await db.query(
      'items',
      where: includeInactive ? null : 'is_active = 1',
      orderBy: 'name_normalized ASC',
    );
    return rows.map(Item.fromMap).toList();
  }

  @override
  Future<List<Item>> search(DatabaseExecutor db, String query) async {
    final q = normalizeArabic(query);
    if (q.isEmpty) return [];
    final escaped = escapeLikePattern(q);

    // مطابقة تامة، ثم بادئة، ثم احتواء — في استعلام واحد.
    final rows = await db.query(
      'items',
      where: 'is_active = 1 AND ('
          'name_normalized = ? OR '
          "name_normalized LIKE ? ESCAPE '\\' OR "
          "name_normalized LIKE ? ESCAPE '\\')",
      whereArgs: [q, '$escaped%', '%$escaped%'],
    );
    final scored = <(Item, int)>[];
    for (final row in rows) {
      final item = Item.fromMap(row);
      final score = item.nameNormalized == q
          ? 0
          : item.nameNormalized.startsWith(q)
              ? 1
              : 2;
      scored.add((item, score));
    }

    // المرادفات: مرادفات الاستعلام + الكلمات التي الاستعلام مرادفٌ لها.
    final synonymRepo = SqfliteSynonymRepository();
    final expansions = <String>{
      ...await synonymRepo.synonymsFor(db, q),
      ...await synonymRepo.wordsHavingSynonym(db, q),
    };
    final seenIds = scored.map((e) => e.$1.id).toSet();
    for (final term in expansions) {
      final termRows = await db.query(
        'items',
        where: 'is_active = 1 AND '
            "name_normalized LIKE ? ESCAPE '\\'",
        whereArgs: ['%${escapeLikePattern(term)}%'],
      );
      for (final row in termRows) {
        final item = Item.fromMap(row);
        if (seenIds.add(item.id)) {
          scored.add((item, 3));
        }
      }
    }

    scored.sort((a, b) {
      final byScore = a.$2.compareTo(b.$2);
      if (byScore != 0) return byScore;
      return a.$1.nameNormalized.compareTo(b.$1.nameNormalized);
    });
    return scored.map((e) => e.$1).toList();
  }

  @override
  Future<void> update(DatabaseExecutor db, Item item) async {
    await db.update(
      'items',
      item.toMap(),
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  @override
  Future<void> deactivate(DatabaseExecutor db, String id) async {
    await db.update(
      'items',
      {'is_active': 0, 'updated_at': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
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
  Future<List<(Item, int)>> lowStockItems(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      'SELECT i.*, COALESCE(s.stock, 0) AS stock '
      'FROM items i '
      'LEFT JOIN ('
      '  SELECT item_id, SUM(quantity_milli) AS stock '
      '  FROM ledger_entries '
      '  WHERE kind IN ($_stockKinds) '
      '  GROUP BY item_id'
      ') s ON s.item_id = i.id '
      'WHERE i.is_active = 1 '
      'AND COALESCE(s.stock, 0) <= i.alert_threshold_milli '
      'ORDER BY stock ASC, i.name_normalized ASC',
    );
    return [
      for (final row in rows)
        (Item.fromMap(row), row['stock'] as int),
    ];
  }
}
