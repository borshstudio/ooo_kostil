import 'package:flutter/material.dart';

const workspace = Color(0xff141517);
const navigationSurface = Color(0xff17181b);
const panelSurface = Color(0xff1e2023);
const insetSurface = Color(0xff191b1e);
const raisedSurface = Color(0xff282b2f);
const panelBorder = Color(0xff36393e);
const primaryText = Color(0xfff5f2ee);
const secondaryText = Color(0xffb0b0b5);
const accent = Color(0xffff8c5a);
const accentDeep = Color(0xff402821);
const teal = Color(0xff8bcabc);
const amber = Color(0xfff2c07b);
const onAccent = Color(0xff27140c);

ThemeData warehouseTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.dark,
    primary: accent,
    onPrimary: onAccent,
    secondary: teal,
    onSecondary: workspace,
    surface: panelSurface,
    onSurface: primaryText,
    onSurfaceVariant: secondaryText,
    surfaceContainerHighest: raisedSurface,
    outline: panelBorder,
    outlineVariant: panelBorder,
    error: const Color(0xffffa899),
    surfaceTint: Colors.transparent,
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: panelBorder),
  );
  final base = ThemeData(useMaterial3: true, colorScheme: colors);
  return base.copyWith(
    scaffoldBackgroundColor: workspace,
    textTheme: base.textTheme.apply(
      bodyColor: primaryText,
      displayColor: primaryText,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: insetSurface,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: accent, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: panelSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: panelBorder),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        side: const BorderSide(color: panelBorder),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: insetSurface,
      selectedColor: accentDeep,
      secondarySelectedColor: accentDeep,
      side: const BorderSide(color: panelBorder),
      checkmarkColor: accent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: const WidgetStatePropertyAll(insetSurface),
      headingTextStyle: const TextStyle(
        color: secondaryText,
        fontWeight: FontWeight.w700,
      ),
      horizontalMargin: 16,
      dataRowColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? accentDeep : null,
      ),
    ),
  );
}
