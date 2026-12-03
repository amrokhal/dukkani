import 'package:dukkani/core/startup/startup_gate.dart';
import 'package:dukkani/l10n/strings_ar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  // لا `pumpAndSettle` بعد ضخ البوابة: فتح القاعدة عمل قرص حقيقي
  // يتوقف في async المزيفة، ومؤشر التحميل يدور بلا نهاية.
  // انظر `test_helpers.dart` (`flushRealAsyncChain`).
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(StartupGate(openDatabase: openMemoryDb));
    await flushRealAsyncChain(tester);
  }

  /// الرجوع من الإعدادات بعد تعديل غير محفوظ.
  ///
  /// لا `pageBackAr` هنا: الرجوع يعترضه PopScope فيحفظ أولًا
  /// (منتظَرًا)، وحقل الاسم المركّز بمؤشره الوامض يبقي
  /// `pumpAndSettle` يدور بلا نهاية ما دام الحفظ معلقًا في
  /// async المزيفة — فالنقرة أولًا، ثم تفريغ حقيقي يكمل
  /// الحفظ والرجوع، ثم إكمال الحركة.
  Future<void> backFromSettings(WidgetTester tester) async {
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pump();
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
  }

  testWidgets('الإعدادات تعرض اسم الدكان والعملة جنيه سوداني',
      (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip(StringsAr.settings));
    await tester.pumpAndSettle();

    expect(find.text(StringsAr.shopName), findsOneWidget);
    expect(find.textContaining(StringsAr.currencyCode), findsOneWidget);
    // الاسم والرمز في سطر واحد «جنيه سوداني (SDG)» — مطابقة جزئية.
    expect(find.textContaining(StringsAr.currencyName), findsOneWidget);
  });

  testWidgets('كتابة اسم الدكان تظهره في شريط الداش بورد', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip(StringsAr.settings));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'دكان الحاج أحمد',
    );
    await tester.pump();

    await backFromSettings(tester);
    expect(find.text('دكان الحاج أحمد'), findsOneWidget);
  });

  testWidgets('اسم الدكان يبقى بعد إعادة فتح التطبيق', (tester) async {
    // قاعدة واحدة مشتركة تحاكي ملف قاعدة البيانات على التلفون.
    final sharedDb = (await tester.runAsync(openMemoryDb))!;
    addTearDown(sharedDb.close);

    await tester.pumpWidget(StartupGate(openDatabase: () async => sharedDb));
    await flushRealAsyncChain(tester);

    await tester.tap(find.byTooltip(StringsAr.settings));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'دكان النور',
    );
    await tester.pump();

    // المغادرة تحفظ الاسم (PopScope يحفظ أولًا منتظَرًا) —
    // إكمال الحفظ أولًا قبل إعادة الفتح، حتى لا يقرأ الإقلاع
    // الجديد قيمة قديمة.
    await backFromSettings(tester);
    expect(find.text('دكان النور'), findsOneWidget);

    // إعادة فتح التطبيق بنفس قاعدة البيانات.
    await tester.pumpWidget(StartupGate(openDatabase: () async => sharedDb));
    await flushRealAsyncChain(tester);

    expect(find.text('دكان النور'), findsOneWidget);
  });

  testWidgets('زر الحفظ يحفظ الاسم صراحةً بلا مغادرة', (tester) async {
    final sharedDb = (await tester.runAsync(openMemoryDb))!;
    addTearDown(sharedDb.close);

    await tester.pumpWidget(StartupGate(openDatabase: () async => sharedDb));
    await flushRealAsyncChain(tester);

    await tester.tap(find.byTooltip(StringsAr.settings));
    await tester.pumpAndSettle();

    // زر الحفظ معطّل قبل أي تعديل.
    final saveButton = find.byKey(const Key('saveShopNameButton'));
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNull);

    await tester.enterText(
      find.byType(TextField).first,
      'دكان الأمل',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(saveButton).onPressed, isNotNull);

    await tester.tap(saveButton);
    await flushRealAsyncChain(tester);
    await tester.pump();

    // حُفظ وبقيت الشاشة — والاسم يظهر في الداش بورد بعد الرجوع.
    await pageBackAr(tester);
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    expect(find.text('دكان الأمل'), findsOneWidget);
  });

  testWidgets('الاسم بمسافات زائدة يُحفظ مقصوصًا', (tester) async {
    // قاعدة واحدة مشتركة تحاكي ملف قاعدة البيانات على التلفون.
    final sharedDb = (await tester.runAsync(openMemoryDb))!;
    addTearDown(sharedDb.close);

    await tester.pumpWidget(StartupGate(openDatabase: () async => sharedDb));
    await flushRealAsyncChain(tester);

    await tester.tap(find.byTooltip(StringsAr.settings));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      '  دكان النور  ',
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('saveShopNameButton')));
    await flushRealAsyncChain(tester);
    await tester.pump();

    // المغادرة بلا تعديل معلّق (حُفظ أصلًا) — والاسم المقصوص
    // يظهر في الداش بورد.
    await pageBackAr(tester);
    await flushRealAsyncChain(tester);
    await tester.pumpAndSettle();
    expect(find.text('دكان النور'), findsOneWidget);
    expect(find.text('  دكان النور  '), findsNothing);

    // إعادة فتح التطبيق بنفس قاعدة البيانات: الاسم المحفوظ مقصوص.
    await tester.pumpWidget(StartupGate(openDatabase: () async => sharedDb));
    await flushRealAsyncChain(tester);
    expect(find.text('دكان النور'), findsOneWidget);
  });
}
