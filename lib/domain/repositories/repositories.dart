import 'package:sqflite/sqflite.dart';

import '../entities/day_summary.dart';
import '../entities/item.dart';
import '../entities/ledger_entry.dart';
import '../entities/sale_group_summary.dart';

/// واجهات المستودعات (طبقة المجال).
///
/// كل الطرق تستقبل [DatabaseExecutor] (قاعدة بيانات أو معاملة) حتى تُنفَّذ
/// العمليات المالية داخل معاملة واحدة.
/// طبقة المجال لا تعرف شيئًا عن sqflite إلا هذا النوع المجرد للمنفّذ.

/// الأصناف — بيانات ثابتة، ليست رصيدًا (المخزون يُحسب من السجل).
abstract class ItemRepository {
  Future<Item> create(DatabaseExecutor db, Item item);

  Future<Item?> getById(DatabaseExecutor db, String id);

  /// الأصناف النشطة افتراضيًا؛ [includeInactive] يشمل المحذوفة ناعمًا.
  Future<List<Item>> list(
    DatabaseExecutor db, {
    bool includeInactive = false,
  });

  /// بحث عربي: مطابقة تامة على الاسم المطبَّع أولًا، ثم البادئة،
  /// ثم الاحتواء، ثم المرادفات. الأصناف النشطة فقط.
  Future<List<Item>> search(DatabaseExecutor db, String query);

  Future<void> update(DatabaseExecutor db, Item item);

  /// حذف ناعم — لا حذف نهائي لصنف له حركات.
  Future<void> deactivate(DatabaseExecutor db, String id);

  /// مخزون صنف بالملي-وحدات — يُحسب من السجل، لا من عمود مخزَّن.
  Future<int> stockForItem(DatabaseExecutor db, String itemId);

  /// أرصدة كل الأصناف في استعلام تجميعي واحد (لا استعلام لكل صنف — N+1).
  /// الأصناف بلا حركات لا تظهر في الخريطة (رصيدها صفر ضمنيًا).
  Future<Map<String, int>> allStocks(DatabaseExecutor db);

  /// الأصناف الناقصة (المخزون ≤ حد التنبيه) مع أرصدتها — استعلام واحد.
  Future<List<(Item, int)>> lowStockItems(DatabaseExecutor db);
}

/// سجل الحركات — مصدر الحقيقة الوحيد.
abstract class LedgerRepository {
  Future<void> insert(DatabaseExecutor db, LedgerEntry entry);

  Future<LedgerEntry?> findByIdempotencyKey(
    DatabaseExecutor db,
    String idempotencyKey,
  );

  /// سطور مجموعة بيع واحدة (أو مرتجع/إلغاء مرتبط بها).
  Future<List<LedgerEntry>> entriesByGroup(
    DatabaseExecutor db,
    String saleGroupId,
  );

  Future<LedgerEntry?> getById(DatabaseExecutor db, String id);

  /// كل سطور السجل، الأقدم أولًا (للنسخ الاحتياطي — المرحلة 8).
  Future<List<LedgerEntry>> listAll(DatabaseExecutor db);

  /// مخزون صنف بالملي-وحدات — SUM من السجل.
  Future<int> stockForItem(DatabaseExecutor db, String itemId);

  /// أرصدة كل الأصناف في استعلام تجميعي واحد.
  Future<Map<String, int>> allStocks(DatabaseExecutor db);

  /// ملخص يوم كامل في استعلامين تجميعيين: الإيراد (قطاعي/جملة)،
  /// تكلفة البضاعة المباعة، المصروفات، عدد الأصناف والناقص.
  Future<DaySummary> daySummary(DatabaseExecutor db, DateTime day);

  /// أحدث سطور السجل مع أسماء أصنافها — استعلام واحد بـ JOIN.
  Future<List<(LedgerEntry, String?)>> recentEntries(
    DatabaseExecutor db, {
    int limit = 10,
  });

  /// مصروفات يوم معيّن، الأحدث أولًا (المرحلة 6: قائمة مصروفات اليوم).
  Future<List<LedgerEntry>> expensesForDay(
    DatabaseExecutor db,
    DateTime day,
  );

  /// سطور صنف واحد، الأحدث أولًا.
  Future<List<LedgerEntry>> entriesForItem(
    DatabaseExecutor db,
    String itemId, {
    int limit = 100,
  });

  /// مجموع الكميات المرتجعة/الملغاة لمجموعة بيع وصنف معيّن
  /// (لمنع إرجاع أكثر مما بيع).
  Future<int> reversedQuantityFor(
    DatabaseExecutor db,
    String saleGroupId,
    String itemId,
  );

  /// مجموع الكميات المرتجعة/الملغاة لسطر بيع واحد، بمطابقة
  /// (الصنف + نوع البيع + سعر السطر): سطران لنفس الصنف بسعرين
  /// مختلفين في المجموعة نفسها لهما متبقٍّ مستقل لكل منهما.
  /// (المرحلة 9 — إصلاح D1.)
  Future<int> reversedQuantityForLine(
    DatabaseExecutor db,
    String saleGroupId,
    String itemId,
    SaleType saleType,
    int unitPricePiasters,
  );

  /// أحدث مجموعات البيع (سلة = مجموعة)، الأحدث أولًا — لشاشة
  /// المرتجع/الإلغاء: كل مجموعة بسطورها والمُرتجع من كل سطر.
  /// (المرحلة 9 — عقد واجهة لوكيل العرض.)
  Future<List<SaleGroupSummary>> recentSaleGroups(
    DatabaseExecutor db, {
    int limit = 20,
  });
}

/// الإعدادات — مفتاح/قيمة (اسم الدكان، العملة).
abstract class SettingsRepository {
  Future<String> getShopName(DatabaseExecutor db);

  Future<void> setShopName(DatabaseExecutor db, String name);

  /// العملة — SDG افتراضيًا، وثابتة في v1 (لا عملات أخرى).
  Future<String> getCurrency(DatabaseExecutor db);

  Future<void> setCurrency(DatabaseExecutor db, String currency);
}

/// مرادفات البحث — آلية جاهزة، بذرتها تُحدَّد في المرحلة 4
/// من أسماء أصناف الدكان الحقيقية (لا قائمة وهمية الآن).
abstract class SynonymRepository {
  /// إضافة مرادف (الكلمتان تُطبَّعان قبل الحفظ).
  Future<void> add(
    DatabaseExecutor db, {
    required String word,
    required String synonym,
  });

  /// مرادفات كلمة (مطبَّعة).
  Future<List<String>> synonymsFor(DatabaseExecutor db, String word);

  /// الكلمات التي كلمتُها مرادفٌ لها (الاتجاه العكسي).
  Future<List<String>> wordsHavingSynonym(
    DatabaseExecutor db,
    String synonym,
  );

  /// كل أزواج المرادفات (للنسخ الاحتياطي — المرحلة 8).
  Future<List<(String word, String synonym)>> listAll(
    DatabaseExecutor db,
  );
}
