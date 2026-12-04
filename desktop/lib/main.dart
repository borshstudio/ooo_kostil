import 'dart:io';

import 'package:flutter/material.dart';

import 'operator_screen.dart';
import 'warehouse_api.dart';
import 'warehouse_map.dart';

void main() {
  const buildDemo = bool.fromEnvironment('WAREHOUSE_DEMO');
  const buildUrl = String.fromEnvironment('WAREHOUSE_API_URL');
  final environment = Platform.environment;
  final runtimeDemo = environment['WAREHOUSE_DEMO'];
  final demo = runtimeDemo == null
      ? buildDemo
      : runtimeDemo.trim().toLowerCase() == 'true';
  final rawUrl = environment['WAREHOUSE_API_URL'] ?? buildUrl;
  final url = Uri.tryParse(rawUrl.trim());
  final validUrl =
      url != null &&
      (url.scheme == 'https' || url.scheme == 'http') &&
      url.host.isNotEmpty &&
      url.userInfo.isEmpty &&
      !url.hasQuery &&
      !url.hasFragment;
  runApp(
    WarehouseApp(
      api: demo
          ? DemoWarehouseApi()
          : validUrl
          ? HttpWarehouseApi(url)
          : null,
      isDemo: demo,
    ),
  );
}

class WarehouseApp extends StatelessWidget {
  const WarehouseApp({super.key, required this.api, this.isDemo = false});

  final WarehouseApi? api;
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(seedColor: accent, primary: accent);
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: mapBorder),
    );
    return MaterialApp(
      title: 'УмныйСклад',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colors,
        scaffoldBackgroundColor: const Color(0xfff3f6fa),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: inputBorder,
          enabledBorder: inputBorder,
          focusedBorder: inputBorder.copyWith(
            borderSide: const BorderSide(color: accent, width: 2),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          ),
        ),
      ),
      home: api != null
          ? OperatorScreen(api: api!, isDemo: isDemo)
          : const Scaffold(
              body: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Укажите WAREHOUSE_API_URL для подключения к 1С '
                    'или запустите приложение с WAREHOUSE_DEMO=true.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
    );
  }
}
