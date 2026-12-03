import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/money.dart';
import '../../domain/entities/ledger_entry.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/usecases/record_expense_usecase.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';

/// المصروفات — شاشة واحدة: تسجيل مصروف + قائمة مصروفات اليوم فقط.
///
/// وظيفة واحدة: التاجر يكتب المبلغ ووصفًا قصيرًا ويسجّل؛ التاريخ
/// اليوم تلقائيًا (لا خانة تاريخ في v1 — البرومبت §6). القائمة
/// مصروفات اليوم فقط (لا شهري ولا تفصيلي — قرار v1).
/// بلا صور وبلا بيع آجل — المصروف مبلغ خرج من الدكان فقط.
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  late final TextEditingController _amountController;
  late final TextEditingController _descriptionController;

  /// قاعدة البيانات والمستودع وحالة الاستخدام — تُلتقط في
  /// `initState` لأن `ref` لا يعمل داخل `dispose()`.
  late final Database _db;
  late final LedgerRepository _ledgerRepo;
  late final RecordExpenseUseCase _recordExpense;

  List<LedgerEntry> _expenses = [];

  var _loading = true;
  String? _error;
  var _saving = false;
  String? _saveError;
  String? _amountError;
  String? _descriptionError;

  /// صحيح بعد أول تحميل — إعادة التحميل بعد حفظ تحتفظ بالقائمة
  /// القديمة ولا تعرض مؤشرًا كاملًا من جديد (نمط الداش بورد).
  var _hasLoaded = false;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _ledgerRepo = ref.read(ledgerRepositoryProvider);
    _recordExpense = ref.read(recordExpenseUseCaseProvider);
    _amountController = TextEditingController();
    _descriptionController = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  /// قائمة مصروفات اليوم — من السجل مباشرة (لا تجميع مخزَّن).
  Future<void> _load() async {
    final firstLoad = !_hasLoaded;
    if (firstLoad) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final expenses = await _ledgerRepo.expensesForDay(_db, DateTime.now());
      if (!mounted) return;
      setState(() {
        _expenses = expenses;
        _loading = false;
        _hasLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e);
        _loading = false;
        _hasLoaded = true;
      });
    }
  }

  /// تسجيل المصروف: تحقق محلي أولًا، ثم كتابة قرص واحدة منتظَرة
  /// (لا كتابة من `onChanged` أبدًا — قاعدة المرحلة 3).
  Future<void> _save() async {
    final amount = Money.tryParsePoundsToPiasters(_amountController.text);
    final description = _descriptionController.text.trim();
    setState(() {
      _amountError =
          amount == null ? StringsAr.invalidAmount : null;
      _descriptionError =
          description.isEmpty ? StringsAr.requiredField : null;
      _saveError = null;
    });
    if (amount == null || description.isEmpty) return;

    setState(() => _saving = true);
    try {
      await _recordExpense(
        _db,
        amountPiasters: amount,
        description: description,
      );
      if (!mounted) return;
      _amountController.clear();
      _descriptionController.clear();
      setState(() => _saving = false);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saveError = friendlyErrorMessage(e);
        _saving = false;
      });
    }
  }

  int get _todayTotalPiasters =>
      _expenses.fold(0, (sum, e) => sum - e.lineTotalPiasters);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.expenses)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('expenseAmountField'),
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: StringsAr.expenseAmountHint,
                labelText: StringsAr.expenseAmountLabel,
                errorText: _amountError,
                prefixIcon: const Icon(Icons.money_outlined),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('expenseDescriptionField'),
              controller: _descriptionController,
              decoration: InputDecoration(
                hintText: StringsAr.expenseDescriptionHint,
                labelText: StringsAr.expenseDescriptionLabel,
                errorText: _descriptionError,
                prefixIcon: const Icon(Icons.description_outlined),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('recordExpenseButton'),
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.add, size: 28),
              label: Text(
                _saving ? StringsAr.loadingExpenses : StringsAr.recordExpense,
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
              ),
            ),
            if (_saveError != null) ...[
              const SizedBox(height: 8),
              Text(
                '${StringsAr.saveExpenseFailed}: $_saveError',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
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
            Text(StringsAr.loadingExpenses),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              StringsAr.loadExpensesFailed,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _load,
              child: const Text(StringsAr.retry),
            ),
          ],
        ),
      );
    }
    if (_expenses.isEmpty) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.money_off_outlined, size: 48),
            SizedBox(height: 16),
            Text(
              StringsAr.expensesEmptyTitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            Text(
              StringsAr.expensesEmptyBody,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          StringsAr.expensesTodayListTitle,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          '${StringsAr.expensesTotalLabel}: '
          '${Money.formatPiasters(_todayTotalPiasters)}',
          style: const TextStyle(fontSize: 18),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.builder(
            itemCount: _expenses.length,
            itemBuilder: (context, index) {
              final entry = _expenses[index];
              return _ExpenseRow(entry: entry);
            },
          ),
        ),
      ],
    );
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({required this.entry});

  final LedgerEntry entry;

  /// وقت التسجيل (ساعة:دقيقة) — بأرقام غربية.
  String _timeOfDay() {
    final at = DateTime.parse(entry.createdAt);
    final hour = at.hour.toString().padLeft(2, '0');
    final minute = at.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.note ?? '',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _timeOfDay(),
                    style: const TextStyle(fontSize: 16),
                  ),
                ],
              ),
            ),
            Text(
              Money.formatPiasters(-entry.lineTotalPiasters),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
