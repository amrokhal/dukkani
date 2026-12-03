import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/money.dart';
import '../../core/quantity.dart';
import '../../domain/entities/day_summary.dart';
import '../../domain/entities/item.dart';
import '../../domain/entities/ledger_entry.dart';
import '../../domain/repositories/repositories.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';

/// الداش بورد — أول شاشة تفتح (المرحلة 6: الأرقام الحقيقية).
///
/// كل رقم يُحسب من السجل في كل مرة (لا قيمة مخزَّنة):
/// مبيعات اليوم (قطاعي/جملة)، مصروفات اليوم، صافي الربح
/// (إيراد − تكلفة − مصروفات، و«—» إن كانت التكلفة غير معروفة)،
/// عدد الأصناف والناقص، تنبيهات الناقص، آخر الحركات، وأزرار
/// الوصول السريع السبعة. تقارير v1 = اليوم فقط (لا أسبوعي
/// ولا شهري ولا قيمة مخزون ولا أكثر مبيعًا — مؤجلة بقرار المستخدم).
///
/// الزر السابع «المرتجع» انحراف موثق عن الستة (المرحلة 9):
/// البرومبت يطلب واجهة مرتجع/إلغاء صراحةً، فلا بد من وصول
/// سريع إليها من الرئيسية.
///
/// عند العودة من أي شاشة يُعاد التحميل (فالبيع أو المصروف
/// الجديد يظهر فورًا)؛ إعادة التحميل تحافظ على المحتوى القديم
/// ولا تعرض مؤشر تحميل من جديد.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  /// قاعدة البيانات والمستودعات — تُلتقط في `initState` لأن `ref`
  /// لا يعمل داخل `dispose()`.
  late final Database _db;
  late final LedgerRepository _ledgerRepo;
  late final ItemRepository _itemsRepo;

  DaySummary? _summary;
  List<(LedgerEntry, String?)> _movements = [];
  List<(Item, int)> _lowItems = [];

  var _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _ledgerRepo = ref.read(ledgerRepositoryProvider);
    _itemsRepo = ref.read(itemRepositoryProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// تحميل ملخص اليوم + آخر الحركات + الناقص — كلها من السجل.
  /// مؤشر التحميل يظهر في التحميل الأول فقط؛ إعادة التحميل
  /// بعد العودة من شاشة تحافظ على الأرقام القديمة حتى تصل الجديدة.
  Future<void> _load() async {
    final firstLoad = _summary == null;
    if (firstLoad) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      // الاستعلامات الثلاثة مستقلة — متوازية لا متتالية.
      final results = await Future.wait([
        _ledgerRepo.daySummary(_db, DateTime.now()),
        _ledgerRepo.recentEntries(_db, limit: 6),
        _itemsRepo.lowStockItems(_db),
      ]);
      final summary = results[0] as DaySummary;
      final movements =
          results[1] as List<(LedgerEntry, String?)>;
      final lowItems = results[2] as List<(Item, int)>;
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _movements = movements;
        _lowItems = lowItems;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e);
        _loading = false;
      });
    }
  }

  /// حارس النقر المزدوج: ضغطة سريعة ثانية أثناء انتقال
  /// لم يكتمل بعد لا تدفع المسار مرتين.
  var _navigating = false;

  /// الذهاب لشاشة ثم إعادة التحميل عند العودة (ليظهر البيع
  /// أو المصروف الجديد فورًا في الأرقام).
  Future<void> _go(String route) async {
    if (_navigating) return;
    _navigating = true;
    try {
      await context.push(route);
    } finally {
      _navigating = false;
    }
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final shopName = ref.watch(shopNameProvider);
    final title = shopName.isEmpty ? StringsAr.appName : shopName;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: StringsAr.settings,
            onPressed: () => _go('/settings'),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text(StringsAr.loadingDashboard),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                StringsAr.loadDashboardFailed,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _load,
                child: const Text(StringsAr.retry),
              ),
            ],
          ),
        ),
      );
    }
    final summary = _summary!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SummaryCards(summary: summary),
          const SizedBox(height: 12),
          _CountsRow(summary: summary),
          // أزرار الوصول السريع فوق الأقسام — الوظيفة الأساسية
          // (البيع خاصة) يجب أن تكون ظاهرة بلا تمرير؛ آخر الحركات
          // والتنبيهات أقسام قراءة فقط فتأتي بعدها.
          const SizedBox(height: 16),
          _QuickButton(
            label: StringsAr.sale,
            icon: Icons.point_of_sale,
            onPressed: () => _go('/sale'),
          ),
          const SizedBox(height: 12),
          _QuickButton(
            label: StringsAr.itemsAndStock,
            icon: Icons.inventory_2_outlined,
            onPressed: () => _go('/items-stock'),
          ),
          const SizedBox(height: 12),
          _QuickButton(
            label: StringsAr.expenses,
            icon: Icons.money_off_outlined,
            onPressed: () => _go('/expenses'),
          ),
          const SizedBox(height: 12),
          _QuickButton(
            label: StringsAr.stocktake,
            icon: Icons.fact_check_outlined,
            onPressed: () => _go('/stocktake'),
          ),
          const SizedBox(height: 12),
          // المرحلة 8: التقارير والنسخ الاحتياطي زرّان هنا أيضًا —
          // التاجر يصل إليهما بضغطة واحدة من الرئيسية، بدل البحث
          // عنهما في الإعدادات (الإعدادات للاسم والعملة فقط).
          _QuickButton(
            label: StringsAr.reports,
            icon: Icons.assessment_outlined,
            onPressed: () => _go('/reports'),
          ),
          const SizedBox(height: 12),
          _QuickButton(
            label: StringsAr.backup,
            icon: Icons.backup_outlined,
            onPressed: () => _go('/backup'),
          ),
          const SizedBox(height: 12),
          // المرحلة 9: المرتجع زر سابع — البرومبت يطلب واجهة
          // مرتجع/إلغاء صراحةً (انحراف موثق عن الأزرار الستة).
          _QuickButton(
            label: StringsAr.returns,
            icon: Icons.undo_outlined,
            onPressed: () => _go('/returns'),
          ),
          if (_lowItems.isNotEmpty) ...[
            const SizedBox(height: 16),
            _LowStockAlerts(
              lowItems: _lowItems,
              onTap: () => _go('/items-stock'),
            ),
          ],
          const SizedBox(height: 16),
          _LastMovements(movements: _movements),
          if (summary.itemCount == 0) ...[
            const SizedBox(height: 16),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      StringsAr.dashboardEmptyTitle,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text(StringsAr.dashboardEmptyBody),
                    SizedBox(height: 8),
                    Text(StringsAr.dashboardEmptyHint),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryCards extends StatelessWidget {
  const _SummaryCards({required this.summary});

  final DaySummary summary;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _SummaryCard(
            label: StringsAr.todaySales,
            value: Money.formatPiasters(summary.revenuePiasters),
            // تقسيم الإيراد قطاعي/جملة تحت الرقم الكبير.
            sub:
                '${StringsAr.retailPriceLabel} '
                '${Money.formatPiasters(summary.retailRevenuePiasters)}'
                ' • ${StringsAr.wholesalePriceLabel} '
                '${Money.formatPiasters(summary.wholesaleRevenuePiasters)}',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SummaryCard(
            label: StringsAr.todayExpenses,
            value: Money.formatPiasters(summary.expensesPiasters),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _SummaryCard(
            label: StringsAr.todayNetProfit,
            // «—» إن كانت تكلفة أي بيع اليوم غير معروفة —
            // رقم ناقص أسوأ من بلا رقم.
            value: summary.netProfitPiasters == null
                ? StringsAr.noDataYet
                : Money.formatPiasters(summary.netProfitPiasters!),
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    this.sub,
  });

  final String label;
  final String value;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Column(
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (sub != null) ...[
              const SizedBox(height: 4),
              Text(
                sub!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CountsRow extends StatelessWidget {
  const _CountsRow({required this.summary});

  final DaySummary summary;

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    final lowCount = summary.lowStockCount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${StringsAr.itemCountLabel}: ${summary.itemCount}',
                style: const TextStyle(fontSize: 18),
              ),
            ),
            Expanded(
              child: Text(
                '${StringsAr.lowStock}: $lowCount',
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 18,
                  color: lowCount > 0 ? errorColor : null,
                  fontWeight:
                      lowCount > 0 ? FontWeight.bold : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LowStockAlerts extends StatelessWidget {
  const _LowStockAlerts({
    required this.lowItems,
    required this.onTap,
  });

  final List<(Item, int)> lowItems;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          StringsAr.lowStockAlertsTitle,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ...lowItems.map((record) {
          final item = record.$1;
          final stockMilli = record.$2;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(
                item.name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                // «المتبقي» لا «المخزون»: بطاقة الصنف في شاشة
                // الأصناف تقول «المخزون: 3 حبة» نفسها، والشاشتان
                // تتكدسان في مسار واحد فلا نصَّين متطابقين بينهما
                // (قاعدة المرحلة 5).
                '${StringsAr.remainingLabel}: '
                '${Quantity(stockMilli).formatWithUnit(item.unit)}',
                style: TextStyle(fontSize: 16, color: errorColor),
              ),
              onTap: onTap,
            ),
          );
        }),
      ],
    );
  }
}

class _LastMovements extends StatelessWidget {
  const _LastMovements({required this.movements});

  final List<(LedgerEntry, String?)> movements;

  /// عنوان سطر الحركة: نوعها + اسم الصنف أو وصف المصروف.
  String _titleOf((LedgerEntry, String?) record) {
    final entry = record.$1;
    final itemName = record.$2;
    switch (entry.kind) {
      case LedgerKind.sale:
        return '${StringsAr.movementSale} ${itemName ?? ''}'.trim();
      case LedgerKind.purchase:
        return '${StringsAr.movementPurchase} ${itemName ?? ''}'.trim();
      case LedgerKind.expense:
        return '${StringsAr.movementExpense}: ${entry.note ?? ''}';
      case LedgerKind.return_:
        return '${StringsAr.movementReturn} ${itemName ?? ''}'.trim();
      case LedgerKind.cancel:
        return '${StringsAr.movementCancel} ${itemName ?? ''}'.trim();
      case LedgerKind.stocktake:
        return '${StringsAr.movementStocktake} ${itemName ?? ''}'.trim();
    }
  }

  /// القيمة الظاهرة يمين السطر: مبلغ بإشارة، أو كمية، أو نتيجة جرد.
  String _trailingOf(LedgerEntry entry) {
    switch (entry.kind) {
      case LedgerKind.sale:
        // الإيراد موجب دائمًا هنا.
        return '+${Money.formatPiasters(entry.lineTotalPiasters)}';
      case LedgerKind.purchase:
        return '× ${Quantity(entry.quantityMilli ?? 0).format()}';
      case LedgerKind.expense:
      case LedgerKind.return_:
      case LedgerKind.cancel:
        return Money.formatPiasters(entry.lineTotalPiasters);
      case LedgerKind.stocktake:
        final qty = entry.quantityMilli ?? 0;
        if (qty == 0) return StringsAr.stocktakeMatch;
        if (qty < 0) {
          return StringsAr.stocktakeShortage(Quantity(-qty).format());
        }
        return StringsAr.stocktakeSurplus(Quantity(qty).format());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          StringsAr.lastMovementsTitle,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (movements.isEmpty)
          const Text(
            StringsAr.noMovementsYet,
            style: TextStyle(fontSize: 18),
          )
        else
          ...movements.map((record) {
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(
                  _titleOf(record),
                  style: const TextStyle(fontSize: 18),
                ),
                trailing: Text(
                  _trailingOf(record.$1),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _QuickButton extends StatelessWidget {
  const _QuickButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 28),
      label: Text(label),
      style: FilledButton.styleFrom(
        minimumSize: const Size(double.infinity, 64),
        alignment: Alignment.centerRight,
      ),
    );
  }
}
