import 'package:dukkani/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// يفتح قاعدة بيانات في الذاكرة لاختبارات الويدجت (مضيف Linux).
/// استدعِ `sqfliteFfiInit()` في `setUpAll` قبل استخدامه.
Future<Database> openMemoryDb() async {
  return AppDatabase.open(
    factory: databaseFactoryFfi,
    path: inMemoryDatabasePath,
  );
}

/// يمنح منطقة async الحقيقية وقتًا لإكمال عمل قاعدة البيانات الذي بدأ
/// داخل شاشة (initState) أو من حدث — ثم يعيد بناء الواجهة.
///
/// ضروري في اختبارات الواجهة: منطقة async المزيفة في testWidgets
/// توقف عمل sqflite_ffi حتى يُستدعى runAsync — فـ `pumpAndSettle`
/// بعد ضخ بوابة الإقلاع يتوقف للأبد لأن مؤشر التحميل يدور بلا نهاية
/// بينما فتح القاعدة الحقيقي لم يُمنح دورة حقيقية. (النمط مجرَّب
/// في تحميل: `flushRealAsyncChain`.)
Future<void> flushRealAsync(WidgetTester tester, [int ms = 300]) async {
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: ms)),
  );
  await tester.pump();
}

/// يفرّغ سلسلة عمل قرص حقيقي متعددة الخطوات. كل خطوة `await` على
/// قرص حقيقي تحتاج دورة تفريغ خاصة بها: إكمالها في runAsync يجدول
/// استمرارها كمهمة دقيقة في المنطقة المزيفة، ولا يعمل إلا `pump`
/// التالي — فتكرار التفريغ يقدّم السلسلة خطوةً في كل مرة.
Future<void> flushRealAsyncChain(
  WidgetTester tester, {
  int steps = 6,
  int ms = 300,
}) async {
  for (var i = 0; i < steps; i++) {
    await flushRealAsync(tester, ms);
  }
}

/// يرجع صفحة للخلف بضغطة زر الرجوع في شريط التطبيق.
///
/// `tester.pageBack()` لا يعمل هنا: هو يبحث عن تلميح 'Back'
/// الإنجليزي، أما التطبيق عربي فتلميح زر الرجوع فيه 'رجوع'
/// (`MaterialLocalizations` العربية). النقر على 'رجوع' هو السلوك
/// نفسه الذي يفعله المستخدم على الجهاز الحقيقي.
Future<void> pageBackAr(WidgetTester tester) async {
  final backButton = find.byTooltip('رجوع');
  expect(backButton, findsOneWidget);
  await tester.tap(backButton);
  await tester.pumpAndSettle();
}
