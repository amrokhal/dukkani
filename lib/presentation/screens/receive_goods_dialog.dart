import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../core/quantity.dart';
import '../../domain/entities/item.dart';
import '../../domain/usecases/record_purchase_usecase.dart';
import '../../l10n/strings_ar.dart';
import '../providers/providers.dart';

/// استلام بضاعة وصلت — في نافذة منبثقة.
///
/// خانتان فقط: الكمية الواصلة (إلزامية) وسعر الشراء (اختياري).
/// التسجيل يمر بحالة استخدام الشراء: يضيف للمخزون ويحدّث
/// متوسط التكلفة (إن أُدخل سعر شراء)، وبلا سعر يبقى
/// الرصيد بلا تكلفة معروفة والربح «—».
///
/// يرجع `true` إن سُجّل الاستلام، و`false`/`null` إن أُلغي.
Future<bool?> showReceiveGoodsDialog({
  required BuildContext context,
  required Item item,
  required int currentStockMilli,
}) {
  return showDialog<bool>(
    context: context,
    builder: (context) => _ReceiveGoodsDialog(
      item: item,
      currentStockMilli: currentStockMilli,
    ),
  );
}

class _ReceiveGoodsDialog extends ConsumerStatefulWidget {
  const _ReceiveGoodsDialog({
    required this.item,
    required this.currentStockMilli,
  });

  final Item item;
  final int currentStockMilli;

  @override
  ConsumerState<_ReceiveGoodsDialog> createState() =>
      _ReceiveGoodsDialogState();
}

class _ReceiveGoodsDialogState extends ConsumerState<_ReceiveGoodsDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _quantityController;
  late final TextEditingController _priceController;

  /// قاعدة البيانات وحالة الاستخدام — تُلتقطان في `initState`
  /// لأن `ref` لا يعمل داخل `dispose()`.
  late final Database _db;
  late final RecordPurchaseUseCase _purchase;

  String? _error;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _purchase = ref.read(recordPurchaseUseCaseProvider);
    _quantityController = TextEditingController();
    _priceController = TextEditingController();
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  String? _quantityValidator(String? value) {
    if (value == null || value.trim().isEmpty) {
      return StringsAr.requiredField;
    }
    try {
      if (Quantity.fromDecimalString(value).milli <= 0) {
        return StringsAr.invalidQuantity;
      }
    } on FormatException {
      return StringsAr.invalidQuantity;
    }
    return null;
  }

  String? _priceValidator(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    if (Money.tryParsePoundsToPiasters(value) == null) {
      return StringsAr.invalidPrice;
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final quantity =
          Quantity.fromDecimalString(_quantityController.text).milli;
      final priceText = _priceController.text.trim();
      final price = priceText.isEmpty
          ? null
          : Money.tryParsePoundsToPiasters(priceText);
      await _purchase.call(
        _db,
        itemId: widget.item.id,
        quantityMilli: quantity,
        unitPricePiasters: price,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is DukkaniException ? e.message : StringsAr.saveFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AlertDialog(
      title: Text(StringsAr.receiveGoodsFor(item.name)),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${StringsAr.currentStock}: '
                '${Quantity(widget.currentStockMilli).formatWithUnit(item.unit)}',
                style: const TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 16),
              TextFormField(
                key: const Key('receiveQuantityField'),
                controller: _quantityController,
                decoration: const InputDecoration(
                  labelText: StringsAr.quantityLabel,
                  hintText: StringsAr.quantityHint,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.next,
                validator: _quantityValidator,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('receivePriceField'),
                controller: _priceController,
                decoration: const InputDecoration(
                  labelText: StringsAr.purchasePrice,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                validator: _priceValidator,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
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
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text(StringsAr.cancel),
        ),
        FilledButton(
          key: const Key('receiveSaveButton'),
          onPressed: _saving ? null : _save,
          child: const Text(StringsAr.save),
        ),
      ],
    );
  }
}
