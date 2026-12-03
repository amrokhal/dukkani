import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../core/theme/app_theme.dart';
import '../l10n/strings_ar.dart';
import 'providers/providers.dart';
import 'router.dart';

/// جذر التطبيق — عربي RTL بالكامل، سمة هادئة، خط Tajawal.
///
/// قاعدة البيانات تُمرَّر من بوابة الإقلاع (أو من الاختبارات بقاعدة
/// في الذاكرة) — لا يُفتح أي مورد أصلي أثناء بناء الواجهة نفسها.
class DukkaniApp extends StatefulWidget {
  const DukkaniApp({
    super.key,
    required this.database,
    this.overrides = const [],
  });

  final Database database;
  final List<Override> overrides;

  @override
  State<DukkaniApp> createState() => _DukkaniAppState();
}

class _DukkaniAppState extends State<DukkaniApp> {
  late final _router = buildRouter();

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(widget.database),
        ...widget.overrides,
      ],
      child: MaterialApp.router(
        title: StringsAr.appName,
        theme: AppTheme.light(),
        // العربية أولًا واتجاه RTL إجباري.
        locale: const Locale('ar'),
        supportedLocales: const <Locale>[Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => _SettingsBootstrap(
          child: child ?? const SizedBox.shrink(),
        ),
        routerConfig: _router,
      ),
    );
  }
}

/// يحمّل اسم الدكان المحفوظ من قاعدة البيانات مرة واحدة عند الإقلاع
/// ويضعه في [shopNameProvider] ليظهر في شريط الداش بورد.
///
/// (المرحلة 3: الحفظ الدائم في جدول `settings`.)
class _SettingsBootstrap extends ConsumerStatefulWidget {
  const _SettingsBootstrap({required this.child});

  final Widget child;

  @override
  ConsumerState<_SettingsBootstrap> createState() =>
      _SettingsBootstrapState();
}

class _SettingsBootstrapState extends ConsumerState<_SettingsBootstrap> {
  var _loaded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final db = ref.read(databaseProvider);
    final repo = ref.read(settingsRepositoryProvider);
    try {
      final name = await repo.getShopName(db);
      if (!mounted || name.isEmpty) return;
      ref.read(shopNameProvider.notifier).state = name;
    } catch (e) {
      // اسم الدكان تجميلي — فشل تحميله لا يمنع فتح التطبيق،
      // ويبقى العنوان الافتراضي «دكاني».
      debugPrint('تعذّر تحميل اسم الدكان: $e');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
