import 'package:go_router/go_router.dart';

import 'screens/backup_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/items_stock_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/returns_screen.dart';
import 'screens/sale_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/stocktake_screen.dart';

/// التنقل (المرحلة 2).
///
/// قرار التصميم: لا شريط تنقل سفلي — التنقل الأساسي أزرار كبيرة
/// على الداش بورد (الأبسط لتاجر لا يعرف التكنولوجيا)، والإعدادات
/// من أيقونة الترس في الشريط العلوي.
///
/// الأصناف والمخزون شاشة حقيقية من المرحلة 4؛ البيع شاشة حقيقية
/// من المرحلة 5؛ المصروفات شاشة حقيقية من المرحلة 6؛ الجرد
/// شاشة حقيقية من المرحلة 7؛ التقارير والنسخ الاحتياطي
/// شاشتان حقيقيتان من المرحلة 8؛ المرتجع شاشة حقيقية
/// من المرحلة 9.
///
/// قرار المستخدم 2026-12-03 18:00 CAT: الأصناف والمخزون شاشة
/// واحدة مدمجة «الأصناف والمخزون» — لا مسار `/stock` منفصل.
GoRouter buildRouter() {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        path: '/sale',
        builder: (context, state) => const SaleScreen(),
      ),
      GoRoute(
        path: '/items-stock',
        builder: (context, state) => const ItemsStockScreen(),
      ),
      GoRoute(
        path: '/expenses',
        builder: (context, state) => const ExpensesScreen(),
      ),
      GoRoute(
        path: '/stocktake',
        builder: (context, state) => const StocktakeScreen(),
      ),
      GoRoute(
        path: '/reports',
        builder: (context, state) => const ReportsScreen(),
      ),
      GoRoute(
        path: '/returns',
        builder: (context, state) => const ReturnsScreen(),
      ),
      GoRoute(
        path: '/backup',
        builder: (context, state) => const BackupScreen(),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
  );
}
