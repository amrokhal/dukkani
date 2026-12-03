/// كمية — تُحفظ دائمًا كعدد صحيح بالملي-وحدة (×1000).
///
/// مثال: 1.250 كجم = 1250. لا يُستخدم `double` للكميات في الحسابات.
///
/// قاعدة التقريب لإجمالي السطر:
/// `line_total = (quantity_milli * unit_price + 500) / 1000`
/// (تقريب لأقرب قرش، والقسمة صحيحة تقطع الكسر في SQLite وDart معًا).
class Quantity {
  /// الكمية ×1000.
  final int milli;

  const Quantity(this.milli);

  /// تحويل نص عشري إلى ملي-وحدة.
  /// يقبل «1.5» و«2» و«0.25» و«1.250»، والأرقام العربية المشرقية (١.٥)
  /// والفاصلة العشرية العربية «٫». يُرمى [FormatException] عند إدخال غير صالح.
  ///
  /// قاعدة الفاصلة موحّدة مع المال: `,` فاصل آلاف يُزال
  /// («1,250» = 1250 وحدة = 1250000 ملي)، و`.` و`٫` فاصل عشري.
  /// فاصلة واحدة تليها 1–3 خانات بلا نقطة («1,5») تُقرأ عشرية
  /// كما كان — توافقًا مع الإدخال القديم.
  /// أكثر من 3 خانات عشرية مرفوض بخطأ (لا تقريب صامت)، كما يرفض
  /// المال أكثر من خانتين. التدوين العلمي (`e`/`E`) مرفوض.
  ///
  /// الكمية القصوى 1,000,000 وحدة كاملة — أعلى بكثير من أي كمية دكان.
  /// القيم غير المنتهية (مثل `1e400`) والقيم المنتهية الضخمة تُرفض
  /// بـ [FormatException] بدل خطأ خام أو قصّ صامت.
  static const int maxMilli = 1000000000;

  factory Quantity.fromDecimalString(String input) {
    var s = input.trim();
    if (s.contains('e') || s.contains('E')) {
      throw FormatException('كمية غير صالحة: $input');
    }
    // تحويل الأرقام العربية المشرقية إلى غربية.
    const eastern = '٠١٢٣٤٥٦٧٨٩';
    const western = '0123456789';
    for (var i = 0; i < eastern.length; i++) {
      s = s.replaceAll(eastern[i], western[i]);
    }
    s = s.replaceAll('٫', '.');
    if (s.contains(',')) {
      if (s.contains('.')) {
        // «1,250.5»: الفواصل آلاف تُزال أولًا.
        s = s.replaceAll(',', '');
      } else if (RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(s)) {
        s = s.replaceAll(',', '');
      } else if (RegExp(r'^\d+,\d{1,3}$').hasMatch(s)) {
        s = s.replaceFirst(',', '.');
      } else {
        throw FormatException('كمية غير صالحة: $input');
      }
    }
    // أكثر من 3 خانات عشرية: رفض لا تقريب صامت.
    final dot = s.indexOf('.');
    if (dot >= 0 && s.length - dot - 1 > 3) {
      throw FormatException('كمية غير صالحة: $input');
    }
    final value = double.tryParse(s);
    if (value == null || !value.isFinite || value <= 0) {
      throw FormatException('كمية غير صالحة: $input');
    }
    if (value > maxMilli / 1000) {
      throw FormatException('كمية غير صالحة: $input');
    }
    // تقريب لأقرب ملي-وحدة (3 خانات عشرية كحد أقصى).
    final milli = (value * 1000).round();
    if (milli <= 0 || milli > maxMilli) {
      throw FormatException('كمية غير صالحة: $input');
    }
    return Quantity(milli);
  }

  /// الكمية كعدد عشري للعرض فقط (لا يُستخدم في الحسابات المالية).
  double get asDecimal => milli / 1000;

  /// إجمالي السطر بالقروش لسعر وحدة معطى (بالقروش)، مع التقريب لأقرب قرش.
  int lineTotal(int unitPricePiasters) =>
      lineTotalFor(milli, unitPricePiasters);

  /// قاعدة التقريب المشتركة بين كود التطبيق وقيود SQLite.
  ///
  /// ضرب محمي من الفيض: ضرب `int` في Dart يلتف بصمت عند تجاوز 64 بت،
  /// فكان إجمالي سطر بكمية وسعر ضخمين يُحسب خطأً بدل الرفض.
  /// يُرمى [ArgumentError] عند الفيض، وعند كمية أو سعر سالبين
  /// (الكمية والسعر مدخلات موجبة دائمًا — السالب خطأ برمجي).
  static int lineTotalFor(int quantityMilli, int unitPricePiasters) {
    if (quantityMilli < 0 || unitPricePiasters < 0) {
      throw ArgumentError(
        'الكمية والسعر لا يكونان سالبين: '
        '$quantityMilli × $unitPricePiasters',
      );
    }
    if (quantityMilli > 0 &&
        unitPricePiasters > (maxInt64 - 500) ~/ quantityMilli) {
      throw ArgumentError(
        'إجمالي السطر يتجاوز الحد الأقصى: '
        '$quantityMilli × $unitPricePiasters',
      );
    }
    return (quantityMilli * unitPricePiasters + 500) ~/ 1000;
  }

  /// أكبر قيمة `int` في Dart (64 بت موقّعة).
  static const int maxInt64 = 9223372036854775807;

  /// تنسيق للعرض بدون أصفار زائدة: 1500 ← «1.5»، 1000 ← «1»، 1250 ← «1.25».
  /// الإشارة صريحة مع القيمة المطلقة: −500 ملي ← «-0.5» لا «0.5»
  /// (القسمة `~/` تقطع نحو الصفر فتفقد الإشارة دون الوحدة).
  String format() {
    final sign = milli < 0 ? '-' : '';
    final abs = milli.abs();
    final whole = abs ~/ 1000;
    final fraction = abs % 1000;
    if (fraction == 0) {
      return '$sign$whole';
    }
    final frac = fraction.toString().padLeft(3, '0');
    return '$sign$whole.${frac.replaceAll(RegExp(r'0+$'), '')}';
  }

  /// تنسيق مع الوحدة الحرة: «1.5 كجم».
  String formatWithUnit(String unit) => '${format()} $unit';

  @override
  bool operator ==(Object other) =>
      other is Quantity && other.milli == milli;

  @override
  int get hashCode => milli.hashCode;

  @override
  String toString() => 'Quantity($milli milli)';
}
