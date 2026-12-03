import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../../l10n/strings_ar.dart';
import '../database/app_database.dart';
import '../theme/app_theme.dart';
import '../../presentation/app.dart';

/// بوابة الإقلاع: تفتح الواجهة أولًا (شاشة تحميل)، ثم تفتح قاعدة
/// البيانات بعد أول إطار.
///
/// النمط من تحميل v1.0.2 (درس الإغلاق الصامت): أي خطأ تجهيز يظهر
/// نصه على الشاشة مع زر إعادة محاولة بدل الإغلاق الغامض — فيصير
/// سبب العطل مرئيًا وقابلًا للإبلاغ عنه.
///
/// [openDatabase] قابلة للحقن في الاختبارات (قاعدة في الذاكرة،
/// أو دالة ترمي عمدًا لاختبار شاشة الخطأ).
class StartupGate extends StatefulWidget {
  const StartupGate({
    super.key,
    this.openDatabase = AppDatabase.open,
  });

  /// يفتح قاعدة البيانات — قابل للحقن في الاختبارات.
  final Future<Database> Function() openDatabase;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  Database? _database;
  Object? _error;
  StackTrace? _stackTrace;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    try {
      final database = await widget.openDatabase();
      if (!mounted) return;
      setState(() {
        _database = database;
        _error = null;
        _stackTrace = null;
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _stackTrace = st;
      });
    }
  }

  void _retry() {
    setState(() {
      _error = null;
      _stackTrace = null;
    });
    _initialize();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _buildErrorScreen();
    if (_database == null) return _buildLoadingScreen();
    return DukkaniApp(database: _database!);
  }

  Widget _buildLoadingScreen() {
    return MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('ar'),
      supportedLocales: const <Locale>[Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                StringsAr.appName,
                style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 24),
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text(StringsAr.startupLoading),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorScreen() {
    final detail = [
      _error.toString(),
      if (_stackTrace != null) _stackTrace.toString(),
    ].join('\n');
    return MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('ar'),
      supportedLocales: const <Locale>[Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        appBar: AppBar(title: const Text(StringsAr.appName)),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 12),
              const Text(
                StringsAr.startupFailed,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                StringsAr.startupErrorHint,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(detail),
                ),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _retry,
                child: const Text(StringsAr.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
