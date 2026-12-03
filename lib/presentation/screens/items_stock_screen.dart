import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/money.dart';
import '../../core/quantity.dart';
import '../../domain/entities/item.dart';
import '../../domain/repositories/repositories.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';
import 'item_form_dialog.dart';
import 'receive_goods_dialog.dart';

/// الأصناف والمخزون — شاشة واحدة مدمجة (قرار المستخدم
/// 2026-12-03 18:00 CAT: «ادمج»).
///
/// وظيفة واحدة: التاجر يرى كل أصنافه مع الكمية والسعرين،
/// ويضيف صنفًا (3 خانات إلزامية فقط)، ويعدّله، ويستلم بضاعة
/// وصلت. البحث عربي ذكي (تطبيع + مرادفات من طبقة البيانات)
/// ويعمل أثناء الكتابة. الناقص مميّز بلون واضح.
/// بلا صور في v1 (مؤجلة بقرار المستخدم)، وبلا بيع آجل أبدًا —
/// شاشة البيع نفسها في المرحلة 5.
class ItemsStockScreen extends ConsumerStatefulWidget {
  const ItemsStockScreen({super.key});

  @override
  ConsumerState<ItemsStockScreen> createState() => _ItemsStockScreenState();
}

class _ItemsStockScreenState extends ConsumerState<ItemsStockScreen> {
  late final TextEditingController _searchController;

  /// قاعدة البيانات والمستودعات — تُلتقط في `initState` لأن `ref`
  /// لا يعمل داخل `dispose()`.
  late final Database _db;
  late final ItemRepository _itemsRepo;
  late final LedgerRepository _ledgerRepo;

  /// القائمة الكاملة (لاستعادة العرض عند مسح البحث بلا قاعدة
  /// بيانات)، والقائمة المعروضة حاليًا.
  List<Item> _allItems = [];
  List<Item> _items = [];
  Map<String, int> _stocks = {};

  var _loading = true;
  String? _error;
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
    _searchController = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// تحميل القائمة الكاملة والأرصدة — استعلام تجميعي واحد
  /// للأرصدة (لا استعلام لكل صنف).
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

  Future<void> _openAddItem() async {
    final saved = await showItemFormDialog(context: context);
    if (saved == true) await _load();
  }

  Future<void> _openEditItem(Item item) async {
    final saved =
        await showItemFormDialog(context: context, existing: item);
    if (saved == true) await _load();
  }

  Future<void> _openReceive(Item item) async {
    final saved = await showReceiveGoodsDialog(
      context: context,
      item: item,
      currentStockMilli: _stocks[item.id] ?? 0,
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.itemsAndStock)),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('itemsSearchField'),
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: StringsAr.searchItemsHint,
                prefixIcon: Icon(Icons.search),
              ),
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('addItemButton'),
              onPressed: _openAddItem,
              icon: const Icon(Icons.add, size: 28),
              label: const Text(StringsAr.addItem),
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
              ),
            ),
            const SizedBox(height: 12),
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
            Text(StringsAr.loadingItems),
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
              StringsAr.loadItemsFailed,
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
      );
    }
    if (_items.isEmpty) {
      if (_query.isEmpty) {
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inventory_2_outlined, size: 48),
              SizedBox(height: 16),
              Text(
                StringsAr.itemsStockEmptyTitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                StringsAr.itemsStockEmptyBody,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18),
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
        final stock = _stocks[item.id] ?? 0;
        return _ItemCard(
          item: item,
          stockMilli: stock,
          onReceive: () => _openReceive(item),
          onEdit: () => _openEditItem(item),
        );
      },
    );
  }
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({
    required this.item,
    required this.stockMilli,
    required this.onReceive,
    required this.onEdit,
  });

  final Item item;
  final int stockMilli;
  final VoidCallback onReceive;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final isLow = item.isLowStock(stockMilli);
    final errorColor = Theme.of(context).colorScheme.error;
    final wholesaleText = item.wholesalePricePiasters == null
        ? StringsAr.wholesaleSameAsRetail
        : Money.formatPiasters(item.wholesalePricePiasters!);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (isLow)
                  Chip(
                    label: const Text(StringsAr.lowStock),
                    backgroundColor: errorColor,
                    labelStyle: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                    ),
                    padding: EdgeInsets.zero,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${StringsAr.stockLabel}: '
              '${Quantity(stockMilli).formatWithUnit(item.unit)}',
              style: TextStyle(
                fontSize: 18,
                color: isLow ? errorColor : null,
                fontWeight: isLow ? FontWeight.bold : null,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${StringsAr.retailPriceLabel}: '
              '${Money.formatPiasters(item.retailPricePiasters)}'
              ' • ${StringsAr.wholesalePriceLabel}: $wholesaleText',
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: onReceive,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text(StringsAr.receiveGoods),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: onEdit,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text(StringsAr.editItem),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
