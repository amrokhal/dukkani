import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../domain/repositories/repositories.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';

/// الإعدادات (الحد الأدنى فقط): اسم الدكان + العملة.
///
/// المرحلة 3: اسم الدكان يُحفظ نهائيًا في جدول `settings`
/// ويُحمَّل عند فتح الشاشة وعند الإقلاع.
/// العملة ثابتة: جنيه سوداني (SDG) — لا عملات أخرى في v1.
///
/// الحفظ صريح ومنتظَر (المرحلة 9): زر «حفظ» واضح، أو تأكيد
/// الإدخال، أو المغادرة (يعترضها `PopScope` فيحفظ أولًا إن
/// كان هناك تعديل) — فلا حفظ في `dispose()` بلا انتظار يضيع
/// عند إغلاق التطبيق فورًا. الاسم يُحفظ بعد `trim()`.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _nameController;

  /// قاعدة البيانات والمستودع — تُلتقطان في `initState` لأن `ref`
  /// لا يعمل داخل `dispose()`.
  late final Database _db;
  late final SettingsRepository _settingsRepo;

  /// صحيح إن عدّل المستخدم الاسم في هذه الزيارة ولم يُحفظ بعد —
  /// فيُحفظ عند التأكيد أو المغادرة، ويُتجاهل أي تحميل متأخر
  /// من قاعدة البيانات بعد بدء التعديل.
  var _edited = false;

  var _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _settingsRepo = ref.read(settingsRepositoryProvider);
    _nameController = TextEditingController(text: ref.read(shopNameProvider));
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSavedName());
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// يحمّل الاسم المحفوظ من قاعدة البيانات (إن وُجد) ويضعه
  /// في الحقل وفي شريط الداش بورد — ما لم يكن المستخدم قد بدأ
  /// التعديل، فلا يُستبدل ما كتبه بقراءة قديمة متأخرة.
  Future<void> _loadSavedName() async {
    late final String saved;
    try {
      saved = await _settingsRepo.getShopName(_db);
    } catch (e) {
      debugPrint('تعذّر تحميل اسم الدكان: $e');
      return;
    }
    if (!mounted || _edited) return;
    if (saved.isNotEmpty && saved != _nameController.text) {
      _nameController.text = saved;
      ref.read(shopNameProvider.notifier).state = saved;
    }
  }

  /// يحفظ الاسم مقصوصًا (`trim`) نهائيًا في قاعدة البيانات —
  /// منتظَرًا، فيعرف المتصل نجاحه من `_edited` (يصير false)
  /// أو فشله من `_saveError`. لا يُحفظ شيء إن لم يتغيّر الاسم.
  Future<void> _saveName() async {
    if (_saving || !_edited) return;
    final trimmed = _nameController.text.trim();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await _settingsRepo.setShopName(_db, trimmed);
      ref.read(shopNameProvider.notifier).state = trimmed;
      if (!mounted) return;
      setState(() {
        _edited = false;
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = friendlyErrorMessage(e);
      });
    }
  }

  void _onNameChanged(String value) {
    if (!_edited) {
      setState(() => _edited = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // تعديل غير محفوظ يعترض الرجوع: يُحفظ أولًا ثم يُغادَر.
      canPop: !_edited,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !_edited) return;
        await _saveName();
        // الحفظ الناجح وحده يسمح بالمغادرة؛ عند الفشل تبقى
        // الشاشة مع رسالة الخطأ ليعيد التاجر المحاولة.
        if (context.mounted && !_edited) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text(StringsAr.settings)),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: StringsAr.shopName,
                  hintText: StringsAr.shopNameHint,
                ),
                textInputAction: TextInputAction.done,
                onChanged: _onNameChanged,
                onSubmitted: (_) => _saveName(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('saveShopNameButton'),
                onPressed: _edited && !_saving ? _saveName : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 56),
                ),
                child: Text(
                  _saving ? StringsAr.saving : StringsAr.save,
                  style: const TextStyle(fontSize: 20),
                ),
              ),
              if (_saveError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _saveError!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Card(
                child: ListTile(
                  title: const Text(StringsAr.currency),
                  subtitle: const Text(
                    '${StringsAr.currencyName} (${StringsAr.currencyCode})',
                  ),
                  trailing: Text(
                    StringsAr.currencySymbol,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                StringsAr.settingsNote,
                style: TextStyle(fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
