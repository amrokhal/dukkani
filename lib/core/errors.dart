/// أخطاء المجال الخاصة بدكاني — تُترجم إلى رسائل عربية في الواجهة
/// عبر [StringsAr] في المراحل اللاحقة. لا تُعرض رسائل استثناءات
/// تقنية للمستخدم.
library;

/// خطأ عام في دكاني.
class DukkaniException implements Exception {
  final String message;
  const DukkaniException(this.message);

  @override
  String toString() => 'DukkaniException: $message';
}

/// إدخال غير صالح (كمية ≤ 0، سعر سالب، صنف غير نشط، مرتجع يتجاوز المباع...).
class InvalidInputException extends DukkaniException {
  const InvalidInputException(super.message);
}

/// السجل المطلوب غير موجود.
class NotFoundException extends DukkaniException {
  const NotFoundException(super.message);
}

/// الكمية المطلوبة أكبر من المخزون — البيع يُرفض قبل الحفظ،
/// ولا يُسجَّل بيع بالسالب أبدًا (قاعدة «لا رصيد سالب»).
class InsufficientStockException extends DukkaniException {
  /// المخزون الحالي بالملي-وحدات وقت الرفض.
  final int currentStockMilli;

  const InsufficientStockException(
    super.message, {
    required this.currentStockMilli,
  });
}
