import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'operator_screen.dart';
import 'warehouse_api.dart';
import 'warehouse_connection.dart';
import 'ui_kit/warehouse_theme.dart';
import 'ui_kit/theme_toggle.dart';

const _themeKey = 'desktop.workbenchThemeMode';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = SharedPreferencesAsync();
  final saved = await preferences.getString(_themeKey);
  const demo = bool.fromEnvironment('USE_MOCK');
  const buildUrl = String.fromEnvironment('BASE_URL');
  runApp(
    WarehouseApp(
      api: demo ? DemoWarehouseApi() : null,
      isDemo: demo,
      initialUrl: buildUrl,
      initialTheme: ThemeMode.values.asNameMap()[saved] ?? ThemeMode.dark,
      onThemeChanged: (mode) => preferences.setString(_themeKey, mode.name),
    ),
  );
}

class WarehouseApp extends StatefulWidget {
  const WarehouseApp({
    super.key,
    required this.api,
    this.isDemo = false,
    this.initialUrl = '',
    this.initialTheme = ThemeMode.dark,
    this.onThemeChanged,
  });

  final WarehouseApi? api;
  final bool isDemo;
  final String initialUrl;
  final ThemeMode initialTheme;
  final Future<void> Function(ThemeMode mode)? onThemeChanged;

  @override
  State<WarehouseApp> createState() => _WarehouseAppState();
}

class _WarehouseAppState extends State<WarehouseApp> {
  late ThemeMode _mode = widget.initialTheme;

  void _setTheme(ThemeMode mode) {
    if (_mode == mode) return;
    setState(() => _mode = mode);
    final save = widget.onThemeChanged;
    if (save != null) unawaited(save(mode));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'УмныйСклад',
      debugShowCheckedModeBanner: false,
      theme: warehouseTheme(),
      darkTheme: warehouseTheme(Brightness.dark),
      themeMode: _mode,
      themeAnimationDuration:
          MediaQuery.maybeDisableAnimationsOf(context) == true
          ? Duration.zero
          : const Duration(milliseconds: 200),
      themeAnimationCurve: Curves.easeOutCubic,
      builder: (context, child) {
        final content = widget.isDemo ? _mockBanner(context, child!) : child!;
        return AppThemeScope(
          mode: _mode,
          onChanged: _setTheme,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.keyL,
                control: true,
                shift: true,
              ): () => _setTheme(
                Theme.of(context).brightness == Brightness.dark
                    ? ThemeMode.light
                    : ThemeMode.dark,
              ),
            },
            child: content,
          ),
        );
      },
      home: widget.api != null
          ? OperatorScreen(api: widget.api!, isDemo: widget.isDemo)
          : WarehouseConnection(initialUrl: widget.initialUrl),
    );
  }

  Widget _mockBanner(BuildContext context, Widget child) {
    final colors = context.colors;
    return Column(
      children: [
        Material(
          color: colors.danger,
          child: Semantics(
            liveRegion: true,
            child: SizedBox(
              width: double.infinity,
              child: Text(
                'Тестовые данные, не 1С',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onDanger),
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
