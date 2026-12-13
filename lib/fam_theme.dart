import 'package:flutter/material.dart';

abstract final class FamUi {
  static const primary = Color(0xFF146049);
  static const text = Color(0xFF202C27);
  static const muted = Color(0xFF53645D);
  static const surface = Colors.white;
  static const wash = Color(0xFFF7FAF8);
  static const field = Color(0xFFF5F8F6);
  static const selected = Color(0xFFE8F2ED);
  static const border = Color(0xFFE6ECE8);
  static const controlBorder = Color(0xFFD9E3DD);
  static const focus = Color(0xFF679080);
  static const error = Color(0xFFA43D38);
  static const scrim = Color(0x40233029);

  static const controlRadius = BorderRadius.all(Radius.circular(8));
  static const panelRadius = BorderRadius.all(Radius.circular(10));
  static const dialogRadius = BorderRadius.all(Radius.circular(12));
  static const controlShape = RoundedRectangleBorder(borderRadius: controlRadius);
  static const controlSide = BorderSide(color: controlBorder, width: 0.8);
  static const panelSide = BorderSide(color: border, width: 0.8);
}

ThemeData famTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: FamUi.primary,
    primary: FamUi.primary,
    secondary: const Color(0xFF876A35),
    surface: FamUi.surface,
    onSurface: FamUi.text,
    onSurfaceVariant: FamUi.muted,
    outline: FamUi.controlBorder,
    outlineVariant: FamUi.border,
    error: FamUi.error,
  );
  const inputBorder = OutlineInputBorder(
    borderRadius: FamUi.controlRadius,
    borderSide: FamUi.controlSide,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: FamUi.surface,
    fontFamily: 'Roboto',
    dividerTheme: const DividerThemeData(color: FamUi.border, thickness: 0.8, space: 1),
    appBarTheme: const AppBarTheme(
      backgroundColor: FamUi.surface,
      foregroundColor: FamUi.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: FamUi.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shadowColor: Color(0x17233029),
      shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius, side: FamUi.panelSide),
      textStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: FamUi.text),
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: FamUi.surface,
      surfaceTintColor: Colors.transparent,
      barrierColor: FamUi.scrim,
      shape: RoundedRectangleBorder(borderRadius: FamUi.dialogRadius),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: FamUi.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
    ),
    cardTheme: const CardThemeData(
      color: FamUi.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius, side: FamUi.panelSide),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: FamUi.surface,
      indicatorColor: FamUi.selected,
      indicatorShape: FamUi.controlShape,
      elevation: 0,
      height: 70,
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      minimumSize: const Size(0, 46),
      shape: FamUi.controlShape,
      textStyle: const TextStyle(fontWeight: FontWeight.w700),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 44),
      shape: FamUi.controlShape,
      side: FamUi.controlSide,
      foregroundColor: FamUi.primary,
    )),
    segmentedButtonTheme: SegmentedButtonThemeData(style: ButtonStyle(
      shape: const WidgetStatePropertyAll(FamUi.controlShape),
      side: const WidgetStatePropertyAll(FamUi.controlSide),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? FamUi.selected : FamUi.surface,
      ),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return FamUi.muted;
        return states.contains(WidgetState.selected) ? FamUi.primary : FamUi.text;
      }),
    )),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: FamUi.field,
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: FamUi.muted),
      floatingLabelStyle: TextStyle(color: FamUi.primary, fontWeight: FontWeight.w500),
      hintStyle: TextStyle(color: FamUi.muted),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: FamUi.controlRadius,
        borderSide: BorderSide(color: FamUi.focus),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: FamUi.controlRadius,
        borderSide: BorderSide(color: FamUi.error, width: 0.8),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: FamUi.controlRadius,
        borderSide: BorderSide(color: FamUi.error),
      ),
    ),
  );
}
