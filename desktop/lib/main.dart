import 'package:flutter/material.dart';

import 'operator_screen.dart';
import 'warehouse_api.dart';
import 'warehouse_connection.dart';
import 'warehouse_theme.dart';

void main() {
  const demo = bool.fromEnvironment('USE_MOCK');
  const buildUrl = String.fromEnvironment('BASE_URL');
  runApp(
    WarehouseApp(
      api: demo ? DemoWarehouseApi() : null,
      isDemo: demo,
      initialUrl: buildUrl,
    ),
  );
}

class WarehouseApp extends StatelessWidget {
  const WarehouseApp({
    super.key,
    required this.api,
    this.isDemo = false,
    this.initialUrl = '',
  });

  final WarehouseApi? api;
  final bool isDemo;
  final String initialUrl;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'УмныйСклад',
      debugShowCheckedModeBanner: false,
      theme: warehouseTheme(),
      builder: (context, child) {
        if (!isDemo) return child!;
        final colors = Theme.of(context).colorScheme;
        return Column(
          children: [
            Material(
              color: colors.error,
              child: Semantics(
                liveRegion: true,
                child: SizedBox(
                  width: double.infinity,
                  child: Text(
                    'Тестовые данные, не 1С',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.onError),
                  ),
                ),
              ),
            ),
            Expanded(child: child!),
          ],
        );
      },
      home: api != null
          ? OperatorScreen(api: api!, isDemo: isDemo)
          : WarehouseConnection(initialUrl: initialUrl),
    );
  }
}
