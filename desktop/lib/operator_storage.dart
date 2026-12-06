import 'dart:io';

import 'package:flutter/services.dart';

Future<Directory?> operatorStorageDirectory() async {
  const platform = MethodChannel('smart_warehouse/task_storage');
  final path = Platform.isMacOS
      ? await platform.invokeMethod<String>('applicationSupportPath')
      : Platform.environment['LOCALAPPDATA'];
  if (path == null || path.isEmpty) return null;
  return Directory.fromUri(Directory(path).uri.resolve('SmartWarehouse/'));
}
