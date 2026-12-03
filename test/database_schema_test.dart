import 'package:dukkani/core/database/schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  late Database db;

  setUp(() async {
    db = await openMemoryDb();
  });

  tearDown(() async {
    await db.close();
  });

  test('الجداول الأربعة موجودة', () async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    );
    final names = rows.map((r) => r['name'] as String).toSet();
    expect(names, containsAll(Schema.tableNames));
    expect(names.length, Schema.tableNames.length);
  });

  test('بذرة الإعدادات: العملة SDG واسم دكان فارغ', () async {
    final rows = await db.query('settings');
    final map = {
      for (final r in rows) r['key'] as String: r['value'] as String,
    };
    expect(map['currency'], 'SDG');
    expect(map['shop_name'], '');
  });

  test('المفاتيح الخارجية مفعّلة: سطر بصنف غير موجود يُرفض', () async {
    expect(
      () => db.insert('ledger_entries', {
        'id': 'x1',
        'idempotency_key': 'k1',
        'item_id': 'no-such-item',
        'kind': 'sale',
        'quantity_milli': -1000,
        'line_total_piasters': 100,
        'created_at': DateTime.now().toIso8601String(),
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('مفتاح عدم التكرار فريد: نفس المفتاح مرتين يُرفض', () async {
    final entry = {
      'id': 'x1',
      'idempotency_key': 'dup-key',
      'kind': 'expense',
      'line_total_piasters': -500,
      'created_at': DateTime.now().toIso8601String(),
    };
    await db.insert('ledger_entries', entry);
    expect(
      () => db.insert('ledger_entries', {...entry, 'id': 'x2'}),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('قيود CHECK: سعر سالب ونوع سطر غير معروف يُرفضان', () async {
    final now = DateTime.now().toIso8601String();
    expect(
      () => db.insert('items', {
        'id': 'bad-price',
        'name': 'صنف',
        'name_normalized': 'صنف',
        'retail_price_piasters': -5,
        'created_at': now,
        'updated_at': now,
      }),
      throwsA(isA<DatabaseException>()),
    );
    expect(
      () => db.insert('ledger_entries', {
        'id': 'bad-kind',
        'idempotency_key': 'k-bad-kind',
        'kind': 'bogus',
        'line_total_piasters': 0,
        'created_at': now,
      }),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('افتراضيات الصنف: الوحدة حبة وحد التنبيه 5 وحدات', () async {
    final now = DateTime.now().toIso8601String();
    await db.insert('items', {
      'id': 'defaults',
      'name': 'سكر',
      'name_normalized': 'سكر',
      'retail_price_piasters': 5000,
      'created_at': now,
      'updated_at': now,
    });
    final row = (await db.query(
      'items',
      where: 'id = ?',
      whereArgs: ['defaults'],
    ))
        .first;
    expect(row['unit'], 'حبة');
    expect(row['alert_threshold_milli'], 5000);
    expect(row['is_active'], 1);
    expect(row['wholesale_price_piasters'], isNull);
    expect(row['cost_price_piasters'], isNull);
  });
}
