import 'package:flutter/material.dart';

class AppThemeScope extends InheritedWidget {
  const AppThemeScope({
    super.key,
    required this.mode,
    required this.onChanged,
    required super.child,
  });

  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChanged;

  static AppThemeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppThemeScope>();

  @override
  bool updateShouldNotify(AppThemeScope oldWidget) =>
      mode != oldWidget.mode || onChanged != oldWidget.onChanged;
}

class ThemeToggle extends StatelessWidget {
  const ThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeScope.maybeOf(context);
    if (theme == null) return const SizedBox.shrink();
    return PopupMenuButton<ThemeMode>(
      tooltip: 'Тема · Ctrl+Shift+L',
      initialValue: theme.mode,
      onSelected: theme.onChanged,
      icon: Icon(switch (theme.mode) {
        ThemeMode.light => Icons.light_mode_rounded,
        ThemeMode.dark => Icons.dark_mode_rounded,
        ThemeMode.system => Icons.brightness_auto_rounded,
      }),
      itemBuilder: (_) => const [
        PopupMenuItem(value: ThemeMode.light, child: Text('Светлая')),
        PopupMenuItem(value: ThemeMode.dark, child: Text('Тёмная')),
        PopupMenuItem(value: ThemeMode.system, child: Text('Системная')),
      ],
    );
  }
}
