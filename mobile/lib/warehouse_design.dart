import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const wmsBackground = Color(0xFF0B0B0C);
const wmsPanel = Color(0xFF151516);
const wmsBorder = Color(0xFF2B2B2F);
const wmsText = Color(0xFFF5F5F6);
const wmsMuted = Color(0xFFAAAAB3);
const wmsOrange = Color(0xFFE75A38);
const wmsAccent = Color(0xFFFF9C7E);
const wmsGreen = Color(0xFF85D99A);

final warehouseTheme = ThemeData(
  brightness: Brightness.dark,
  scaffoldBackgroundColor: wmsBackground,
  colorScheme: const ColorScheme.dark(
    primary: wmsAccent,
    onPrimary: wmsBackground,
    secondary: wmsGreen,
    surface: wmsPanel,
    onSurface: wmsText,
    onSurfaceVariant: wmsMuted,
    outline: Color(0xFF68686F),
    outlineVariant: wmsBorder,
    surfaceTint: Colors.transparent,
    error: Color(0xFFFFA4A4),
  ),
  appBarTheme: const AppBarTheme(
    systemOverlayStyle: SystemUiOverlayStyle.light,
    backgroundColor: wmsBackground,
    foregroundColor: wmsText,
    scrolledUnderElevation: 0,
    centerTitle: true,
    titleTextStyle: TextStyle(
      color: wmsText,
      fontSize: 19,
      fontWeight: FontWeight.w600,
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: const Color(0xFF171719),
    contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: wmsBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: wmsBorder),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: wmsOrange,
      foregroundColor: wmsBackground,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      textStyle: const TextStyle(fontWeight: FontWeight.w700),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      backgroundColor: const Color(0xFF1E1E21),
      foregroundColor: wmsText,
      minimumSize: const Size(0, 48),
      side: const BorderSide(color: wmsBorder),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  ),
  navigationBarTheme: NavigationBarThemeData(
    height: 72,
    backgroundColor: Color(0xFF101011),
    indicatorColor: Color(0xFF38211B),
    surfaceTintColor: Colors.transparent,
    iconTheme: WidgetStateProperty.resolveWith(
      (states) => IconThemeData(
        size: 22,
        color: states.contains(WidgetState.selected) ? wmsAccent : wmsMuted,
      ),
    ),
    labelTextStyle: WidgetStateProperty.resolveWith(
      (states) => TextStyle(
        fontSize: 11,
        color: states.contains(WidgetState.selected) ? wmsAccent : wmsMuted,
      ),
    ),
  ),
  dividerTheme: const DividerThemeData(color: wmsBorder, space: 1),
);

AppBar warehouseAppBar(
  String title, {
  Widget? leading,
  List<Widget>? actions,
}) => AppBar(
  title: Text(title),
  leading: leading,
  actions: actions,
  bottom: const PreferredSize(
    preferredSize: Size.fromHeight(1),
    child: Divider(height: 1),
  ),
);

class WarehouseSurface extends StatelessWidget {
  const WarehouseSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 15,
    this.gradient,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Gradient? gradient;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: const BorderSide(color: wmsBorder),
    );
    return Material(
      color: wmsPanel,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: gradient),
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

enum OrderStage {
  active('В работе', Color(0xFF3A211B), wmsAccent),
  fresh('Новый', Color(0xFF192D3C), Color(0xFF86CAF0)),
  done('Выполнен', Color(0xFF1D3324), wmsGreen);

  const OrderStage(this.label, this.background, this.foreground);
  final String label;
  final Color background;
  final Color foreground;
}

class WarehouseBadge extends StatelessWidget {
  const WarehouseBadge(this.stage, {super.key, this.label});

  final OrderStage stage;
  final String? label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: stage.background,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        label ?? stage.label,
        style: TextStyle(
          color: stage.foreground,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
