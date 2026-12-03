import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../core/quantity.dart';
import '../../domain/entities/item.dart';
import '../../domain/repositories/repositories.dart';
import '../../domain/usecases/add_item_usecase.dart';
import '../../l10n/strings_ar.dart';
import '../providers/providers.dart';

/// نموذج إضافة / تعديل صنف — في نافذة منبثقة.
///
/// القاعدة (قرار المستخدم 17:34 CAT): 3 خانات إلزامية فقط —
/// الاسم + سعر القطاعي + الكمية (الكمية عند الإضافة فقط).
/// الباقي اختياري بقيم افتراضية ذكية، مطوي تحت
/// «خيارات إضافية» حتى لا يمتلئ النموذج أمام التاجر:
/// سعر الشراء (تكلفة الرصيد الافتتاحي)، سعر الجملة (افتراضيًا
/// نفس القطاعي)، الوحدة (افتراضيًا «حبة»)، حد التنبيه
/// (افتراضيًا 5 وحدات)، أقل كمية للجملة.
///
/// التكلفة لا تُعدَّل يدويًا أبدًا — تتغير فقط بمتوسط التكلفة
/// عند استلام بضاعة، فلا خانة تكلفة في نموذج التعديل.
///
/// يرجع `true` إن حُفظ الصنف، و`false`/`null` إن أُلغي.
Future<bool?> showItemFormDialog({
  required BuildContext context,
  Item? existing,
}) {
  return showDialog<bool>(
    context: context,
    builder: (context) => _ItemFormDialog(existing: existing),
  );
}

class _ItemFormDialog extends ConsumerStatefulWidget {
  const _ItemFormDialog({this.existing});

  final Item? existing;

  @override
  ConsumerState<_ItemFormDialog> createState() => _ItemFormDialogState();
}

class _ItemFormDialogState extends ConsumerState<_ItemFormDialog> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _retailController;
  late final TextEditingController _quantityController;
  late final TextEditingController _purchaseController;
  late final TextEditingController _wholesaleController;
  late final TextEditingController _unitController;
  late final TextEditingController _thresholdController;
  late final TextEditingController _minWholesaleController;

  /// قاعدة البيانات والمستودع وحالة الاستخدام — تُلتقط في
  /// `initState` لأن `ref` لا يعمل داخل `dispose()`.
  late final Database _db;
  late final ItemRepository _itemsRepo;
  late final AddItemUseCase _addItem;

  String? _error;
  var _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _itemsRepo = ref.read(itemRepositoryProvider);
    _addItem = ref.read(addItemUseCaseProvider);
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _retailController = TextEditingController(
      text: existing == null
          ? ''
          : Money.poundsString(existing.retailPricePiasters),
    );
    _quantityController = TextEditingController();
    _purchaseController = TextEditingController();
    _wholesaleController = TextEditingController(
      text: existing?.wholesalePricePiasters == null
          ? ''
          : Money.poundsString(existing!.wholesalePricePiasters!),
    );
    _unitController = TextEditingController(text: existing?.unit ?? '');
    _thresholdController = TextEditingController(
      text: existing == null
          ? ''
          : Quantity(existing.alertThresholdMilli).format(),
    );
    _minWholesaleController = TextEditingController(
      text: existing?.minWholesaleQtyMilli == null
          ? ''
          : Quantity(existing!.minWholesaleQtyMilli!).format(),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _retailController.dispose();
    _quantityController.dispose();
    _purchaseController.dispose();
    _wholesaleController.dispose();
    _unitController.dispose();
    _thresholdController.dispose();
    _minWholesaleController.dispose();
    super.dispose();
  }

  String? _requiredValidator(String? value) {
    if (value == null || value.trim().isEmpty) {
      return StringsAr.requiredField;
    }
    return null;
  }

  String? _priceValidator(String? value, {bool required = true}) {
    if (value == null || value.trim().isEmpty) {
      return required ? StringsAr.requiredField : null;
    }
    if (Money.tryParsePoundsToPiasters(value) == null) {
      return StringsAr.invalidPrice;
    }
    return null;
  }

  String? _quantityValidator(String? value, {bool required = true}) {
    if (value == null || value.trim().isEmpty) {
      return required ? StringsAr.requiredField : null;
    }
    try {
      final qty = Quantity.fromDecimalString(value);
      if (qty.milli <= 0) return StringsAr.invalidQuantity;
    } on FormatException {
      return StringsAr.invalidQuantity;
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
      final retail = Money.tryParsePoundsToPiasters(_retailController.text)!;
      final wholesaleText = _wholesaleController.text.trim();
      final wholesale = wholesaleText.isEmpty
          ? null
          : Money.tryParsePoundsToPiasters(wholesaleText);
      final unitText = _unitController.text.trim();
      final thresholdText = _thresholdController.text.trim();
      final threshold = thresholdText.isEmpty
          ? 5000
          : Quantity.fromDecimalString(thresholdText).milli;
      final minWholesaleText = _minWholesaleController.text.trim();
      final minWholesale = minWholesaleText.isEmpty
          ? null
          : Quantity.fromDecimalString(minWholesaleText).milli;

      if (_isEdit) {
        final existing = widget.existing!;
        await _itemsRepo.update(
          _db,
          existing.copyWith(
            name: _nameController.text.trim(),
            unit: unitText.isEmpty ? StringsAr.defaultUnit : unitText,
            retailPricePiasters: retail,
            wholesalePricePiasters: wholesale,
            clearWholesalePrice: wholesale == null,
            alertThresholdMilli: threshold,
            minWholesaleQtyMilli: minWholesale,
            clearMinWholesaleQty: minWholesale == null,
            updatedAt: DateTime.now().toIso8601String(),
          ),
        );
      } else {
        final quantity =
            Quantity.fromDecimalString(_quantityController.text).milli;
        final purchaseText = _purchaseController.text.trim();
        final purchase = purchaseText.isEmpty
            ? null
            : Money.tryParsePoundsToPiasters(purchaseText);
        await _addItem.call(
          _db,
          name: _nameController.text.trim(),
          unit: unitText.isEmpty ? StringsAr.defaultUnit : unitText,
          retailPricePiasters: retail,
          wholesalePricePiasters: wholesale,
          initialQuantityMilli: quantity,
          purchasePricePiasters: purchase,
          alertThresholdMilli: threshold,
          minWholesaleQtyMilli: minWholesale,
        );
      }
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
    return AlertDialog(
      title: Text(_isEdit ? StringsAr.editItemTitle : StringsAr.addItemTitle),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('itemNameField'),
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: StringsAr.itemName,
                  hintText: StringsAr.itemNameHint,
                ),
                textInputAction: TextInputAction.next,
                validator: _requiredValidator,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('retailPriceField'),
                controller: _retailController,
                decoration: const InputDecoration(
                  labelText: StringsAr.retailPrice,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.next,
                validator: (v) => _priceValidator(v),
              ),
              if (!_isEdit) ...[
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('quantityField'),
                  controller: _quantityController,
                  decoration: const InputDecoration(
                    labelText: StringsAr.quantityLabel,
                    hintText: StringsAr.quantityHint,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.next,
                  validator: (v) => _quantityValidator(v),
                ),
              ],
              const SizedBox(height: 8),
              ExpansionTile(
                title: const Text(StringsAr.moreOptions),
                children: [
                  if (!_isEdit) ...[
                    TextFormField(
                      key: const Key('purchasePriceField'),
                      controller: _purchaseController,
                      decoration: const InputDecoration(
                        labelText: StringsAr.purchasePrice,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      textInputAction: TextInputAction.next,
                      validator: (v) =>
                          _priceValidator(v, required: false),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    key: const Key('wholesalePriceField'),
                    controller: _wholesaleController,
                    decoration: const InputDecoration(
                      labelText: StringsAr.wholesalePrice,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    validator: (v) => _priceValidator(v, required: false),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('unitField'),
                    controller: _unitController,
                    decoration: const InputDecoration(
                      labelText: StringsAr.unitLabel,
                      hintText: StringsAr.unitHint,
                    ),
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('alertThresholdField'),
                    controller: _thresholdController,
                    decoration: const InputDecoration(
                      labelText: StringsAr.alertThreshold,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.next,
                    validator: (v) =>
                        _quantityValidator(v, required: false),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('minWholesaleField'),
                    controller: _minWholesaleController,
                    decoration: const InputDecoration(
                      labelText: StringsAr.minWholesaleQty,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    validator: (v) =>
                        _quantityValidator(v, required: false),
                  ),
                ],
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
          key: const Key('itemFormSaveButton'),
          onPressed: _saving ? null : _save,
          child: const Text(StringsAr.save),
        ),
      ],
    );
  }
}
