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

ThemeData famTheme({Brightness brightness = Brightness.light}) {
  final dark = brightness == Brightness.dark;
  final colors = ColorScheme.fromSeed(
    seedColor: FamUi.primary,
    brightness: brightness,
    primary: dark ? const Color(0xFF93D7B6) : FamUi.primary,
    secondary: dark ? const Color(0xFFE1C48B) : const Color(0xFF876A35),
    surface: dark ? const Color(0xFF121B17) : FamUi.surface,
    surfaceContainerLow: dark ? const Color(0xFF192620) : FamUi.wash,
    surfaceContainerHighest: dark ? const Color(0xFF23332B) : FamUi.field,
    secondaryContainer: dark ? const Color(0xFF284337) : FamUi.selected,
    onSurface: dark ? const Color(0xFFE8F1EC) : FamUi.text,
    onSurfaceVariant: dark ? const Color(0xFFB7C8BF) : FamUi.muted,
    outline: dark ? const Color(0xFF3D5549) : FamUi.controlBorder,
    outlineVariant: dark ? const Color(0xFF2C3D34) : FamUi.border,
    error: dark ? const Color(0xFFFFB4A9) : FamUi.error,
  );
  final controlSide = BorderSide(color: colors.outline, width: .8);
  final panelSide = BorderSide(color: colors.outlineVariant, width: .8);
  final inputBorder = OutlineInputBorder(
    borderRadius: FamUi.controlRadius,
    borderSide: controlSide,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    fontFamily: 'Roboto',
    dividerTheme: DividerThemeData(color: colors.outlineVariant, thickness: 0.8, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 3,
      shadowColor: Color(0x17233029),
      shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius, side: panelSide),
      textStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: colors.onSurface),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      width: 340,
      elevation: 3,
      backgroundColor: dark ? const Color(0xFF284337) : const Color(0xFF183F33),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13, height: 1.35),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      insetPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    ),
    dialogTheme: DialogThemeData(
      constraints: const BoxConstraints(maxWidth: 480),
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      barrierColor: dark ? Colors.black54 : FamUi.scrim,
      shape: RoundedRectangleBorder(borderRadius: FamUi.dialogRadius),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: FamUi.panelRadius, side: panelSide),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.secondaryContainer,
      indicatorShape: const StadiumBorder(),
      elevation: 0,
      height: 72,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
        size: 25,
        color: states.contains(WidgetState.selected) ? colors.primary : colors.onSurfaceVariant,
      )),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
        fontSize: 11.5,
        letterSpacing: .1,
        fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
        color: states.contains(WidgetState.selected) ? colors.primary : colors.onSurfaceVariant,
      )),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      minimumSize: const Size(0, 46),
      shape: FamUi.controlShape,
      textStyle: const TextStyle(fontWeight: FontWeight.w700),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 44),
      shape: FamUi.controlShape,
      side: controlSide,
      foregroundColor: colors.primary,
    )),
    segmentedButtonTheme: SegmentedButtonThemeData(style: ButtonStyle(
      shape: const WidgetStatePropertyAll(FamUi.controlShape),
      side: WidgetStatePropertyAll(controlSide),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? colors.secondaryContainer : colors.surface,
      ),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return colors.onSurfaceVariant;
        return states.contains(WidgetState.selected) ? colors.primary : colors.onSurface;
      }),
    )),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerHighest,
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: colors.onSurfaceVariant),
      floatingLabelStyle: TextStyle(color: colors.primary, fontWeight: FontWeight.w500),
      hintStyle: TextStyle(color: colors.onSurfaceVariant),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: FamUi.controlRadius,
        borderSide: BorderSide(color: dark ? colors.primary : FamUi.focus),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: FamUi.controlRadius,
        borderSide: BorderSide(color: colors.error, width: 0.8),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: FamUi.controlRadius,
        borderSide: BorderSide(color: colors.error),
      ),
    ),
  );
}
