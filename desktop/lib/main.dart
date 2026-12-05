import 'dart:io';

import 'package:flutter/material.dart';

import 'operator_screen.dart';
import 'warehouse_api.dart';
import 'warehouse_connection.dart';
import 'warehouse_prototype.dart';
import 'warehouse_theme.dart';
import 'windows_clipboard_history.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows) WindowsClipboardHistory.instance.install();
  const buildDemo = bool.fromEnvironment('WAREHOUSE_DEMO');
  const buildUrl = String.fromEnvironment('WAREHOUSE_API_URL');
  const baseUrl = String.fromEnvironment('BASE_URL', defaultValue: buildUrl);
  const useMock = bool.fromEnvironment('USE_MOCK');
  final environment = Platform.environment;
  final runtimeDemo = environment['WAREHOUSE_DEMO'];
  final demo =
      !Platform.isWindows &&
      (runtimeDemo == null
          ? buildDemo
          : runtimeDemo.trim().toLowerCase() == 'true');
  final initialUrl =
      environment['WAREHOUSE_API_URL'] ?? environment['BASE_URL'] ?? baseUrl;
  runApp(
    WarehouseApp(
      api: demo ? DemoWarehouseApi() : null,
      isDemo: demo,
      initialUrl: initialUrl,
      windowsPrototype: Platform.isWindows,
      useMock: useMock,
    ),
  );
}

class WarehouseApp extends StatelessWidget {
  const WarehouseApp({
    super.key,
    required this.api,
    this.isDemo = false,
    this.initialUrl = '',
    this.windowsPrototype = false,
    this.useMock = false,
  });

  final WarehouseApi? api;
  final bool isDemo;
  final String initialUrl;
  final bool windowsPrototype;
  final bool useMock;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'УмныйСклад',
      debugShowCheckedModeBanner: false,
      theme: warehouseTheme(),
      home: windowsPrototype
          ? WarehousePrototype(useMock: useMock, initialUrl: initialUrl)
          : api != null
          ? OperatorScreen(api: api!, isDemo: isDemo)
          : WarehouseConnection(initialUrl: initialUrl),
    );
  }
}
