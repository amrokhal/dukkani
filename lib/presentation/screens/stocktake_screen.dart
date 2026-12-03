import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/ids.dart';
import '../../core/quantity.dart';
import '../../domain/entities/item.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/usecases/record_stocktake_usecase.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';

/// الجرد — شاشة مستقلة وواضحة، صنف صنف (البرومبت §7، المرحلة 7).
///
/// وظيفة واحدة: التاجر يعدّ الموجود فعليًا في الدكان ويكتب الرقم
/// الحقيقي لكل صنف؛ التطبيق يعرض المتوقع حسب السجلات ويحسب الفرق
/// فورًا بكلمات واضحة («مطابق» / «عجز: 2 شوال» / «زيادة: 1 شوال»).
/// زر «تأكيد الجرد» يحفظ فقط الأصناف التي كتب لها عددًا — جرد
/// كامل إن عدّها كلها، وجرد صنف واحد إن عدّ صنفًا واحدًا فقط.
/// التأكيد يعدّل المخزون ويسجّل العملية في السجل — لا تعديل صامت أبدًا.
///
/// بساطة للتاجر: خانة واحدة لكل صنف (العدد الفعلي)، وزر كبير واحد.
/// لا صور في v1، ولا بيع آجل أبدًا.
class StocktakeScreen extends ConsumerStatefulWidget {
  const StocktakeScreen({super.key});

  @override
  ConsumerState<StocktakeScreen> createState() => _StocktakeScreenState();
}

class _StocktakeScreenState extends ConsumerState<StocktakeScreen> {
  late final TextEditingController _searchController;

  /// قاعدة البيانات والمستودعات وحالة الاستخدام — تُلتقط في
  /// `initState` لأن `ref` لا يعمل داخل `dispose()`.
  late final Database _db;
  late final ItemRepository _itemsRepo;
  late final LedgerRepository _ledgerRepo;
  late final RecordStocktakeUseCase _stocktakeUseCase;

  /// القائمة الكاملة (لاستعادة العرض عند مسح البحث)، والقائمة
  /// المعروضة حاليًا، والأرصدة المتوقعة من السجل.
  List<Item> _allItems = [];
  List<Item> _items = [];
  Map<String, int> _stocks = {};

  /// خانة العدد الفعلي لكل صنف (تُنشأ عند التحميل وتُحذف معه)،
  /// والقيم المعدودة الصالحة بالملي-وحدات، والأصناف ذات الإدخال
  /// غير الصالح (لإظهار رسالة الخطأ تحت الخانة).
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, int> _counted = {};
  final Set<String> _invalid = {};

  var _loading = true;
  String? _error;
  var _saving = false;
  String? _saveError;
  var _query = '';

  /// صحيح بعد أول تحميل — إعادة التحميل بعد حفظ تحتفظ بالقائمة
  /// القديمة ولا تعرض مؤشرًا كاملًا من جديد (نمط الداش بورد).
  var _hasLoaded = false;

  /// يمنع نتيجة بحث قديمة متأخرة من استبدال نتيجة أحدث.
  var _searchToken = 0;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _itemsRepo = ref.read(itemRepositoryProvider);
    _ledgerRepo = ref.read(ledgerRepositoryProvider);
    _stocktakeUseCase = ref.read(recordStocktakeUseCaseProvider);
    _searchController = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  /// تحميل القائمة الكاملة والأرصدة المتوقعة — استعلام تجميعي
  /// واحد للأرصدة (لا استعلام لكل صنف).
  Future<void> _load() async {
    final firstLoad = !_hasLoaded;
    if (firstLoad) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final items = await _itemsRepo.list(_db);
      final stocks = await _ledgerRepo.allStocks(_db);
      if (!mounted) return;
      for (final controller in _controllers.values) {
        controller.dispose();
      }
      _controllers.clear();
      for (final item in items) {
        _controllers[item.id] = TextEditingController();
      }
      setState(() {
        _allItems = items;
        _items = items;
        _stocks = stocks;
        _loading = false;
        _hasLoaded = true;
      });
      _applySearch();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e);
        _loading = false;
        _hasLoaded = true;
      });
    }
  }

  /// بحث أثناء الكتابة — قراءة من قاعدة البيانات عبر المستودع
  /// (تطبيع + مرادفات، نفس سلوك شاشتي الأصناف والبيع) لا تصفية
  /// في الذاكرة. القيم المعدودة محفوظة بمفتاح الصنف فلا تضيع
  /// عند التصفية.
  void _onSearchChanged(String value) {
    _query = value.trim();
    _applySearch();
  }

  Future<void> _applySearch() async {
    final token = ++_searchToken;
    if (_query.isEmpty) {
      if (!mounted) return;
      setState(() => _items = _allItems);
      return;
    }
    late final List<Item> results;
    try {
      results = await _itemsRepo.search(_db, _query);
    } catch (e) {
      if (!mounted || token != _searchToken) return;
      setState(() => _error = friendlyErrorMessage(e));
      return;
    }
    if (!mounted || token != _searchToken) return;
    setState(() => _items = results);
  }

  /// تحليل العدد الفعلي: قيم موجبة عبر محلل الكميات (يقبل
  /// الكسور والأرقام المشرقية)، والصفر مسموح هنا وحدَه — فالصنف
  /// قد يكون نفد فعلًا — بينما محلل الكميات يرفض الصفر لأنه
  /// للبيع والشراء. أي إدخال آخر غير صالح.
  int? _parseCounted(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    try {
      return Quantity.fromDecimalString(s).milli;
    } on FormatException {
      // الصفر وحده مسموح في الجرد (الصنف نفد فعلًا) — محلل الكميات
      // يرفض القيم ≤ صفر لأنه للبيع والشراء.
      if (_isZero(s)) return 0;
      return null;
    }
  }

  /// «0» أو «0.0» أو «٠٫٠» — صفر بأي شكل كتابة.
  bool _isZero(String s) {
    const eastern = '٠١٢٣٤٥٦٧٨٩';
    const western = '0123456789';
    var normalized = s;
    for (var i = 0; i < eastern.length; i++) {
      normalized = normalized.replaceAll(eastern[i], western[i]);
    }
    normalized = normalized.replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value != null && value == 0;
  }

  void _onCountedChanged(Item item, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _counted.remove(item.id);
        _invalid.remove(item.id);
      });
      return;
    }
    final parsed = _parseCounted(trimmed);
    setState(() {
      if (parsed == null) {
        _counted.remove(item.id);
        _invalid.add(item.id);
      } else {
        _counted[item.id] = parsed;
        _invalid.remove(item.id);
      }
    });
  }

  bool get _canConfirm => !_saving && _counted.isNotEmpty;

  /// تأكيد الجرد: يسجّل كل الأصناف المعدودة في معاملة واحدة
  /// ([recordBatch] بمفتاح عدم تكرار واحد للعملية كلها) — فلا
  /// حفظ جزئي أبدًا: فشل أي صنف يلغي العملية كلها وتظهر رسالة
  /// عربية بسيطة وتبقى القيم المدخلة كما هي.
  Future<void> _confirm() async {
    if (!_canConfirm) return;
    final counts = Map<String, int>.from(_counted);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    late final List<StocktakeResult> results;
    try {
      results = await _stocktakeUseCase.recordBatch(
        _db,
        counts: counts,
        idempotencyKey: newId(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = friendlyErrorMessage(e);
      });
      return;
    }
    var matches = 0;
    var shortages = 0;
    var surpluses = 0;
    for (final result in results) {
      if (result.isMatch) {
        matches++;
      } else if (result.isShortage) {
        shortages++;
      } else {
        surpluses++;
      }
    }
    if (!mounted) return;
    setState(() => _saving = false);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text(StringsAr.stocktakeSuccessTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              StringsAr.stocktakeCountMatch(matches),
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              StringsAr.stocktakeCountShortage(shortages),
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 8),
            Text(
              StringsAr.stocktakeCountSurplus(surpluses),
              style: const TextStyle(fontSize: 18),
            ),
          ],
        ),
        actions: [
          FilledButton(
            key: const Key('stocktakeDoneButton'),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(StringsAr.done),
          ),
        ],
      ),
    );
    if (!mounted) return;
    for (final controller in _controllers.values) {
      controller.clear();
    }
    _counted.clear();
    _invalid.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.stocktake)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('stocktakeSearchField'),
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: StringsAr.stocktakeSearchHint,
                prefixIcon: Icon(Icons.search),
              ),
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
            ),
            const SizedBox(height: 12),
            Expanded(child: _buildBody()),
            if (_saveError != null) ...[
              const SizedBox(height: 8),
              Text(
                '${StringsAr.stocktakeSaveFailed}: $_saveError',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('confirmStocktakeButton'),
              onPressed: _canConfirm ? _confirm : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
              ),
              child: Text(
                _saving
                    ? StringsAr.stocktakeSaving
                    : StringsAr.stocktakeConfirm,
                style: const TextStyle(fontSize: 20),
              ),
            ),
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
            Text(StringsAr.stocktakeLoading),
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
              StringsAr.stocktakeLoadFailed,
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
    if (_items.isEmpty) {
      if (_query.isEmpty) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.inventory_2_outlined, size: 48),
              const SizedBox(height: 16),
              const Text(
                StringsAr.stocktakeEmptyTitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                StringsAr.stocktakeEmptyBody,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.push('/items-stock'),
                child: const Text(StringsAr.goToItems),
              ),
            ],
          ),
        );
      }
      return Center(
        child: Text(
          StringsAr.noResultsFor(_query),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18),
        ),
      );
    }
    return ListView.builder(
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final item = _items[index];
        final expected = _stocks[item.id] ?? 0;
        return _StocktakeCard(
          item: item,
          expectedMilli: expected,
          controller: _controllers[item.id]!,
          countedMilli: _counted[item.id],
          isInvalid: _invalid.contains(item.id),
          onCountedChanged: (value) => _onCountedChanged(item, value),
        );
      },
    );
  }
}

class _StocktakeCard extends StatelessWidget {
  const _StocktakeCard({
    required this.item,
    required this.expectedMilli,
    required this.controller,
    required this.countedMilli,
    required this.isInvalid,
    required this.onCountedChanged,
  });

  final Item item;
  final int expectedMilli;
  final TextEditingController controller;
  final int? countedMilli;
  final bool isInvalid;
  final ValueChanged<String> onCountedChanged;

  /// الفرق بكلمات واضحة — يُحسب فورًا أثناء الكتابة (حالة محلية
  /// فقط، بلا كتابة قرص).
  Widget _diffLabel(BuildContext context) {
    final counted = countedMilli;
    if (counted == null) return const SizedBox.shrink();
    final delta = counted - expectedMilli;
    if (delta == 0) {
      return Text(
        StringsAr.stocktakeMatch,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Colors.green.shade700,
        ),
      );
    }
    if (delta < 0) {
      return Text(
        StringsAr.stocktakeShortage(
          Quantity(-delta).formatWithUnit(item.unit),
        ),
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).colorScheme.error,
        ),
      );
    }
    return Text(
      StringsAr.stocktakeSurplus(
        Quantity(delta).formatWithUnit(item.unit),
      ),
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: Colors.amber.shade800,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.name,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${StringsAr.stocktakeExpectedLabel}: '
              '${Quantity(expectedMilli).formatWithUnit(item.unit)}',
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 8),
            TextField(
              key: Key('countedField_${item.id}'),
              controller: controller,
              decoration: InputDecoration(
                labelText: StringsAr.stocktakeCountedLabel,
                hintText: StringsAr.stocktakeCountedHint,
                errorText:
                    isInvalid ? StringsAr.stocktakeInvalidCount : null,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              onChanged: onCountedChanged,
            ),
            const SizedBox(height: 8),
            _diffLabel(context),
          ],
        ),
      ),
    );
  }
}
