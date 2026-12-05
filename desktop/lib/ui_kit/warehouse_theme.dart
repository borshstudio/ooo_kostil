import 'package:flutter/material.dart';

class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.primary,
    required this.onPrimary,
    required this.primaryHover,
    required this.primaryPressed,
    required this.primaryStrong,
    required this.primaryContainer,
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textSecondary,
    required this.textDisabled,
    required this.success,
    required this.successBg,
    required this.warning,
    required this.warningBg,
    required this.danger,
    required this.dangerBg,
    required this.onDanger,
    required this.info,
    required this.infoBg,
    required this.typePutaway,
    required this.typePutawayBg,
    required this.typeMove,
    required this.typeMoveBg,
    required this.typePick,
    required this.typePickBg,
  });

  final Color primary;
  final Color onPrimary;
  final Color primaryHover;
  final Color primaryPressed;
  final Color primaryStrong;
  final Color primaryContainer;
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textSecondary;
  final Color textDisabled;
  final Color success;
  final Color successBg;
  final Color warning;
  final Color warningBg;
  final Color danger;
  final Color dangerBg;
  final Color onDanger;
  final Color info;
  final Color infoBg;
  final Color typePutaway;
  final Color typePutawayBg;
  final Color typeMove;
  final Color typeMoveBg;
  final Color typePick;
  final Color typePickBg;

  static const aquaSplash = Color(0xFF7DD3CF);
  static const light = AppColors(
    primary: aquaSplash,
    onPrimary: Color(0xFF0B2E2D),
    primaryHover: Color(0xFF6AC4BF),
    primaryPressed: Color(0xFF57B5B0),
    primaryStrong: Color(0xFF0B6B6A),
    primaryContainer: Color(0xFFD5F3F1),
    bg: Color(0xFFF4F8F8),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEAF1F1),
    border: Color(0xFFD3DEDE),
    borderStrong: Color(0xFF7C9291),
    text: Color(0xFF10201F),
    textSecondary: Color(0xFF4A5F5E),
    textDisabled: Color(0xFF8A9C9B),
    success: Color(0xFF15803D),
    successBg: Color(0xFFDCFCE7),
    warning: Color(0xFFB45309),
    warningBg: Color(0xFFFEF3C7),
    danger: Color(0xFFB91C1C),
    dangerBg: Color(0xFFFEE2E2),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D4ED8),
    infoBg: Color(0xFFDBEAFE),
    typePutaway: Color(0xFF15803D),
    typePutawayBg: Color(0xFFDCFCE7),
    typeMove: Color(0xFF6D28D9),
    typeMoveBg: Color(0xFFEDE9FE),
    typePick: Color(0xFFC2410C),
    typePickBg: Color(0xFFFFEDD5),
  );

  static const dark = AppColors(
    primary: Color(0xFFFF4D24),
    onPrimary: Color(0xFFFFFFFF),
    primaryHover: Color(0xFFFF6038),
    primaryPressed: Color(0xFFE0380F),
    primaryStrong: Color(0xFFFF7A52),
    primaryContainer: Color(0xFF252528),
    bg: Color(0xFF0B0B0C),
    surface: Color(0xFF141415),
    surfaceAlt: Color(0xFF1A1A1C),
    border: Color(0xFF2A2A2D),
    borderStrong: Color(0xFF66666F),
    text: Color(0xFFF4F4F5),
    textSecondary: Color(0xFF8B8B92),
    textDisabled: Color(0xFF66787D),
    success: Color(0xFF4ADE80),
    successBg: Color(0xFF12301E),
    warning: Color(0xFFFBBF24),
    warningBg: Color(0xFF3A2A0A),
    danger: Color(0xFFF87171),
    dangerBg: Color(0xFF3F1518),
    onDanger: Color(0xFF2B0B0D),
    info: Color(0xFF60A5FA),
    infoBg: Color(0xFF14284A),
    typePutaway: Color(0xFF4ADE80),
    typePutawayBg: Color(0xFF12301E),
    typeMove: Color(0xFFA78BFA),
    typeMoveBg: Color(0xFF2A1F4D),
    typePick: Color(0xFFFB923C),
    typePickBg: Color(0xFF3A1F0B),
  );

  @override
  AppColors copyWith({
    Color? primary,
    Color? onPrimary,
    Color? primaryHover,
    Color? primaryPressed,
    Color? primaryStrong,
    Color? primaryContainer,
    Color? bg,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? borderStrong,
    Color? text,
    Color? textSecondary,
    Color? textDisabled,
    Color? success,
    Color? successBg,
    Color? warning,
    Color? warningBg,
    Color? danger,
    Color? dangerBg,
    Color? onDanger,
    Color? info,
    Color? infoBg,
    Color? typePutaway,
    Color? typePutawayBg,
    Color? typeMove,
    Color? typeMoveBg,
    Color? typePick,
    Color? typePickBg,
  }) => AppColors(
    primary: primary ?? this.primary,
    onPrimary: onPrimary ?? this.onPrimary,
    primaryHover: primaryHover ?? this.primaryHover,
    primaryPressed: primaryPressed ?? this.primaryPressed,
    primaryStrong: primaryStrong ?? this.primaryStrong,
    primaryContainer: primaryContainer ?? this.primaryContainer,
    bg: bg ?? this.bg,
    surface: surface ?? this.surface,
    surfaceAlt: surfaceAlt ?? this.surfaceAlt,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    text: text ?? this.text,
    textSecondary: textSecondary ?? this.textSecondary,
    textDisabled: textDisabled ?? this.textDisabled,
    success: success ?? this.success,
    successBg: successBg ?? this.successBg,
    warning: warning ?? this.warning,
    warningBg: warningBg ?? this.warningBg,
    danger: danger ?? this.danger,
    dangerBg: dangerBg ?? this.dangerBg,
    onDanger: onDanger ?? this.onDanger,
    info: info ?? this.info,
    infoBg: infoBg ?? this.infoBg,
    typePutaway: typePutaway ?? this.typePutaway,
    typePutawayBg: typePutawayBg ?? this.typePutawayBg,
    typeMove: typeMove ?? this.typeMove,
    typeMoveBg: typeMoveBg ?? this.typeMoveBg,
    typePick: typePick ?? this.typePick,
    typePickBg: typePickBg ?? this.typePickBg,
  );

  @override
  AppColors lerp(covariant AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primaryHover: Color.lerp(primaryHover, other.primaryHover, t)!,
      primaryPressed: Color.lerp(primaryPressed, other.primaryPressed, t)!,
      primaryStrong: Color.lerp(primaryStrong, other.primaryStrong, t)!,
      primaryContainer: Color.lerp(
        primaryContainer,
        other.primaryContainer,
        t,
      )!,
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
      success: Color.lerp(success, other.success, t)!,
      successBg: Color.lerp(successBg, other.successBg, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerBg: Color.lerp(dangerBg, other.dangerBg, t)!,
      onDanger: Color.lerp(onDanger, other.onDanger, t)!,
      info: Color.lerp(info, other.info, t)!,
      infoBg: Color.lerp(infoBg, other.infoBg, t)!,
      typePutaway: Color.lerp(typePutaway, other.typePutaway, t)!,
      typePutawayBg: Color.lerp(typePutawayBg, other.typePutawayBg, t)!,
      typeMove: Color.lerp(typeMove, other.typeMove, t)!,
      typeMoveBg: Color.lerp(typeMoveBg, other.typeMoveBg, t)!,
      typePick: Color.lerp(typePick, other.typePick, t)!,
      typePickBg: Color.lerp(typePickBg, other.typePickBg, t)!,
    );
  }
}

extension AppColorsContext on BuildContext {
  AppColors get colors =>
      Theme.of(this).extension<AppColors>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? AppColors.dark
          : AppColors.light);
}

abstract final class AppSpace {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0, xxl = 32.0;
}

abstract final class AppRadius {
  static const control = 8.0, card = 12.0, dialog = 16.0;
}

abstract final class OperatorStyle {
  static const sidebarWidth = 236.0;
  static const mapCellHeight = 31.0;
  static const mapCellGap = 5.0;
  static const cardRadius = 22.0;
  static const fieldRadius = 12.0;
  static const logoSize = 64.0;
  static const _darkSidebar = Color(0xFF101011);
  static const _darkField = Color(0xFF161618);
  static const _darkSector = Color(0xFF18181A);
  static const _darkCell = Color(0xFF2A2A2D);
  static const _darkEmpty = Color(0xFF1E1E20);
  static const _darkSelected = Color(0xFFFFFFFF);
  static const _darkSelectedText = Color(0xFF111111);

  static Color sidebar(BuildContext context) =>
      isDark(context) ? _darkSidebar : context.colors.surface;
  static Color sector(BuildContext context) =>
      isDark(context) ? _darkSector : context.colors.surface;
  static Color cell(BuildContext context, {required bool occupied}) =>
      isDark(context)
      ? occupied
            ? _darkCell
            : _darkEmpty
      : occupied
      ? context.colors.primaryContainer
      : context.colors.surfaceAlt;
  static Color selectedCell(BuildContext context) =>
      isDark(context) ? _darkSelected : context.colors.primary;
  static Color selectedCellText(BuildContext context) =>
      isDark(context) ? _darkSelectedText : context.colors.onPrimary;
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;
}

ThemeData warehouseTheme([Brightness brightness = Brightness.light]) {
  final c = brightness == Brightness.dark ? AppColors.dark : AppColors.light;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.primary,
    onPrimary: c.onPrimary,
    primaryContainer: c.primaryContainer,
    onPrimaryContainer: c.text,
    secondary: c.primaryStrong,
    onSecondary: c.surface,
    error: c.danger,
    onError: c.onDanger,
    surface: c.surface,
    onSurface: c.text,
    onSurfaceVariant: c.textSecondary,
    surfaceContainerHighest: c.surfaceAlt,
    outline: c.borderStrong,
    outlineVariant: c.border,
    surfaceTint: Colors.transparent,
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(OperatorStyle.fieldRadius),
    borderSide: BorderSide(color: c.border),
  );
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: 'Inter',
    visualDensity: VisualDensity.compact,
    extensions: [c],
    scaffoldBackgroundColor: c.bg,
  );
  const semiBold = TextStyle(fontWeight: FontWeight.w600);
  return base.copyWith(
    textTheme: base.textTheme
        .merge(
          const TextTheme(
            displayLarge: semiBold,
            displayMedium: semiBold,
            displaySmall: semiBold,
            headlineLarge: semiBold,
            headlineMedium: semiBold,
            headlineSmall: TextStyle(fontWeight: FontWeight.w600, fontSize: 24),
            titleLarge: semiBold,
            titleMedium: semiBold,
            titleSmall: semiBold,
            bodyLarge: TextStyle(fontWeight: FontWeight.w400, fontSize: 14),
            bodyMedium: TextStyle(fontWeight: FontWeight.w400, fontSize: 14),
            bodySmall: TextStyle(fontWeight: FontWeight.w400, fontSize: 12),
            labelLarge: semiBold,
            labelMedium: semiBold,
            labelSmall: semiBold,
          ),
        )
        .apply(bodyColor: c.text, displayColor: c.text),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: brightness == Brightness.dark
          ? OperatorStyle._darkField
          : c.surface,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: BorderSide(color: c.primaryStrong, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OperatorStyle.cardRadius),
        side: BorderSide(color: c.border),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 42)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.surfaceAlt;
          if (states.contains(WidgetState.pressed)) return c.primaryPressed;
          if (states.contains(WidgetState.hovered)) return c.primaryHover;
          return c.primary;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? c.textDisabled
              : c.onPrimary,
        ),
        side: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? BorderSide(color: c.primaryStrong, width: 2)
              : BorderSide.none,
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(OperatorStyle.fieldRadius),
          ),
        ),
      ),
    ),
    dataTableTheme: DataTableThemeData(
      dataRowMinHeight: 52,
      dataRowMaxHeight: 52,
      headingRowHeight: 30,
      headingRowColor: WidgetStatePropertyAll(c.surfaceAlt),
      dataRowColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.primaryContainer : null,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.text,
        backgroundColor: c.surfaceAlt,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OperatorStyle.fieldRadius),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      ),
    ),
  );
}
