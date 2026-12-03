import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../data/repositories/item_repository_impl.dart';
import '../../data/repositories/ledger_repository_impl.dart';
import '../../data/repositories/settings_repository_impl.dart';
import '../../data/repositories/synonym_repository_impl.dart';
import '../../domain/entities/sale_group_summary.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/usecases/add_item_usecase.dart';
import '../../domain/usecases/backup_usecase.dart';
import '../../domain/usecases/record_purchase_usecase.dart';
import '../../domain/usecases/record_expense_usecase.dart';
import '../../domain/usecases/record_reversal_usecase.dart';
import '../../domain/usecases/record_sale_usecase.dart';
import '../../domain/usecases/record_stocktake_usecase.dart';

/// قاعدة البيانات — توفّرها بوابة الإقلاع (أو الاختبارات بقاعدة
/// في الذاكرة). أي استخدام لها قبل التوفير خطأ برمجي يُكشف فورًا.
final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError(
    'databaseProvider must be overridden by the StartupGate',
  ),
);

/// مستودعات طبقة البيانات (المرحلة 3) — تُبنى فوق قاعدة البيانات
/// الموفَّرة، وتُشاركها كل الشاشات وحالات الاستخدام.
final itemRepositoryProvider = Provider<ItemRepository>(
  (ref) => SqfliteItemRepository(),
);

final ledgerRepositoryProvider = Provider<LedgerRepository>(
  (ref) => SqfliteLedgerRepository(),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SqfliteSettingsRepository(),
);

final synonymRepositoryProvider = Provider<SynonymRepository>(
  (ref) => SqfliteSynonymRepository(),
);

/// حالات الاستخدام (المرحلة 4) — تُبنى فوق المستودعات نفسها.
final addItemUseCaseProvider = Provider<AddItemUseCase>(
  (ref) => AddItemUseCase(
    ref.read(itemRepositoryProvider),
    ref.read(ledgerRepositoryProvider),
  ),
);

final recordPurchaseUseCaseProvider = Provider<RecordPurchaseUseCase>(
  (ref) => RecordPurchaseUseCase(
    ref.read(itemRepositoryProvider),
    ref.read(ledgerRepositoryProvider),
  ),
);

/// حالات الاستخدام (المرحلة 5) — تسجيل البيع.
final recordSaleUseCaseProvider = Provider<RecordSaleUseCase>(
  (ref) => RecordSaleUseCase(
    ref.read(itemRepositoryProvider),
    ref.read(ledgerRepositoryProvider),
  ),
);

/// حالات الاستخدام (المرحلة 6) — تسجيل المصروف.
final recordExpenseUseCaseProvider = Provider<RecordExpenseUseCase>(
  (ref) => RecordExpenseUseCase(
    ref.read(ledgerRepositoryProvider),
  ),
);

/// حالات الاستخدام (المرحلة 7) — تسجيل الجرد.
final recordStocktakeUseCaseProvider = Provider<RecordStocktakeUseCase>(
  (ref) => RecordStocktakeUseCase(
    ref.read(itemRepositoryProvider),
    ref.read(ledgerRepositoryProvider),
  ),
);

/// حالات الاستخدام (المرحلة 9) — المرتجع وإلغاء البيع.
/// المنطق موجود من المرحلة 5؛ هنا فقط يُوصَل بالواجهة.
final recordReversalUseCaseProvider = Provider<RecordReversalUseCase>(
  (ref) => RecordReversalUseCase(
    ref.read(ledgerRepositoryProvider),
  ),
);

/// أحدث مجموعات البيع (المرحلة 9) — قائمة شاشة المرتجع.
/// تُحدَّث بـ `ref.invalidate` بعد كل إرجاع أو إلغاء ناجح.
final recentSaleGroupsProvider =
    FutureProvider<List<SaleGroupSummary>>((ref) async {
  final db = ref.read(databaseProvider);
  final ledger = ref.read(ledgerRepositoryProvider);
  return ledger.recentSaleGroups(db);
});

/// حالات الاستخدام (المرحلة 8) — النسخ الاحتياطي (تصدير واستيراد).
final backupUseCaseProvider = Provider<BackupUseCase>(
  (ref) => BackupUseCase(
    ref.read(itemRepositoryProvider),
    ref.read(ledgerRepositoryProvider),
    ref.read(settingsRepositoryProvider),
    ref.read(synonymRepositoryProvider),
  ),
);

/// اسم الدكان — يُحفظ نهائيًا في جدول `settings` (المرحلة 3)،
/// ويُحمَّل عند الإقلاع في `DukkaniApp`، وعند فتح شاشة الإعدادات.
final shopNameProvider = StateProvider<String>((ref) => '');
