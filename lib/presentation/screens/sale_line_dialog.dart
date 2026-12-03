import 'package:material_ui/material_ui.dart';

import '../../core/money.dart';
import '../../core/quantity.dart';
import '../../domain/entities/item.dart';
import '../../domain/entities/ledger_entry.dart';
import '../../l10n/strings_ar.dart';

/// نتيجة نافذة إضافة سطر للسلة: الكمية ونوع البيع.
class SaleLineResult {
  const SaleLineResult({
    required this.quantityMilli,
    required this.saleType,
  });

  final int quantityMilli;
  final SaleType saleType;
}

/// نافذة إضافة صنف إلى سلة البيع (المرحلة 5).
///
/// التاجر يدوس الصنف ← يكتب العدد ← يدوس «أضف للسلة» (3 ضغطات).
/// القطاعي هو الافتراضي؛ «جملة» تظهر فقط عند بلوغ الحد الأدنى
/// للكمية إن وُجد (وإلا تبقى معطّلة مع تلميح بالحد).
/// الكمية تُرفض إن تجاوزت المخزون — قبل أي كتابة في قاعدة البيانات.
///
/// تُستخدم أيضًا لتعديل سطر سلة موجود (المرحلة 9): تُمرَّر
/// الكمية ونوع البيع الحاليان فيُعبَّآن في النافذة، فيستطيع
/// التاجر تصحيح كمية كيلو إلى 2.5 مثلًا — لا من زرَّي +/−
/// بوحدة كاملة.
Future<SaleLineResult?> showSaleLineDialog({
  required BuildContext context,
  required Item item,
  required int stockMilli,
  int? initialQuantityMilli,
  SaleType initialSaleType = SaleType.retail,
}) {
  return showDialog<SaleLineResult>(
    context: context,
    builder: (context) => _SaleLineDialog(
      item: item,
      stockMilli: stockMilli,
      initialQuantityMilli: initialQuantityMilli,
      initialSaleType: initialSaleType,
    ),
  );
}

class _SaleLineDialog extends StatefulWidget {
  const _SaleLineDialog({
    required this.item,
    required this.stockMilli,
    this.initialQuantityMilli,
    this.initialSaleType = SaleType.retail,
  });

  final Item item;
  final int stockMilli;
  final int? initialQuantityMilli;
  final SaleType initialSaleType;

  @override
  State<_SaleLineDialog> createState() => _SaleLineDialogState();
}

class _SaleLineDialogState extends State<_SaleLineDialog> {
  late final TextEditingController _quantityController;
  late var _saleType = widget.initialSaleType;
  String? _error;

  Item get _item => widget.item;

  @override
  void initState() {
    super.initState();
    _quantityController = TextEditingController(
      text: Quantity(widget.initialQuantityMilli ?? 1000).format(),
    );
  }

  @override
  void dispose() {
    _quantityController.dispose();
    super.dispose();
  }

  /// الكمية المدخلة بالملي-وحدات، أو null إن كانت غير صالحة.
  int? get _parsedQuantity {
    try {
      return Quantity.fromDecimalString(_quantityController.text).milli;
    } on FormatException {
      return null;
    }
  }

  /// هل خيار الجملة متاح للكمية الحالية؟ (بلا حد أدنى = متاح دائمًا).
  bool get _wholesaleAvailable {
    final qty = _parsedQuantity;
    if (qty == null) return false;
    return _item.wholesaleAllowedFor(qty);
  }

  int get _unitPrice => _saleType == SaleType.wholesale
      ? _item.effectiveWholesalePrice
      : _item.retailPricePiasters;

  void _onQuantityChanged(String value) {
    // إن صارت الكمية أقل من حد الجملة بعد أن اختارها التاجر،
    // يعود النوع للقطاعي تلقائيًا بدل بقاء اختيار غير صالح.
    if (_saleType == SaleType.wholesale && !_wholesaleAvailable) {
      setState(() {
        _saleType = SaleType.retail;
        _error = null;
      });
    } else {
      setState(() => _error = null);
    }
  }

  void _addToBasket() {
    final qty = _parsedQuantity;
    if (qty == null) {
      setState(() => _error = StringsAr.invalidQuantity);
      return;
    }
    if (qty > widget.stockMilli) {
      setState(() => _error = StringsAr.quantityExceedsStock);
      return;
    }
    Navigator.of(context).pop(
      SaleLineResult(quantityMilli: qty, saleType: _saleType),
    );
  }

  @override
  Widget build(BuildContext context) {
    final qty = _parsedQuantity;
    final validQty =
        qty != null && qty > 0 && qty <= widget.stockMilli;
    final lineTotal =
        validQty ? Quantity.lineTotalFor(qty, _unitPrice) : null;
    return AlertDialog(
      title: Text(StringsAr.saleLineTitle(_item.name)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${StringsAr.currentStock}: '
              '${Quantity(widget.stockMilli).formatWithUnit(_item.unit)}',
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('saleQuantityField'),
              controller: _quantityController,
              decoration: const InputDecoration(
                labelText: StringsAr.quantityLabel,
                hintText: StringsAr.quantityHint,
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done,
              onChanged: _onQuantityChanged,
            ),
            const SizedBox(height: 12),
            // هدف اللمس 48dp على الأقل (المرحلة 9).
            SizedBox(
              height: 48,
              child: SegmentedButton<SaleType>(
                segments: [
                  ButtonSegment<SaleType>(
                    value: SaleType.retail,
                    label: const Text(StringsAr.retailPriceLabel),
                  ),
                  ButtonSegment<SaleType>(
                    value: SaleType.wholesale,
                    label: const Text(StringsAr.wholesalePriceLabel),
                    enabled: _wholesaleAvailable,
                  ),
                ],
                selected: {_saleType},
                onSelectionChanged: (selected) {
                  setState(() {
                    _saleType = selected.single;
                    _error = null;
                  });
                },
              ),
            ),
            if (_item.minWholesaleQtyMilli != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  StringsAr.wholesaleMinHint(
                    Quantity(_item.minWholesaleQtyMilli!)
                        .formatWithUnit(_item.unit),
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '${StringsAr.retailPriceLabel}: '
              '${Money.formatPiasters(_item.retailPricePiasters)}'
              ' • ${StringsAr.wholesalePriceLabel}: '
              '${Money.formatPiasters(_item.effectiveWholesalePrice)}',
              style: const TextStyle(fontSize: 16),
            ),
            if (lineTotal != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${StringsAr.totalLabel}: '
                  '${Money.formatPiasters(lineTotal)}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 16,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(StringsAr.cancel),
        ),
        FilledButton(
          key: const Key('saleAddToBasketButton'),
          onPressed: _addToBasket,
          child: const Text(StringsAr.addToBasket),
        ),
      ],
    );
  }
}
