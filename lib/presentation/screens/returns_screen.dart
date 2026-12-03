import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/money.dart';
import '../../core/quantity.dart';
import '../../domain/entities/item.dart';
import '../../domain/entities/sale_group_summary.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/usecases/record_reversal_usecase.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';

/// المرتجع وإلغاء البيع (المرحلة 9 — إغلاق فجوة مواصفة،
/// البرومبت §5 يطلبها صراحةً وبوابة المرحلة 5 تطلبها).
///
/// وظيفة واحدة: التاجر يرى أحدث مجموعات البيع، فيرجع سطرًا
/// (كاملًا أو جزئيًا — بلا تجاوز للمتبقي) أو يلغي بيعًا كاملًا.
/// المنطق في [RecordReversalUseCase] يسجّل سجلات عكسية جديدة —
/// لا حذف صامت أبدًا — والكمية تعود للمخزون والإيراد ينخفض.
///
/// تعتمد الشاشة على عقد وكيل البيانات (المرحلة 9):
/// `LedgerRepository.recentSaleGroups` و`SaleGroupSummary` /
/// `SaleGroupLine` — و`lineId` هو معرّف سطر البيع الأصلي في
/// السجل فيُمرَّر كما هو إلى `returnSaleLine`.
class ReturnsScreen extends ConsumerStatefulWidget {
  const ReturnsScreen({super.key});

  @override
  ConsumerState<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends ConsumerState<ReturnsScreen> {
  /// قاعدة البيانات والمستودعات وحالة الاستخدام — تُلتقط في
  /// `initState` لأن `ref` لا يعمل داخل `dispose()`.
  late final Database _db;
  late final ItemRepository _itemsRepo;
  late final RecordReversalUseCase _reversalUseCase;

  /// وحدات الأصناف لعرض الكميات («5 حبة»، «2.5 كيلو») —
  /// تُحمَّل مرة واحدة ولا تمنع عرض القائمة إن فشلت.
  Map<String, Item> _itemsById = {};

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _itemsRepo = ref.read(itemRepositoryProvider);
    _reversalUseCase = ref.read(recordReversalUseCaseProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadUnits());
  }

  Future<void> _loadUnits() async {
    try {
      final items = await _itemsRepo.list(_db);
      if (!mounted) return;
      setState(() {
        _itemsById = {for (final item in items) item.id: item};
      });
    } catch (e) {
      debugPrint('تعذّر تحميل وحدات الأصناف: $e');
    }
  }

  String _unitOf(String itemId) => _itemsById[itemId]?.unit ?? '';

  String _qtyWithUnit(int milli, String itemId) {
    final unit = _unitOf(itemId);
    final formatted = Quantity(milli).format();
    return unit.isEmpty ? formatted : '$formatted $unit';
  }

  /// تنسيق التاريخ بأرقام غربية: يوم/شهر/سنة ساعة:دقيقة.
  String _formatDate(DateTime at) {
    final hour = at.hour.toString().padLeft(2, '0');
    final minute = at.minute.toString().padLeft(2, '0');
    return '${at.day}/${at.month}/${at.year} $hour:$minute';
  }

  Future<void> _returnLine(SaleGroupLine line) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _ReturnLineDialog(
        line: line,
        unit: _unitOf(line.itemId),
        onConfirm: (quantityMilli) async {
          await _reversalUseCase.returnSaleLine(
            _db,
            line.lineId,
            quantityMilli: quantityMilli,
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(StringsAr.returnSuccess)),
    );
    ref.invalidate(recentSaleGroupsProvider);
  }

  Future<void> _cancelSale(SaleGroupSummary group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _CancelSaleDialog(
        group: group,
        onConfirm: () async {
          await _reversalUseCase.cancelSale(_db, group.saleGroupId);
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(StringsAr.cancelSaleSuccess)),
    );
    ref.invalidate(recentSaleGroupsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final groupsAsync = ref.watch(recentSaleGroupsProvider);
    final groups = groupsAsync.valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.returns)),
      body: _buildBody(groupsAsync, groups),
    );
  }

  Widget _buildBody(
    AsyncValue<List<SaleGroupSummary>> groupsAsync,
    List<SaleGroupSummary>? groups,
  ) {
    // إعادة التحميل بعد إرجاع/إلغاء تحتفظ بالقائمة القديمة
    // حتى تصل الجديدة (نمط الداش بورد).
    if (groupsAsync.isLoading && groups == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text(StringsAr.loadingReturns),
          ],
        ),
      );
    }
    if (groupsAsync.hasError && groups == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                StringsAr.loadReturnsFailed,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 8),
              Text(
                friendlyErrorMessage(groupsAsync.error!),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () =>
                    ref.invalidate(recentSaleGroupsProvider),
                child: const Text(StringsAr.retry),
              ),
            ],
          ),
        ),
      );
    }
    final list = groups ?? const <SaleGroupSummary>[];
    if (list.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.undo_outlined, size: 48),
              SizedBox(height: 16),
              Text(
                StringsAr.returnsEmptyTitle,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                StringsAr.returnsEmptyBody,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: list.length,
      itemBuilder: (context, index) => _SaleGroupCard(
        group: list[index],
        qtyWithUnit: _qtyWithUnit,
        formatDate: _formatDate,
        onReturnLine: _returnLine,
        onCancelSale: _cancelSale,
      ),
    );
  }
}

/// بطاقة مجموعة بيع — قابلة للتوسيع تعرض سطورها.
class _SaleGroupCard extends StatelessWidget {
  const _SaleGroupCard({
    required this.group,
    required this.qtyWithUnit,
    required this.formatDate,
    required this.onReturnLine,
    required this.onCancelSale,
  });

  final SaleGroupSummary group;
  final String Function(int milli, String itemId) qtyWithUnit;
  final String Function(DateTime at) formatDate;
  final ValueChanged<SaleGroupLine> onReturnLine;
  final ValueChanged<SaleGroupSummary> onCancelSale;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        key: Key('returnGroup-${group.saleGroupId}'),
        title: Text(
          formatDate(group.soldAt),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${StringsAr.originalTotalLabel}: '
          '${Money.formatPiasters(group.totalPiasters)}'
          ' • ${StringsAr.netTotalLabel}: '
          '${Money.formatPiasters(group.netTotalPiasters)}',
          style: const TextStyle(fontSize: 16),
        ),
        children: [
          ...group.lines.map((line) => _SaleGroupLineRow(
                line: line,
                qtyWithUnit: qtyWithUnit,
                onReturnLine: onReturnLine,
              )),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${StringsAr.itemCountLabel}: ${group.lines.length}',
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
                OutlinedButton(
                  key: Key('cancelSaleButton-${group.saleGroupId}'),
                  onPressed: group.fullyReversed
                      ? null
                      : () => onCancelSale(group),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  child: Text(
                    group.fullyReversed
                        ? StringsAr.fullyReturned
                        : StringsAr.cancelSale,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// سطر بيع داخل المجموعة — مع زر الإرجاع.
class _SaleGroupLineRow extends StatelessWidget {
  const _SaleGroupLineRow({
    required this.line,
    required this.qtyWithUnit,
    required this.onReturnLine,
  });

  final SaleGroupLine line;
  final String Function(int milli, String itemId) qtyWithUnit;
  final ValueChanged<SaleGroupLine> onReturnLine;

  @override
  Widget build(BuildContext context) {
    final fullyReturned = line.remainingMilli == 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            line.itemName,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            '${StringsAr.soldLabel}: ${qtyWithUnit(line.quantityMilli, line.itemId)}'
            ' • ${StringsAr.returnedLabel}: ${qtyWithUnit(line.returnedMilli, line.itemId)}'
            ' • ${StringsAr.remainingLabel}: ${qtyWithUnit(line.remainingMilli, line.itemId)}',
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            '${StringsAr.retailPriceLabel}: '
            '${Money.formatPiasters(line.unitPricePiasters)}'
            ' • ${StringsAr.totalLabel}: '
            '${Money.formatPiasters(line.lineTotalPiasters)}',
            style: const TextStyle(fontSize: 16),
          ),
          const SizedBox(height: 8),
          if (fullyReturned)
            const Text(
              StringsAr.fullyReturned,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            )
          else
            FilledButton.tonal(
              key: Key('returnLineButton-${line.lineId}'),
              onPressed: () => onReturnLine(line),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
              ),
              child: const Text(StringsAr.returnLine),
            ),
          const Divider(),
        ],
      ),
    );
  }
}

/// نافذة تأكيد الإرجاع — خانة كمية مملوءة بالمتبقي (تقبل جزئيًا).
///
/// لا تسمح بأكثر من المتبقي: التحقق محليًا أولًا، وحالة
/// الاستخدام ترفض أيضًا — فالخطأ يُعرض هنا برسالة عربية.
class _ReturnLineDialog extends StatefulWidget {
  const _ReturnLineDialog({
    required this.line,
    required this.unit,
    required this.onConfirm,
  });

  final SaleGroupLine line;
  final String unit;
  final Future<void> Function(int quantityMilli) onConfirm;

  @override
  State<_ReturnLineDialog> createState() => _ReturnLineDialogState();
}

class _ReturnLineDialogState extends State<_ReturnLineDialog> {
  late final TextEditingController _quantityController;
  String? _error;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _quantityController = TextEditingController(
      text: Quantity(widget.line.remainingMilli).format(),
    );
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_saving) return;
    int qty;
    try {
      qty = Quantity.fromDecimalString(_quantityController.text).milli;
    } on FormatException {
      setState(() => _error = StringsAr.invalidReturnQuantity);
      return;
    }
    if (qty <= 0 || qty > widget.line.remainingMilli) {
      setState(() => _error = StringsAr.invalidReturnQuantity);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onConfirm(qty);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyErrorMessage(e);
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final remainingText = widget.unit.isEmpty
        ? Quantity(line.remainingMilli).format()
        : Quantity(line.remainingMilli).formatWithUnit(widget.unit);
    return AlertDialog(
      title: const Text(StringsAr.returnLineTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              line.itemName,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${StringsAr.remainingLabel}: $remainingText',
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('returnQuantityField'),
              controller: _quantityController,
              decoration: InputDecoration(
                labelText: StringsAr.returnQuantityLabel,
                errorText: _error,
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _confirm(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text(StringsAr.cancel),
        ),
        FilledButton(
          key: const Key('returnConfirmButton'),
          onPressed: _saving ? null : _confirm,
          child: Text(
            _saving ? StringsAr.saving : StringsAr.returnConfirm,
          ),
        ),
      ],
    );
  }
}

/// نافذة تأكيد إلغاء البيع كاملًا.
class _CancelSaleDialog extends StatefulWidget {
  const _CancelSaleDialog({
    required this.group,
    required this.onConfirm,
  });

  final SaleGroupSummary group;
  final Future<void> Function() onConfirm;

  @override
  State<_CancelSaleDialog> createState() => _CancelSaleDialogState();
}

class _CancelSaleDialogState extends State<_CancelSaleDialog> {
  String? _error;
  var _saving = false;

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyErrorMessage(e);
      });
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(StringsAr.cancelSaleTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            StringsAr.cancelSaleBody(
              Money.formatPiasters(widget.group.netTotalPiasters),
            ),
            style: const TextStyle(fontSize: 16),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 16,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text(StringsAr.cancel),
        ),
        FilledButton(
          key: const Key('cancelSaleConfirmButton'),
          onPressed: _saving ? null : _confirm,
          child: Text(
            _saving ? StringsAr.saving : StringsAr.cancelSale,
          ),
        ),
      ],
    );
  }
}
