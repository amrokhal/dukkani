import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../domain/usecases/backup_usecase.dart';
import '../../l10n/strings_ar.dart';

/// ترجمة أي خطأ إلى رسالة عربية بسيطة يفهمها التاجر.
///
/// القاعدة: لا يظهر نص إنجليزي تقني (مثل `DatabaseException`)
/// على الشاشة أبدًا.
///
/// - أخطاء المجال العربية ([DukkaniException] — ومنها
///   [InvalidInputException] و[NotFoundException]) تُعرض كما هي،
///   فرسائلها مكتوبة أصلًا بلغة التاجر.
/// - [BackupFormatException] يُترجم حسب نوع الخلل في الملف.
/// - [DatabaseException] → رسالة قاعدة بيانات عامة.
/// - [FileSystemException] → رسالة تخزين عامة.
/// - أي شيء آخر → رسالة عامة.
String friendlyErrorMessage(Object error) {
  if (error is DukkaniException) {
    return error.message;
  }
  if (error is BackupFormatException) {
    return switch (error.kind) {
      BackupFormatKind.unsupportedVersion =>
        StringsAr.backupUnsupportedVersion,
      BackupFormatKind.corruptData => StringsAr.backupCorrupt,
      _ => StringsAr.backupInvalidFile,
    };
  }
  if (error is DatabaseException) {
    return StringsAr.databaseError;
  }
  if (error is FileSystemException) {
    return StringsAr.storageError;
  }
  return StringsAr.genericError;
}
