import 'package:sqflite/sqflite.dart';

import '../../domain/repositories/repositories.dart';

/// تنفيذ [SettingsRepository] فوق SQLite (جدول مفتاح/قيمة).
class SqfliteSettingsRepository implements SettingsRepository {
  static const _shopNameKey = 'shop_name';
  static const _currencyKey = 'currency';

  @override
  Future<String> getShopName(DatabaseExecutor db) async {
    return _get(db, _shopNameKey, '');
  }

  @override
  Future<void> setShopName(DatabaseExecutor db, String name) async {
    await _set(db, _shopNameKey, name.trim());
  }

  @override
  Future<String> getCurrency(DatabaseExecutor db) async {
    return _get(db, _currencyKey, 'SDG');
  }

  @override
  Future<void> setCurrency(DatabaseExecutor db, String currency) async {
    // العملة ثابتة SDG في v1 — لا عملات أخرى ولا أسعار صرف.
    if (currency != 'SDG') {
      throw ArgumentError('العملة ثابتة جنيه سوداني (SDG) في هذه النسخة');
    }
    await _set(db, _currencyKey, currency);
  }

  Future<String> _get(
    DatabaseExecutor db,
    String key,
    String fallback,
  ) async {
    final rows = await db.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return fallback;
    return rows.first['value'] as String;
  }

  Future<void> _set(DatabaseExecutor db, String key, String value) async {
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
