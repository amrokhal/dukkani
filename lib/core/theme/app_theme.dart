import 'package:material_ui/material_ui.dart';

/// السمة الهادئة الواحدة لكل التطبيق (سكيل `ui_ux_designer`).
///
/// لوحة كحلي/أخضر/ذهبي هادئة — نفس عائلة معاينة الداش بورد.
/// Material 3، خط Tajawal في كل مكان، نص كبير وأهداف لمس ≥ 56dp
/// لأن المستخدم تاجر بسيط يقرأ ويضغط بيد واحدة على تلفون متوسط.
class AppTheme {
  AppTheme._();

  static const Color navy = Color(0xFF1B2A4A);
  static const Color navyLight = Color(0xFF24365E);
  static const Color green = Color(0xFF2E7D5B);
  static const Color gold = Color(0xFFC9A227);
  static const Color background = Color(0xFFF7F5EF);
  static const Color cardBackground = Colors.white;

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: navy,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Tajawal',
      colorScheme: colorScheme.copyWith(
        primary: navy,
        secondary: green,
        tertiary: gold,
      ),
      scaffoldBackgroundColor: background,
      cardColor: cardBackground,
      appBarTheme: const AppBarTheme(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: 26,
          fontWeight: FontWeight.bold,
        ),
        titleLarge: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: 20,
          fontWeight: FontWeight.bold,
        ),
        titleMedium: TextStyle(
          fontFamily: 'Tajawal',
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
        bodyLarge: TextStyle(fontFamily: 'Tajawal', fontSize: 18),
        bodyMedium: TextStyle(fontFamily: 'Tajawal', fontSize: 16),
        labelLarge: TextStyle(fontFamily: 'Tajawal', fontSize: 18),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(88, 56),
          textStyle: const TextStyle(fontSize: 18, fontFamily: 'Tajawal'),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(88, 56),
          textStyle: const TextStyle(fontSize: 18, fontFamily: 'Tajawal'),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }
}
