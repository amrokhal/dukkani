import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// تحميل الخطوط الحقيقية (Tajawal + أيقونات Material) في الاختبارات،
/// حتى تُعرض النصوص العربية بالخط الفعلي بدل مربعات الحروف البديلة.
/// (نفس النمط المجرَّب في DAYN.)
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tajawal = FontLoader('Tajawal')
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Medium.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
  await tajawal.load();

  // أيقونات Material — المفتاح الصحيح في حزمة الاختبار.
  try {
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  } catch (_) {
    // تجاهل — الأيقونات ليست حرجة.
  }

  await testMain();
}
