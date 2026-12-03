import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../domain/usecases/backup_usecase.dart';
import '../../l10n/strings_ar.dart';
import '../providers/providers.dart';

/// النسخ الاحتياطي — زرّان فقط (المرحلة 8).
///
/// «عمل نسخة احتياطية» ينتج ملف ZIP واحدًا بكل البيانات
/// ويترك للتاجر اختيار مكانه (التنزيلات مثلًا)؛ و«استعادة
/// نسخة» يقرأ ملف ZIP ويعيده دمجًا — بلا مسح وبلا تكرار
/// (سطور السجل الموجودة أصلًا تُتخطّى). بلا حسابات ولا سيرفر.
///
/// اختيار الملف نفسه (حفظ/اختيار) عبر `file_picker`:
/// `saveFile` لاختيار المكان مع كتابة الملف، و`pickFiles`
/// لاختيار ملف الاستعادة. منتقي الملفات لا يُستدعى في
/// الاختبارات أبدًا (تُختبر حالة الاستخدام مباشرة) فلا
/// قنوات منصة في الاختبارات.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  /// قاعدة البيانات وحالة الاستخدام — تُلتقطان في `initState`
  /// لأن `ref` لا يعمل داخل `dispose()`.
  late final Database _db;
  late final BackupUseCase _backupUseCase;

  var _busy = false;
  String? _workingText;
  String? _successTitle;
  String? _successDetail;
  String? _error;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _backupUseCase = ref.read(backupUseCaseProvider);
  }

  /// اسم ملف النسخة — بتاريخ اليوم (أرقام غربية، بلا نص عربي).
  String _backupFileName() {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return 'dukkani-backup-${now.year}-$month-$day.zip';
  }

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _workingText = StringsAr.backupWorking;
      _successTitle = null;
      _successDetail = null;
      _error = null;
    });
    try {
      final bytes = await _backupUseCase.exportBackup(_db);
      final path = await FilePicker.platform.saveFile(
        dialogTitle: StringsAr.backupCreate,
        fileName: _backupFileName(),
        type: FileType.custom,
        allowedExtensions: ['zip'],
        bytes: bytes,
      );
      if (!mounted) return;
      if (path == null) {
        // ألغى التاجر اختيار المكان — بلا رسالة، بلا ضجيج.
        setState(() => _busy = false);
        return;
      }
      // النجاح لا يُعلن من مجرد رجوع مسار: الملف يجب أن يوجد
      // فعلًا وبحجم أكبر من صفر (قاعدة سكيل مراجعة الكود).
      // مسارا المنتقي (حفظ/اختيار) يحتاجان فحصًا على جهاز حقيقي.
      final savedFile = File(path);
      final savedOk =
          await savedFile.exists() &&
          (await savedFile.length()) > 0;
      if (!mounted) return;
      if (!savedOk) {
        setState(() {
          _busy = false;
          _error = StringsAr.backupSaveFailed;
        });
        return;
      }
      setState(() {
        _busy = false;
        _successTitle = StringsAr.backupSaved;
        _successDetail = StringsAr.backupSavedAt(path);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = StringsAr.backupFailed;
      });
      debugPrint('تعذّر إنشاء النسخة: $e');
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _workingText = StringsAr.backupRestoring;
      _successTitle = null;
      _successDetail = null;
      _error = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: StringsAr.backupRestore,
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: true,
      );
      if (!mounted) return;
      if (result == null) {
        // ألغى التاجر الاختيار — بلا رسالة، بلا ضجيج.
        setState(() => _busy = false);
        return;
      }
      final picked = result.files.single;
      // بلا بايتات وبلا مسار لا يُقرأ شيء — رسالة عربية بلا انهيار
      // (Null check كان ينهار هنا). مسار المنتقي يحتاج فحصًا
      // على جهاز حقيقي.
      if (picked.bytes == null && picked.path == null) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = StringsAr.backupReadFailed;
        });
        return;
      }
      late final Uint8List bytes;
      try {
        bytes = picked.bytes ??
            await File(picked.path!).readAsBytes();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = StringsAr.backupReadFailed;
        });
        debugPrint('تعذّرت قراءة ملف النسخة: $e');
        return;
      }
      final importResult = await _backupUseCase.importBackup(_db, bytes);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _successTitle = StringsAr.backupRestored;
        _successDetail = StringsAr.backupRestoredCounts(
          importResult.itemsImported,
          importResult.entriesImported,
        );
      });
    } on BackupFormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (e.kind) {
          BackupFormatKind.unsupportedVersion =>
            StringsAr.backupUnsupportedVersion,
          BackupFormatKind.corruptData => StringsAr.backupCorrupt,
          _ => StringsAr.backupInvalidFile,
        };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = StringsAr.backupRestoreFailed;
      });
      debugPrint('تعذّرت استعادة النسخة: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.backup)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              StringsAr.backupExplanation,
              style: TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : _export,
              icon: const Icon(Icons.backup_outlined, size: 28),
              label: const Text(StringsAr.backupCreate),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 64),
                alignment: Alignment.centerRight,
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _busy ? null : _restore,
              icon: const Icon(Icons.restore_outlined, size: 28),
              label: const Text(StringsAr.backupRestore),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 64),
                alignment: Alignment.centerRight,
              ),
            ),
            if (_busy) ...[
              const SizedBox(height: 24),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 12),
              Text(
                _workingText ?? '',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
            ],
            if (_successTitle != null) ...[
              const SizedBox(height: 24),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _successTitle!,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_successDetail != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _successDetail!,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 24),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, color: errorColor),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
