import 'package:flutter/widgets.dart';

import 'core/startup/startup_gate.dart';

/// نقطة دخول «دكاني» — عربي RTL بالكامل، Material 3، خط Tajawal.
///
/// لا يُفتح أي مورد أصلي هنا: [StartupGate] يعرض شاشة تحميل أولًا،
/// ثم يفتح قاعدة البيانات بعد أول إطار، وأي خطأ تشغيل يظهر نصه
/// على الشاشة مع زر إعادة محاولة — لا قفل صامت أبدًا.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StartupGate());
}
