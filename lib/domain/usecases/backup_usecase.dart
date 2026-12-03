import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqflite/sqflite.dart';

import '../entities/item.dart';
import '../entities/ledger_entry.dart';
import '../repositories/repositories.dart';

/// نوع الخطأ في ملف النسخة الاحتياطية — الواجهة تترجمه
/// لنص عربي مفهوم للتاجر (لا نص إنجليزي على الشاشة).
enum BackupFormatKind {
  /// ليس ملف ZIP أصلًا.
  notArchive,

  /// ZIP لكن بلا ملف `backup.json` بداخله.
  notBackupFile,

  /// ملف نسخة من تطبيق آخر (ليس «دكاني»).
  wrongApp,

  /// رقم إصدار ملف غير مدعوم.
  unsupportedVersion,

  /// JSON تالف أو حقول ناقصة/بأنواع خاطئة.
  corruptData,
}

/// خطأ في ملف النسخة الاحتياطية.
class BackupFormatException implements Exception {
  const BackupFormatException(this.kind);

  final BackupFormatKind kind;

  @override
  String toString() => 'BackupFormatException($kind)';
}

/// نتيجة استعادة ناجحة — عدّادات ما أُعيد فعلًا وما تُخطّي
/// لأنه موجود أصلًا (الدمج لا يكرر سطور السجل أبدًا).
class BackupImportResult {
  const BackupImportResult({
    required this.itemsImported,
    required this.entriesImported,
    required this.entriesSkipped,
    required this.settingsRestored,
  });

  /// عدد الأصناف المُعادة (إدراج أو تحديث بالمعرّف نفسه).
  final int itemsImported;

  /// عدد سطور السجل المُعادة فعلًا.
  final int entriesImported;

  /// عدد سطور السجل الموجودة أصلًا فتُخطّيت (بلا تكرار).
  final int entriesSkipped;

  /// صحيح إن احتوى الملف إعدادات فاستُعيدت.
  final bool settingsRestored;
}

/// النسخ الاحتياطي — تصدير واستيراد (المرحلة 8).
///
/// ملف واحد مضغوط (ZIP) يحوي `backup.json` بترويسة فيها
/// `version` و`app` و`created_at`، والجداول الأربعة كاملة
/// (الأصناف — حتى المحذوفة ناعمًا — والسجل والإعدادات والمرادفات).
/// بلا تشفير في v1 (بلا كلمة مرور — التطبيق بلا كلمات مرور أصلًا).
///
/// الاستعادة **دمج** دائمًا: الأصناف تُدرج أو تُحدَّث بالمعرّف،
/// وسطور السجل تُتخطّى إن كان مفتاح منع التكرار موجودًا،
/// والإعدادات تُستبدل — ولا تُمسح قاعدة البيانات أولًا أبدًا.
/// الاستعادة كلها في معاملة واحدة: إما تنجح كلها أو لا شيء.
/// صنف محلي أحدث من نسخة الاحتياط يُحفظ ولا تُكتب فوقه النسخة
/// (D4)، و`name_normalized` يُعاد حسابه من الاسم عند الاستيراد
/// (D14)، وسطور السجل المخالفة لثوابت الأعمال ترفض الملف كله (D3).
class BackupUseCase {
  BackupUseCase(
    this._items,
    this._ledger,
    this._settings,
    this._synonyms,
  );

  static const _fileName = 'backup.json';
  static const _appId = 'dukkani';
  static const _formatVersion = 1;

  final ItemRepository _items;
  final LedgerRepository _ledger;
  final SettingsRepository _settings;
  final SynonymRepository _synonyms;

  /// ينتج بايتات ملف ZIP للنسخة الاحتياطية.
  ///
  /// القراءات الأربع في معاملة واحدة لالتقاط لقطة متسقة
  /// (إصلاح D17): بلا معاملة قد تتغير البيانات بين قراءة
  /// جدول وآخر فينتج ملف مختلط من لحظتين.
  Future<Uint8List> exportBackup(Database db) async {
    return db.transaction((txn) async {
      final items = await _items.list(txn, includeInactive: true);
      final entries = await _ledger.listAll(txn);
      final shopName = await _settings.getShopName(txn);
      final currency = await _settings.getCurrency(txn);
      final synonyms = await _synonyms.listAll(txn);

      final payload = <String, Object?>{
        'version': _formatVersion,
        'app': _appId,
        'created_at': DateTime.now().toIso8601String(),
        'items': [for (final item in items) item.toMap()],
        'ledger_entries': [for (final entry in entries) entry.toMap()],
        'settings': {'shop_name': shopName, 'currency': currency},
        'synonyms': [
          for (final pair in synonyms)
            {'word': pair.$1, 'synonym': pair.$2},
        ],
      };

      final json = jsonEncode(payload);
      final jsonBytes = utf8.encode(json);
      final archive = Archive()
        ..addFile(
          // الحجم بعدد البايتات لا الأحرف: النص فيه عربي
          // (بايتان للحرف) فـ `json.length` أصغر من البايتات
          // الفعلية ويكسر الترويسة عند فك الضغط.
          ArchiveFile(_fileName, jsonBytes.length, jsonBytes),
        );
      final encoded = ZipEncoder().encode(archive);
      return Uint8List.fromList(encoded);
    });
  }

  /// يستعيد نسخة من بايتات ملف ZIP — دمج في معاملة واحدة.
  /// يرمي [BackupFormatException] إن لم يكن الملف نسخة صالحة.
  Future<BackupImportResult> importBackup(
    Database db,
    Uint8List bytes,
  ) async {
    final data = _decodeBackup(bytes);
    final items = _parseItems(data);
    final entries = _parseEntries(data);
    final settings = _parseSettings(data);
    final synonyms = _parseSynonyms(data);

    // العملة ثابتة SDG في v1 — ملف بعملة أخرى مرفوض كملف فاسد
    // (إصلاح D18)، قبل أي كتابة.
    final currencyRaw = settings['currency'];
    if (currencyRaw is String &&
        currencyRaw.isNotEmpty &&
        currencyRaw != 'SDG') {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }

    var itemsImported = 0;
    var entriesImported = 0;
    var entriesSkipped = 0;
    var settingsRestored = false;

    await db.transaction((txn) async {
      for (final rawItem in items) {
        // يُعاد حساب `name_normalized` من الاسم دائمًا — لا ثقة
        // بالمخزّن في الملف (إصلاح D14).
        final item = rawItem.copyWith(name: rawItem.name);
        final existing = await _items.getById(txn, item.id);
        if (existing == null) {
          await _items.create(txn, item);
          itemsImported++;
        } else if (existing.updatedAt.compareTo(item.updatedAt) > 0) {
          // نسخة محلية أحدث من نسخة الاحتياط: تُحفظ المحلية
          // ويُتخطى هذا الصنف (إصلاح D4) — ولا يُعدّ مستوردًا.
          continue;
        } else {
          await _items.update(txn, item);
          itemsImported++;
        }
      }
      // ثوابت الأعمال في سطور السجل تُتحقق قبل أي إدراج:
      // أي سطر مخالف يرفض الملف كله (إصلاح D3).
      await _validateEntries(txn, entries);
      for (final entry in entries) {
        final existing = await _ledger.findByIdempotencyKey(
          txn,
          entry.idempotencyKey,
        );
        if (existing != null) {
          entriesSkipped++;
          continue;
        }
        await _ledger.insert(txn, entry);
        entriesImported++;
      }
      final shopName = settings['shop_name'];
      if (shopName is String) {
        await _settings.setShopName(txn, shopName);
        settingsRestored = true;
      }
      final currency = settings['currency'];
      if (currency is String && currency.isNotEmpty) {
        await _settings.setCurrency(txn, currency);
        settingsRestored = true;
      }
      for (final pair in synonyms) {
        await _synonyms.add(txn, word: pair.$1, synonym: pair.$2);
      }
    });

    return BackupImportResult(
      itemsImported: itemsImported,
      entriesImported: entriesImported,
      entriesSkipped: entriesSkipped,
      settingsRestored: settingsRestored,
    );
  }

  /// يفكّ ZIP ويعيد خريطة JSON بعد التحقق من الترويسة.
  Map<String, Object?> _decodeBackup(Uint8List bytes) {
    // مفكك ZIP متساهل: بايتات عشوائية بلا توقيع ZIP تعيد
    // أرشيفًا فارغًا بلا خطأ — فنتحقق من التوقيع أولًا.
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      throw const BackupFormatException(BackupFormatKind.notArchive);
    }
    late final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw const BackupFormatException(BackupFormatKind.notArchive);
    }
    final file = archive.findFile(_fileName);
    if (file == null) {
      throw const BackupFormatException(BackupFormatKind.notBackupFile);
    }
    late final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(file.content as List<int>));
    } catch (_) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
    if (decoded is! Map<String, Object?>) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
    if (decoded['app'] != _appId) {
      throw const BackupFormatException(BackupFormatKind.wrongApp);
    }
    final version = decoded['version'];
    if (version is! int) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
    if (version != _formatVersion) {
      throw const BackupFormatException(
        BackupFormatKind.unsupportedVersion,
      );
    }
    return decoded;
  }

  List<Item> _parseItems(Map<String, Object?> data) {
    final raw = data['items'];
    if (raw is! List) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
    try {
      return [
        for (final row in raw)
          Item.fromMap(row as Map<String, Object?>),
      ];
    } catch (_) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
  }

  List<LedgerEntry> _parseEntries(Map<String, Object?> data) {
    final raw = data['ledger_entries'];
    if (raw is! List) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
    try {
      return [
        for (final row in raw)
          LedgerEntry.fromMap(row as Map<String, Object?>),
      ];
    } catch (_) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
  }

  /// يتحقق من ثوابت الأعمال في سطور السجل قبل إدراج أي منها.
  /// أي سطر مخالف يرفض الملف كله بـ [BackupFormatException]
  /// (لا `DatabaseException` خام تتجاوز معالجة «ملف فاسد»).
  /// تُستدعى داخل معاملة الاستيراد — بعد استيراد الأصناف —
  /// فيرتدّ كل شيء عند الرفض.
  Future<void> _validateEntries(
    DatabaseExecutor txn,
    List<LedgerEntry> entries,
  ) async {
    const corrupt =
        BackupFormatException(BackupFormatKind.corruptData);
    final seenIds = <String>{};
    final seenKeys = <String>{};
    for (final entry in entries) {
      // معرّف أو مفتاح مكرر داخل الملف نفسه.
      if (!seenIds.add(entry.id) || !seenKeys.add(entry.idempotencyKey)) {
        throw corrupt;
      }
      final quantity = entry.quantityMilli;
      final price = entry.unitPricePiasters;
      if (price != null && price < 0) throw corrupt;
      switch (entry.kind) {
        case LedgerKind.sale:
          // البيع كميته سالبة، وله صنف.
          if (quantity == null || quantity >= 0) throw corrupt;
          if (entry.itemId == null) throw corrupt;
        case LedgerKind.return_:
        case LedgerKind.cancel:
          // المرتجع/الإلغاء كميته موجبة، وله صنف.
          if (quantity == null || quantity <= 0) throw corrupt;
          if (entry.itemId == null) throw corrupt;
        case LedgerKind.purchase:
          // الشراء كميته موجبة، وله صنف.
          if (quantity == null || quantity <= 0) throw corrupt;
          if (entry.itemId == null) throw corrupt;
        case LedgerKind.stocktake:
          // الجرد إجماليه 0، وله صنف وكمية (قد تكون صفرًا).
          if (entry.lineTotalPiasters != 0) throw corrupt;
          if (quantity == null) throw corrupt;
          if (entry.itemId == null) throw corrupt;
        case LedgerKind.expense:
          // المصروف بلا صنف ولا كمية.
          if (entry.itemId != null) throw corrupt;
          if (quantity != null) throw corrupt;
      }
      // الصنف المُشار إليه موجود (بعد استيراد أصناف الملف).
      final itemId = entry.itemId;
      if (itemId != null) {
        final item = await _items.getById(txn, itemId);
        if (item == null) throw corrupt;
      }
      // معرّف موجود أصلًا بمفتاح عدم تكرار مختلف: ملف متناقض.
      // (نفس المفتاح = إعادة استيراد مشروعة تُتخطى لاحقًا.)
      final byId = await _ledger.getById(txn, entry.id);
      if (byId != null && byId.idempotencyKey != entry.idempotencyKey) {
        throw corrupt;
      }
    }
  }

  Map<String, Object?> _parseSettings(Map<String, Object?> data) {
    final raw = data['settings'];
    if (raw == null) return {};
    if (raw is! Map<String, Object?>) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
    return raw;
  }

  List<(String, String)> _parseSynonyms(Map<String, Object?> data) {
    final raw = data['synonyms'];
    if (raw == null) return [];
    if (raw is! List) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
    try {
      return [
        for (final row in raw)
          (
            (row as Map<String, Object?>)['word'] as String,
            row['synonym'] as String,
          ),
      ];
    } catch (_) {
      throw const BackupFormatException(BackupFormatKind.corruptData);
    }
  }
}
