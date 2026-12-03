import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../core/quantity.dart';
import '../../domain/entities/item.dart';
import '../../domain/entities/ledger_entry.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/usecases/record_sale_usecase.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';
import 'sale_line_dialog.dart';

/// سطر واحد في سلة البيع (حالة الواجهة فقط — السجل في طبقة البيانات).
class _BasketLine {
  _BasketLine({
    required this.item,
    required this.quantityMilli,
    required this.saleType,
  });

  final Item item;
  int quantityMilli;
  SaleType saleType;

  int get unitPrice => saleType == SaleType.wholesale
      ? item.effectiveWholesalePrice
      : item.retailPricePiasters;

  int get lineTotal => Quantity.lineTotalFor(quantityMilli, unitPrice);
}

/// شاشة البيع (المرحلة 5).
///
/// وظيفة واحدة: التاجر يبيع في 3 ضغطات غالبًا — يدوس الصنف،
/// يكتب العدد، يدوس «بيع». القطاعي هو السعر الافتراضي، و«جملة»
/// فقط عند الحاجة (وبحدها الأدنى). السلة متعددة السطور، والدفع
/// كاش (مع الباقي) أو تحويل. لا صور في v1، ولا بيع آجل أبدًا
/// (قرار المستخدم النهائي 2026-12-03: كاش/تحويل فقط).
///
/// الباقي: خانة «المبلغ المدفوع» تُعبَّأ بالإجمالي تلقائيًا إن
/// كانت فارغة — فالدفع بالمبلغ الصحيح لا يحتاج أي كتابة،
/// والدفع بأكثر يُظهر الباقي حيًا قبل إتمام البيع.
class SaleScreen extends ConsumerStatefulWidget {
  const SaleScreen({super.key});

  @override
  ConsumerState<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends ConsumerState<SaleScreen> {
  late final TextEditingController _searchController;
  late final TextEditingController _paidController;

  /// قاعدة البيانات والمستودعات وحالة الاستخدام — تُلتقط في
  /// `initState` لأن `ref` لا يعمل داخل `dispose()`.
  late final Database _db;
  late final ItemRepository _itemsRepo;
  late final LedgerRepository _ledgerRepo;
  late final RecordSaleUseCase _saleUseCase;

  List<Item> _allItems = [];
  List<Item> _items = [];
  Map<String, int> _stocks = {};

  var _loading = true;
  String? _error;
  var _query = '';

  /// صحيح بعد أول تحميل ناجح (أو فاشل) — إعادة التحميل بعد
  /// حفظ تحتفظ بالقائمة القديمة ولا تعرض مؤشرًا كاملًا من جديد
  /// (نمط الداش بورد).
  var _hasLoaded = false;

  /// يمنع نتيجة بحث قديمة متأخرة من استبدال نتيجة أحدث.
  var _searchToken = 0;

  final List<_BasketLine> _basket = [];
  var _paymentMethod = PaymentMethod.cash;
  var _selling = false;
  String? _saleError;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _itemsRepo = ref.read(itemRepositoryProvider);
    _ledgerRepo = ref.read(ledgerRepositoryProvider);
    _saleUseCase = ref.read(recordSaleUseCaseProvider);
    _searchController = TextEditingController();
    _paidController = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    _paidController.dispose();
    super.dispose();
  }

  int get _totalPiasters =>
      _basket.fold<int>(0, (sum, line) => sum + line.lineTotal);

  /// المدفوع بالقروش (كاش فقط)، أو null إن لم يُدخل رقمًا صالحًا.
  int? get _paidPiasters {
    if (_paymentMethod != PaymentMethod.cash) return null;
    return Money.tryParsePoundsToPiasters(_paidController.text);
  }

  bool get _canSell {
    if (_basket.isEmpty || _selling) return false;
    if (_paymentMethod == PaymentMethod.cash) {
      final paid = _paidPiasters;
      return paid != null && paid >= _totalPiasters;
    }
    return true;
  }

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
      setState(() {
        _allItems = items;
        _items = items;
        _stocks = stocks;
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

  /// بحث أثناء الكتابة — قراءة فقط من قاعدة البيانات
  /// (لا كتابة من `onChanged` أبدًا — قاعدة المرحلة 3).
  Future<void> _onSearchChanged(String value) async {
    final token = ++_searchToken;
    final q = value.trim();
    if (q.isEmpty) {
      if (!mounted) return;
      setState(() {
        _query = '';
        _items = _allItems;
      });
      return;
    }
    late final List<Item> results;
    try {
      results = await _itemsRepo.search(_db, q);
    } catch (e) {
      if (!mounted || token != _searchToken) return;
      setState(() => _error = friendlyErrorMessage(e));
      return;
    }
    if (!mounted || token != _searchToken) return;
    setState(() {
      _query = q;
      _items = results;
    });
  }

  Future<void> _openSaleLineDialog(Item item) async {
    final stock = _stocks[item.id] ?? 0;
    if (stock <= 0) return;
    final result = await showSaleLineDialog(
      context: context,
      item: item,
      stockMilli: stock,
    );
    if (result == null) return;
    _addToBasket(item, result);
  }

  /// إضافة سطر للسلة — نفس الصنف ونفس نوع البيع يُدمجان في سطر واحد.
  void _addToBasket(Item item, SaleLineResult result) {
    setState(() {
      final index = _basket.indexWhere(
        (l) => l.item.id == item.id && l.saleType == result.saleType,
      );
      if (index >= 0) {
        final merged =
            _basket[index].quantityMilli + result.quantityMilli;
        final stock = _stocks[item.id] ?? 0;
        if (merged > stock) {
          _saleError = StringsAr.quantityExceedsStock;
          return;
        }
        _basket[index].quantityMilli = merged;
      } else {
        _basket.add(
          _BasketLine(
            item: item,
            quantityMilli: result.quantityMilli,
            saleType: result.saleType,
          ),
        );
      }
      _saleError = null;
      _maybePrefillPaid();
    });
  }

  /// تعبئة «المدفوع» بالإجمالي إن كان فارغًا — فالدفع بالمبلغ
  /// الصحيح لا يحتاج كتابة. لا تستبدل مبلغًا كتبه التاجر أبدًا.
  void _maybePrefillPaid() {
    if (_paymentMethod != PaymentMethod.cash) return;
    if (_paidController.text.isNotEmpty) return;
    final total = _totalPiasters;
    if (total > 0) {
      _paidController.text = Money.poundsString(total);
    }
  }

  void _changeLineQuantity(_BasketLine line, int deltaMilli) {
    setState(() {
      final next = line.quantityMilli + deltaMilli;
      if (next <= 0) return;
      final stock = _stocks[line.item.id] ?? 0;
      if (next > stock) {
        _saleError = StringsAr.quantityExceedsStock;
        return;
      }
      line.quantityMilli = next;
      _saleError = null;
    });
  }

  void _removeLine(_BasketLine line) {
    setState(() {
      _basket.remove(line);
      _saleError = null;
      if (_basket.isEmpty) _paidController.clear();
    });
  }

  /// تعديل سطر سلة موجود من النافذة نفسها (المرحلة 9): زرّا
  /// +/− بخطوة وحدة كاملة لا يصححان كمية كيلو إلى 2.5 —
  /// فالنقر على الكمية يفتح النافذة التي تقبل الكسور.
  /// تغيير النوع لسطر موجود يدمجه مع سطر مطابق إن وُجد.
  Future<void> _editBasketLine(_BasketLine line) async {
    final stock = _stocks[line.item.id] ?? 0;
    final result = await showSaleLineDialog(
      context: context,
      item: line.item,
      stockMilli: stock,
      initialQuantityMilli: line.quantityMilli,
      initialSaleType: line.saleType,
    );
    if (result == null || !mounted) return;
    setState(() {
      final duplicateIndex = _basket.indexWhere(
        (l) =>
            l != line &&
            l.item.id == line.item.id &&
            l.saleType == result.saleType,
      );
      if (duplicateIndex >= 0) {
        final merged =
            _basket[duplicateIndex].quantityMilli + result.quantityMilli;
        if (merged > stock) {
          _saleError = StringsAr.quantityExceedsStock;
          return;
        }
        _basket[duplicateIndex].quantityMilli = merged;
        _basket.remove(line);
      } else {
        line.quantityMilli = result.quantityMilli;
        line.saleType = result.saleType;
      }
      _saleError = null;
      _maybePrefillPaid();
    });
  }

  void _onPaymentMethodChanged(PaymentMethod method) {
    setState(() {
      _paymentMethod = method;
      _saleError = null;
      _maybePrefillPaid();
    });
  }

  Future<void> _sell() async {
    if (!_canSell) return;
    final total = _totalPiasters;
    final paid = _paidPiasters;
    if (_paymentMethod == PaymentMethod.cash &&
        (paid == null || paid < total)) {
      setState(() => _saleError = StringsAr.paidLessThanTotal);
      return;
    }
    setState(() {
      _selling = true;
      _saleError = null;
    });
    try {
      final lines = _basket
          .map(
            (l) => SaleLineInput(
              itemId: l.item.id,
              quantityMilli: l.quantityMilli,
              saleType: l.saleType,
              paymentMethod: _paymentMethod,
            ),
          )
          .toList();
      final result = await _saleUseCase.call(_db, lines);
      if (!mounted) return;
      final change = _paymentMethod == PaymentMethod.cash
          ? paid! - result.totalPiasters
          : 0;
      // نجاح البيع: نافذة بالإجمالي والباقي، و«بيع جديد» يفرّغ
      // السلة ويعيد تحميل الأرصدة.
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text(StringsAr.saleSuccessTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${StringsAr.totalLabel}: '
                '${Money.formatPiasters(result.totalPiasters)}',
                style: const TextStyle(fontSize: 18),
              ),
              if (_paymentMethod == PaymentMethod.cash) ...[
                const SizedBox(height: 8),
                Text(
                  '${StringsAr.paidLabel}: '
                  '${Money.formatPiasters(paid!)}',
                  style: const TextStyle(fontSize: 18),
                ),
                const SizedBox(height: 8),
                Text(
                  '${StringsAr.changeLabel}: '
                  '${Money.formatPiasters(change)}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            FilledButton(
              key: const Key('saleNewSaleButton'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(StringsAr.newSale),
            ),
          ],
        ),
      );
      if (!mounted) return;
      setState(() {
        _basket.clear();
        _paidController.clear();
      });
      await _load();
    } on InsufficientStockException {
      if (!mounted) return;
      setState(() => _saleError = StringsAr.quantityExceedsStock);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saleError = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _selling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.sale)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: TextField(
              key: const Key('saleSearchField'),
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: StringsAr.searchSaleHint,
                prefixIcon: Icon(Icons.search),
              ),
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(child: _buildItemsBody()),
          _buildCheckout(),
        ],
      ),
    );
  }

  Widget _buildItemsBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text(StringsAr.loadingSale),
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
                StringsAr.loadItemsFailed,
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
        ),
      );
    }
    if (_allItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.point_of_sale_outlined, size: 48),
              const SizedBox(height: 16),
              const Text(
                StringsAr.saleEmptyTitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                StringsAr.saleEmptyBody,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('saleGoToItemsButton'),
                onPressed: () => context.push('/items-stock'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 56),
                ),
                child: const Text(StringsAr.goToItems),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Text(
          StringsAr.noResultsFor(_query),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: _items.length,
      itemBuilder: (context, index) {
        final item = _items[index];
        final stock = _stocks[item.id] ?? 0;
        return _SaleItemCard(
          item: item,
          stockMilli: stock,
          onTap: stock > 0 ? () => _openSaleLineDialog(item) : null,
        );
      },
    );
  }

  Widget _buildCheckout() {
    final total = _totalPiasters;
    final paid = _paidPiasters;
    final isCash = _paymentMethod == PaymentMethod.cash;
    final errorColor = Theme.of(context).colorScheme.error;
    final successColor = Theme.of(context).colorScheme.primary;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_basket.isEmpty)
            const Text(
              StringsAr.basketEmpty,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            )
          else ...[
            const Text(
              StringsAr.basketTitle,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _basket.length,
                itemBuilder: (context, index) {
                  final line = _basket[index];
                  return _BasketLineTile(
                    line: line,
                    stockMilli: _stocks[line.item.id] ?? 0,
                    onIncrease: () => _changeLineQuantity(line, 1000),
                    onDecrease: () => _changeLineQuantity(line, -1000),
                    onRemove: () => _removeLine(line),
                    onEdit: () => _editBasketLine(line),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            // هدف اللمس 48dp على الأقل (المرحلة 9).
            SizedBox(
              height: 48,
              child: SegmentedButton<PaymentMethod>(
                segments: const [
                  ButtonSegment<PaymentMethod>(
                    value: PaymentMethod.cash,
                    label: Text(StringsAr.cash),
                  ),
                  ButtonSegment<PaymentMethod>(
                    value: PaymentMethod.transfer,
                    label: Text(StringsAr.transfer),
                  ),
                ],
                selected: {_paymentMethod},
                onSelectionChanged: (selected) =>
                    _onPaymentMethodChanged(selected.single),
              ),
            ),
            if (isCash) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('salePaidField'),
                controller: _paidController,
                decoration: const InputDecoration(
                  labelText: StringsAr.paidLabel,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              '${StringsAr.totalLabel}: ${Money.formatPiasters(total)}',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (isCash && paid != null) ...[
              const SizedBox(height: 4),
              if (paid >= total)
                Text(
                  '${StringsAr.changeLabel}: '
                  '${Money.formatPiasters(paid - total)}',
                  style: TextStyle(fontSize: 18, color: successColor),
                )
              else
                Text(
                  '${StringsAr.shortfallLabel}: '
                  '${Money.formatPiasters(total - paid)}',
                  style: TextStyle(fontSize: 18, color: errorColor),
                ),
            ],
            if (_saleError != null) ...[
              const SizedBox(height: 8),
              Text(
                _saleError!,
                style: TextStyle(fontSize: 16, color: errorColor),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('saleConfirmButton'),
              onPressed: _canSell ? _sell : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
              ),
              child: Text(
                _selling ? StringsAr.saleInProgress : StringsAr.sellButton,
                style: const TextStyle(fontSize: 20),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// بطاقة صنف في شبكة البيع — اسم كبير وسعر واضح.
///
/// الصنف النافد (رصيد صفر) يظهر باهتًا بلا ضغطة — لا بيع
/// من رصيد فارغ أبدًا.
class _SaleItemCard extends StatelessWidget {
  const _SaleItemCard({
    required this.item,
    required this.stockMilli,
    required this.onTap,
  });

  final Item item;
  final int stockMilli;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final outOfStock = stockMilli <= 0;
    final errorColor = Theme.of(context).colorScheme.error;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: outOfStock
                            ? Theme.of(context).disabledColor
                            : null,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${StringsAr.stockLabel}: '
                      '${Quantity(stockMilli).formatWithUnit(item.unit)}',
                      style: const TextStyle(fontSize: 16),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${StringsAr.retailPriceLabel}: '
                      '${Money.formatPiasters(item.retailPricePiasters)}'
                      ' • ${StringsAr.wholesalePriceLabel}: '
                      '${item.wholesalePricePiasters == null
                          ? StringsAr.wholesaleSameAsRetail
                          : Money.formatPiasters(
                              item.wholesalePricePiasters!,
                            )}',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
              if (outOfStock)
                Chip(
                  label: const Text(StringsAr.outOfStock),
                  backgroundColor: errorColor,
                  labelStyle: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                  ),
                  padding: EdgeInsets.zero,
                )
              else
                const Icon(Icons.add_circle_outline, size: 32),
            ],
          ),
        ),
      ),
    );
  }
}

/// سطر سلة — الاسم والكمية والسعر، مع زرَّي +/− وحذف.
///
/// الخطوة وحدة واحدة كاملة (1000 ملي)؛ الزيادة تتوقف عند المخزون،
/// والنقصان يتوقف عند وحدة واحدة (للحذف زر الحذف).
/// النقر على نص الكمية يفتح نافذة التعديل (تقبل الكسور —
/// تصحيح كمية كيلو إلى 2.5 مثلًا).
class _BasketLineTile extends StatelessWidget {
  const _BasketLineTile({
    required this.line,
    required this.stockMilli,
    required this.onIncrease,
    required this.onDecrease,
    required this.onRemove,
    required this.onEdit,
  });

  final _BasketLine line;
  final int stockMilli;
  final VoidCallback onIncrease;
  final VoidCallback onDecrease;
  final VoidCallback onRemove;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final typeLabel = line.saleType == SaleType.wholesale
        ? StringsAr.wholesalePriceLabel
        : StringsAr.retailPriceLabel;
    final canIncrease = line.quantityMilli + 1000 <= stockMilli;
    final canDecrease = line.quantityMilli > 1000;
    final keySuffix = '${line.item.id}-${line.saleType.name}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${line.item.name} ($typeLabel)',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                InkWell(
                  key: Key('basketEdit-$keySuffix'),
                  onTap: onEdit,
                  child: Text(
                    '${Quantity(line.quantityMilli).formatWithUnit(line.item.unit)}'
                    ' × ${Money.formatPiasters(line.unitPrice)}'
                    ' = ${Money.formatPiasters(line.lineTotal)}',
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('basketDecrease-$keySuffix'),
            onPressed: canDecrease ? onDecrease : null,
            icon: const Icon(Icons.remove_circle_outline),
            tooltip: '-',
          ),
          IconButton(
            key: Key('basketIncrease-$keySuffix'),
            onPressed: canIncrease ? onIncrease : null,
            icon: const Icon(Icons.add_circle_outline),
            tooltip: '+',
          ),
          IconButton(
            key: Key('basketRemove-$keySuffix'),
            onPressed: onRemove,
            icon: const Icon(Icons.delete_outline),
            tooltip: StringsAr.removeLine,
          ),
        ],
      ),
    );
  }
}
