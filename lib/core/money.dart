/// قيمة مالية — تُحفظ دائمًا كعدد صحيح بالقروش (1 جنيه = 100 قرش).
///
/// لا يُستخدم `double` أبدًا للمال في أي طبقة.
/// العرض بالأرقام الغربية (0-9) مع فواصل آلاف ولحق «ج.س».
class Money {
  /// المبلغ بالقروش. قد يكون سالبًا في قيود الدفتر (مرتجع / إلغاء).
  final int piasters;

  const Money(this.piasters);

  /// إنشاء من جنيهات صحيحة (مثال: 30 جنيهًا = 3000 قرش).
  ///
  /// ضرب محمي من الفيض: `pounds * 100` كان يلتف بصمت عند تجاوز 64 بت.
  factory Money.fromPounds(int pounds) {
    if (pounds.abs() > maxPounds) {
      throw ArgumentError('المبلغ يتجاوز الحد الأقصى: $pounds جنيهًا');
    }
    return Money(pounds * 100);
  }

  /// أكبر عدد جنيهات يتحول إلى قروش دون فيض (64 بت).
  static const int maxPounds = 92233720368547758;

  static const Money zero = Money(0);

  /// أكبر قيمة `int` في Dart (64 بت موقّعة) — للفحص قبل الجمع/الطرح.
  static const int maxInt64 = 9223372036854775807;
  static const int minInt64 = -9223372036854775808;

  /// جمع محمي من الفيض: `int` في Dart يلتف بصمت فوق 64 بت.
  /// يُرمى [ArgumentError] عند التجاوز بدل قيمة ملتفّة.
  Money operator +(Money other) {
    final result = BigInt.from(piasters) + BigInt.from(other.piasters);
    if (result > BigInt.from(maxInt64) || result < BigInt.from(minInt64)) {
      throw ArgumentError('المبلغ يتجاوز الحد الأقصى');
    }
    return Money(result.toInt());
  }

  /// طرح محمي من الفيض (كالجمع).
  Money operator -(Money other) {
    final result = BigInt.from(piasters) - BigInt.from(other.piasters);
    if (result > BigInt.from(maxInt64) || result < BigInt.from(minInt64)) {
      throw ArgumentError('المبلغ يتجاوز الحد الأقصى');
    }
    return Money(result.toInt());
  }

  Money operator -() {
    if (piasters == minInt64) {
      throw ArgumentError('المبلغ يتجاوز الحد الأقصى');
    }
    return Money(-piasters);
  }

  bool operator <(Money other) => piasters < other.piasters;

  bool operator <=(Money other) => piasters <= other.piasters;

  bool operator >(Money other) => piasters > other.piasters;

  bool operator >=(Money other) => piasters >= other.piasters;

  bool get isZero => piasters == 0;

  bool get isPositive => piasters > 0;

  bool get isNegative => piasters < 0;

  /// تنسيق للعرض: أرقام غربية بفواصل آلاف + «ج.س».
  /// مثال: 3000 قرش ← «30 ج.س» — 125000 قرش ← «1,250 ج.س».
  String format() {
    final abs = piasters.abs();
    final pounds = abs ~/ 100;
    final cents = abs % 100;
    final grouped = _groupThousands(pounds);
    final sign = piasters < 0 ? '-' : '';
    if (cents == 0) {
      return '$sign$grouped ج.س';
    }
    return '$sign$grouped.${cents.toString().padLeft(2, '0')} ج.س';
  }

  static String _groupThousands(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buffer.write(',');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  /// تنسيق سريع من قروش خام.
  static String formatPiasters(int piasters) => Money(piasters).format();

  /// نص جنيهات قابل لإعادة التحليل: 3000 قرش ← «30»، 3050 ← «30.50».
  /// (عكس `format()` الذي يضيف فواصل آلاف فلا يُعاد تحليله.)
  /// الإشارة صريحة مع القيمة المطلقة: −50 قرشًا ← «-0.50» لا «0.50»
  /// (القسمة `~/` تقطع نحو الصفر فتفقد الإشارة دون الوحدة).
  static String poundsString(int piasters) {
    final sign = piasters < 0 ? '-' : '';
    final abs = piasters.abs();
    final pounds = abs ~/ 100;
    final cents = abs % 100;
    if (cents == 0) return '$sign$pounds';
    return '$sign$pounds.${cents.toString().padLeft(2, '0')}';
  }

  /// تحويل نص جنيهات (مثال «30» أو «30.5») إلى قروش.
  ///
  /// يقبل الأرقام المشرقية (٣٠٫٥) والفاصلة العشرية العربية «٫».
  /// قاعدة الفاصلة موحّدة مع الكميات: `,` فاصل آلاف يُزال
  /// («1,250» = 1250 جنيهًا، و«1,250.50» = 1250.50)، و`.` و`٫`
  /// فاصل عشري. فاصلة واحدة تليها خانة أو خانتان بلا نقطة
  /// («30,5») تُقرأ عشرية كما كان — توافقًا مع الإدخال القديم؛
  /// أما فاصلة آلاف فتليها مجموعات من 3 أرقام حصرًا.
  /// يرفض التدوين العلمي (`e`/`E`)، ويرجع null عند إدخال غير
  /// صالح، أو صفر/سالب، أو أكثر من خانتين عشريتين (السعر يُكتب
  /// بقرشين كحد أقصى)، أو تجاوز الحد الأقصى.
  static int? tryParsePoundsToPiasters(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    // التدوين العلمي مرفوض: `double.tryParse` يقبله، والسعر
    // يُكتب أرقامًا عادية فقط.
    if (s.contains('e') || s.contains('E')) return null;
    const eastern = '٠١٢٣٤٥٦٧٨٩';
    const western = '0123456789';
    for (var i = 0; i < eastern.length; i++) {
      s = s.replaceAll(eastern[i], western[i]);
    }
    s = s.replaceAll('٫', '.');
    if (s.contains(',')) {
      if (s.contains('.')) {
        // «1,250.50»: الفواصل آلاف تُزال أولًا ثم يُحلَّل الكسر.
        s = s.replaceAll(',', '');
      } else if (RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(s)) {
        s = s.replaceAll(',', '');
      } else if (RegExp(r'^\d+,\d{1,2}$').hasMatch(s)) {
        s = s.replaceFirst(',', '.');
      } else {
        return null;
      }
    }
    final dot = s.indexOf('.');
    if (dot >= 0 && s.length - dot - 1 > 2) return null;
    final value = double.tryParse(s);
    if (value == null || !value.isFinite || value <= 0) return null;
    if (value > maxPounds) return null;
    final piasters = (value * 100).round();
    if (piasters <= 0) return null;
    return piasters;
  }

  @override
  bool operator ==(Object other) =>
      other is Money && other.piasters == piasters;

  @override
  int get hashCode => piasters.hashCode;

  @override
  String toString() => 'Money($piasters piasters)';
}
