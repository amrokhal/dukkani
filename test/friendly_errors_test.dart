import 'dart:io';

import 'package:dukkani/core/errors.dart';
import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/data/repositories/ledger_repository_impl.dart';
import 'package:dukkani/domain/entities/day_summary.dart';
import 'package:dukkani/domain/usecases/backup_usecase.dart';
import 'package:dukkani/l10n/strings_ar.dart';
import 'package:dukkani/presentation/app.dart';
import 'package:dukkani/presentation/errors/friendly_errors.dart';
import 'package:dukkani/presentation/providers/providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

/// مستودع يرمي خطأ قاعدة بيانات تقنيًا عند طلب ملخص اليوم —
/// لاختبار أن الواجهة تعرض رسالة عربية لا النص التقني.
/// الخطأ حقيقي من استعلام على جدول غير موجود (لا بناء يدوي
/// لاستثناء مجرّد).
class _ThrowingLedgerRepository extends SqfliteLedgerRepository {
  @override
  Future<DaySummary> daySummary(DatabaseExecutor db, DateTime day) async {
    await db.rawQuery('SELECT * FROM __missing_table__');
    throw StateError('unreachable');
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('friendlyErrorMessage — وحدة', () {
    test('رسائل استثناءات المجال العربية تُعرض كما هي', () {
      expect(
        friendlyErrorMessage(
          const InvalidInputException('الكمية أكبر من المتبقي من البيع'),
        ),
        'الكمية أكبر من المتبقي من البيع',
      );
      expect(
        friendlyErrorMessage(
          const NotFoundException('الصنف غير موجود'),
        ),
        'الصنف غير موجود',
      );
      expect(
        friendlyErrorMessage(
          const InsufficientStockException(
            'الكمية أكبر من الموجود',
            currentStockMilli: 0,
          ),
        ),
        'الكمية أكبر من الموجود',
      );
    });

    test('خطأ قاعدة البيانات يُترجم لرسالة عامة عربية', () async {
      // خطأ حقيقي من استعلام على جدول غير موجود.
      final db = (await openMemoryDb());
      addTearDown(db.close);
      Object? caught;
      try {
        await db.rawQuery('SELECT * FROM __missing_table__');
      } catch (e) {
        caught = e;
      }
      expect(caught, isA<DatabaseException>());
      expect(friendlyErrorMessage(caught!), StringsAr.databaseError);
    });

    test('خطأ النسخة الاحتياطية يُترجم حسب نوع الخلل', () {
      expect(
        friendlyErrorMessage(
          const BackupFormatException(BackupFormatKind.unsupportedVersion),
        ),
        StringsAr.backupUnsupportedVersion,
      );
      expect(
        friendlyErrorMessage(
          const BackupFormatException(BackupFormatKind.corruptData),
        ),
        StringsAr.backupCorrupt,
      );
      expect(
        friendlyErrorMessage(
          const BackupFormatException(BackupFormatKind.notArchive),
        ),
        StringsAr.backupInvalidFile,
      );
    });

    test('خطأ الملفات يُترجم لرسالة تخزين عربية', () {
      expect(
        friendlyErrorMessage(
          FileSystemException('No space left on device', '/tmp/x'),
        ),
        StringsAr.storageError,
      );
    });

    test('أي خطأ آخر يُترجم لرسالة عامة عربية', () {
      expect(
        friendlyErrorMessage(StateError('unexpected')),
        StringsAr.genericError,
      );
      expect(
        friendlyErrorMessage(Exception('boom')),
        StringsAr.genericError,
      );
    });
  });

  testWidgets(
      'خطأ تقني في الداش بورد يظهر عربيًا بلا نص إنجليزي تقني',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final db = (await tester.runAsync(openMemoryDb))!;
    addTearDown(db.close);
    await tester.pumpWidget(
      DukkaniApp(
        database: db,
        overrides: [
          ledgerRepositoryProvider
              .overrideWithValue(_ThrowingLedgerRepository()),
        ],
      ),
    );
    await flushRealAsyncChain(tester, steps: 8);
    await tester.pumpAndSettle();

    expect(find.text(StringsAr.loadDashboardFailed), findsOneWidget);
    expect(find.text(StringsAr.databaseError), findsOneWidget);
    // لا أثر للنص التقني على الشاشة.
    expect(find.textContaining('DatabaseException'), findsNothing);
    expect(find.textContaining('no such table'), findsNothing);
    expect(find.textContaining('ledger_entries'), findsNothing);
  });

  testWidgets('بوابة الإقلاع نفسها لا تستخدم هذه الدالة', (tester) async {
    // ضمانة: عرض بوابة التشغيل التشخيصي مقصود ولم يتغير —
    // خطأ فتح القاعدة يظهر نصه الخام مع زر إعادة محاولة.
    await tester.pumpWidget(
      StartupGate(openDatabase: () async {
        final db = await openMemoryDb();
        // استعلام خاطئ يرمي DatabaseException حقيقيًا.
        await db.rawQuery('SELECT * FROM __missing_table__');
        return db;
      }),
    );
    await flushRealAsyncChain(tester);
    await tester.pump();
    expect(find.text(StringsAr.startupFailed), findsOneWidget);
    expect(find.textContaining('DatabaseException'), findsOneWidget);
  });
}
