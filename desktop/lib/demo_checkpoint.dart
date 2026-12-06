import 'dart:io';

import 'warehouse_api.dart';

/// Launches the repository's checkpoint script on the Windows host of a demo.
class DemoCheckpoint {
  DemoCheckpoint()
    : _script = _localPath('WMS_DEMO_CHECKPOINT_SCRIPT'),
      _base = _localPath('WMS_DEMO_BASE'),
      _checkpoint = _localPath('WMS_DEMO_CHECKPOINT');

  final String? _script;
  final String? _base;
  final String? _checkpoint;
  bool _restoring = false;

  static String? _localPath(String key) {
    final path = Platform.environment[key]?.trim();
    return Platform.isWindows &&
            path != null &&
            RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path)
        ? path
        : null;
  }

  Future<bool> available() async {
    final script = _script;
    final base = _base;
    final checkpoint = _checkpoint;
    return script != null &&
        base != null &&
        checkpoint != null &&
        script.toLowerCase().endsWith('.ps1') &&
        await FileSystemEntity.isFile(script) &&
        await FileSystemEntity.isFile(
          File.fromUri(Directory(base).uri.resolve('1Cv8.1CD')).path,
        ) &&
        await FileSystemEntity.isFile(
          File.fromUri(
            Directory(checkpoint).uri.resolve('checkpoint.1CD'),
          ).path,
        ) &&
        await FileSystemEntity.isFile(
          File.fromUri(
            Directory(checkpoint).uri.resolve('checkpoint.json'),
          ).path,
        );
  }

  Future<void> restore() async {
    if (_restoring) {
      throw const WarehouseApiException('Восстановление уже выполняется.');
    }
    _restoring = true;
    try {
      if (!await available()) {
        throw const WarehouseApiException(
          'Полный откат доступен на Windows с настроенной файловой демобазой.',
        );
      }
      final result = await Process.run(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-File',
          _script!,
          '-Action',
          'Restore',
          '-DemoBase',
          _base!,
          '-Checkpoint',
          _checkpoint!,
        ],
        stdoutEncoding: null,
        stderrEncoding: null,
      );
      if (result.exitCode != 0) {
        throw const WarehouseApiException(
          'Не удалось восстановить демобазу. Проверьте контрольную копию, закрытие сеансов 1С и запуск скрипта в PowerShell.',
        );
      }
    } on ProcessException {
      throw const WarehouseApiException('Не удалось запустить PowerShell.');
    } finally {
      _restoring = false;
    }
  }
}
