import 'dart:io';

import 'package:flutter/material.dart';

import 'operator_screen.dart';
import 'warehouse_api.dart';
import 'warehouse_connection.dart';
import 'warehouse_theme.dart';

void main() {
  const buildDemo = bool.fromEnvironment('WAREHOUSE_DEMO');
  const buildUrl = String.fromEnvironment('WAREHOUSE_API_URL');
  final environment = Platform.environment;
  final runtimeDemo = environment['WAREHOUSE_DEMO'];
  final demo = runtimeDemo == null
      ? buildDemo
      : runtimeDemo.trim().toLowerCase() == 'true';
  runApp(
    WarehouseApp(
      api: demo ? DemoWarehouseApi() : null,
      isDemo: demo,
      initialUrl: environment['WAREHOUSE_API_URL'] ?? buildUrl,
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
      home: api != null
          ? OperatorScreen(api: api!, isDemo: isDemo)
          : WarehouseConnection(initialUrl: initialUrl),
    );
  }
}
