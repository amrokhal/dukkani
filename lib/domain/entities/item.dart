import '../../core/search/normalize.dart';

/// صنف في الدكان — بيانات ثابتة، ليست رصيدًا.
///
/// المخزون لا يُخزَّن هنا أبدًا؛ يُحسب دائمًا من `ledger_entries`.
/// التكلفة `costPricePiasters` متوسط تكلفة متحرك (NULL = غير معروفة،
/// والربح يظهر «—» للأصناف بلا تكلفة).
class Item {
  const Item({
    required this.id,
    required this.name,
    required this.nameNormalized,
    this.unit = 'حبة',
    required this.retailPricePiasters,
    this.wholesalePricePiasters,
    this.costPricePiasters,
    this.alertThresholdMilli = 5000,
    this.minWholesaleQtyMilli,
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
  });

  /// إنشاء صنف جديد من مدخلات الواجهة (المرحلة 4).
  /// الاسم يُطبَّع للبحث؛ الباقي افتراضيات ذكية.
  factory Item.create({
    required String id,
    required String name,
    String unit = 'حبة',
    required int retailPricePiasters,
    int? wholesalePricePiasters,
    int? costPricePiasters,
    int alertThresholdMilli = 5000,
    int? minWholesaleQtyMilli,
    required String createdAt,
  }) {
    return Item(
      id: id,
      name: name.trim(),
      nameNormalized: normalizeArabic(name),
      unit: unit,
      retailPricePiasters: retailPricePiasters,
      wholesalePricePiasters: wholesalePricePiasters,
      costPricePiasters: costPricePiasters,
      alertThresholdMilli: alertThresholdMilli,
      minWholesaleQtyMilli: minWholesaleQtyMilli,
      createdAt: createdAt,
      updatedAt: createdAt,
    );
  }

  final String id;

  /// الاسم الأصلي بالعربي كما كتبه التاجر.
  final String name;

  /// الاسم بعد التطبيع (توحيد الألف، إزالة الهمزات والتشكيل، ة/ه، ى/ي)
  /// — للبحث.
  final String nameNormalized;

  /// الوحدة الأساسية الوحيدة للتخزين (شوال، كرتونة، حبة، كيلو…).
  final String unit;

  /// سعر القطاعي بالقروش، للوحدة الأساسية.
  final int retailPricePiasters;

  /// سعر الجملة بالقروش؛ NULL = نفس سعر القطاعي.
  final int? wholesalePricePiasters;

  /// متوسط التكلفة بالقروش؛ NULL = غير معروف.
  final int? costPricePiasters;

  /// حد التنبيه بالملي-وحدات (الافتراضي 5 وحدات = 5000).
  final int alertThresholdMilli;

  /// حد أدنى اختياري لكمية الجملة (مثال: 12 حبة)؛ NULL = بلا حد.
  final int? minWholesaleQtyMilli;

  /// حذف ناعم — لا حذف نهائي لصنف له حركات.
  final bool isActive;

  /// ISO 8601.
  final String createdAt;

  /// ISO 8601.
  final String updatedAt;

  /// سعر الجملة الفعّال: سعر الجملة إن وُجد، وإلا سعر القطاعي.
  int get effectiveWholesalePrice =>
      wholesalePricePiasters ?? retailPricePiasters;

  /// هل يُعرض خيار «جملة» لهذه الكمية؟ (حد أدنى غير مُبلغ).
  bool wholesaleAllowedFor(int quantityMilli) {
    final min = minWholesaleQtyMilli;
    if (min == null) return true;
    return quantityMilli >= min;
  }

  /// هل المخزون الحالي ناقص (أقل من حد التنبيه أو يساويه)؟
  bool isLowStock(int stockMilli) => stockMilli <= alertThresholdMilli;

  Item copyWith({
    String? name,
    String? unit,
    int? retailPricePiasters,
    int? wholesalePricePiasters,
    bool clearWholesalePrice = false,
    int? costPricePiasters,
    bool clearCostPrice = false,
    int? alertThresholdMilli,
    int? minWholesaleQtyMilli,
    bool clearMinWholesaleQty = false,
    bool? isActive,
    String? updatedAt,
  }) {
    return Item(
      id: id,
      name: name ?? this.name,
      nameNormalized:
          name == null ? nameNormalized : normalizeArabic(name),
      unit: unit ?? this.unit,
      retailPricePiasters: retailPricePiasters ?? this.retailPricePiasters,
      wholesalePricePiasters: clearWholesalePrice
          ? null
          : (wholesalePricePiasters ?? this.wholesalePricePiasters),
      costPricePiasters: clearCostPrice
          ? null
          : (costPricePiasters ?? this.costPricePiasters),
      alertThresholdMilli: alertThresholdMilli ?? this.alertThresholdMilli,
      minWholesaleQtyMilli: clearMinWholesaleQty
          ? null
          : (minWholesaleQtyMilli ?? this.minWholesaleQtyMilli),
      isActive: isActive ?? this.isActive,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'name_normalized': nameNormalized,
      'unit': unit,
      'retail_price_piasters': retailPricePiasters,
      'wholesale_price_piasters': wholesalePricePiasters,
      'cost_price_piasters': costPricePiasters,
      'alert_threshold_milli': alertThresholdMilli,
      'min_wholesale_qty_milli': minWholesaleQtyMilli,
      'is_active': isActive ? 1 : 0,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  factory Item.fromMap(Map<String, Object?> map) {
    return Item(
      id: map['id'] as String,
      name: map['name'] as String,
      nameNormalized: map['name_normalized'] as String,
      unit: map['unit'] as String,
      retailPricePiasters: map['retail_price_piasters'] as int,
      wholesalePricePiasters: map['wholesale_price_piasters'] as int?,
      costPricePiasters: map['cost_price_piasters'] as int?,
      alertThresholdMilli: map['alert_threshold_milli'] as int,
      minWholesaleQtyMilli: map['min_wholesale_qty_milli'] as int?,
      isActive: (map['is_active'] as int) == 1,
      createdAt: map['created_at'] as String,
      updatedAt: map['updated_at'] as String,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Item &&
      other.id == id &&
      other.name == name &&
      other.retailPricePiasters == retailPricePiasters &&
      other.costPricePiasters == costPricePiasters;

  @override
  int get hashCode =>
      Object.hash(id, name, retailPricePiasters, costPricePiasters);

  @override
  String toString() => 'Item($id, $name)';
}
