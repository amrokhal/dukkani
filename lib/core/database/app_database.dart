import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'schema.dart';

/// فتح قاعدة بيانات دكاني وإنشاؤها عند أول تشغيل.
///
/// - الملف: `dukkani.db` في مجلد مستندات التطبيق.
/// - الإصدار 1 = المخطط الكامل (`Schema.createStatements`) في `onCreate`،
///   مع بذرة الإعدادات: العملة SDG واسم دكان فارغ.
/// - أي تغيير لاحق يكون هجرة مرقّمة في `Schema.migrations` تُطبَّق
///   في `onUpgrade` — لا حذف ولا إعادة إنشاء لقاعدة مثبتة.
/// - المفاتيح الخارجية مفعّلة (`PRAGMA foreign_keys = ON`).
///
/// للاختبارات: مرّر [factory] (مثال: `databaseFactoryFfi`) و[path]
/// (مثال: `inMemoryDatabasePath`) لفتح قاعدة بيانات في الذاكرة،
/// كما في DAYN.
class AppDatabase {
  AppDatabase._();

  static const String fileName = 'dukkani.db';
  static const int schemaVersion = 1;

  static Future<Database> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await getDatabasesPath(), fileName);
    return dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          for (final statement in Schema.createStatements) {
            await db.execute(statement);
          }
          // بذرة الإعدادات: العملة SDG، واسم الدكان فارغ
          // (الواجهة تعرض «دكاني» بديلًا).
          await db.insert('settings', {
            'key': 'currency',
            'value': 'SDG',
          });
          await db.insert('settings', {
            'key': 'shop_name',
            'value': '',
          });
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          for (var v = oldVersion + 1; v <= newVersion; v++) {
            final statements = Schema.migrations[v];
            if (statements == null) continue;
            for (final statement in statements) {
              await db.execute(statement);
            }
          }
        },
      ),
    );
  }
}
