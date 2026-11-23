import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Black + red design tokens.
class AppColors {
  static const bg = Color(0xFF07070A);
  static const surface = Color(0xFF111116);
  static const card = Color(0xFF18181F);
  static const cardHigh = Color(0xFF22222B);
  static const stroke = Color(0xFF2A2A33);
  static const red = Color(0xFFFF2E43);
  static const redDeep = Color(0xFFB0001A);
  static const redGlow = Color(0x55FF2E43);
  static const text = Color(0xFFF5F5F7);
  static const textDim = Color(0xFF9A9AA6);
  static const success = Color(0xFF3DDC97);

  static const redGradient = LinearGradient(
    colors: [Color(0xFFFF4D5E), Color(0xFFE0001F), Color(0xFF8A0014)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );
}

ThemeData buildTheme() {
  final scheme = const ColorScheme.dark(
    primary: AppColors.red,
    onPrimary: Colors.white,
    secondary: AppColors.red,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    error: Color(0xFFFF6B6B),
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: Brightness.dark);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.text),
    ),
    textTheme: base.textTheme.apply(bodyColor: AppColors.text, displayColor: AppColors.text),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.stroke),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: AppColors.red,
      inactiveTrackColor: AppColors.stroke,
      thumbColor: Colors.white,
      overlayColor: AppColors.redGlow,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : AppColors.textDim),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.red : AppColors.cardHigh),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.cardHigh,
      contentTextStyle: TextStyle(color: AppColors.text),
      behavior: SnackBarBehavior.floating,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      dragHandleColor: AppColors.stroke,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: AppColors.surface),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
