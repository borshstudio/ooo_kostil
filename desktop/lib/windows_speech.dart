import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:record/record.dart';

import 'operator_storage.dart';
import 'russian_transcription.dart';
import 'warehouse_api.dart';

class WindowsSpeech {
  final _recorder = AudioRecorder();
  late Future<String> _microphone = _readMicrophone();
  final _pcm = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _audio;
  Future<void>? _stopping;
  bool _captureFailed = false;
  Timer? _limit;

  Future<Map<String, Object>> settings() async => {
    'selected': await _microphone,
    'devices': [
      for (final device in await _recorder.listInputDevices())
        {'id': device.id, 'name': device.label},
    ],
  };

  Future<void> select(String id) async {
    if (id.isNotEmpty &&
        !(await _recorder.listInputDevices()).any(
          (device) => device.id == id,
        )) {
      throw const WarehouseApiException('Выбранный микрофон недоступен.');
    }
    try {
      final directory = await operatorStorageDirectory();
      if (directory != null) {
        await directory.create(recursive: true);
        final file = File.fromUri(directory.uri.resolve('microphone.txt'));
        await file.writeAsString(id, flush: true);
        _microphone = Future.value(id);
        return;
      }
    } on FileSystemException {
      // Keep using the previous selection if the new one cannot be stored.
    }
    throw const WarehouseApiException('Не удалось сохранить выбор микрофона.');
  }

  Future<String> _readMicrophone() async {
    try {
      final directory = await operatorStorageDirectory();
      if (directory != null) {
        final file = File.fromUri(directory.uri.resolve('microphone.txt'));
        if (await file.exists()) return await file.readAsString();
      }
    } on FileSystemException {
      // Use the system default if the preference cannot be read.
    }
    return '';
  }

  Future<void> start() async {
    final id = await _microphone;
    final device = id.isEmpty
        ? null
        : (await _recorder.listInputDevices())
              .where((device) => device.id == id)
              .firstOrNull;
    if (id.isNotEmpty && device == null) {
      throw const WarehouseApiException(
        'Выбранный микрофон недоступен. Выберите устройство в настройках.',
      );
    }
    if (!russianSpeechAvailable()) {
      throw const WarehouseApiException(
        'В папке приложения отсутствует модель распознавания русской речи.',
      );
    }
    _captureFailed = false;
    try {
      final stream = await _recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: russianSpeechSampleRate,
          bitRate: russianSpeechSampleRate * 16,
          numChannels: 1,
          device: device,
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
        ),
      );
      _audio = stream.listen(
        _pcm.add,
        onError: (Object _) => _captureFailed = true,
      );
    } on PlatformException {
      throw const WarehouseApiException(
        'Не удалось начать запись. Проверьте подключение и разрешения микрофона.',
      );
    }
    _limit = Timer(const Duration(seconds: 20), () {
      unawaited(_stop());
    });
  }

  Future<String> finish({required bool cancel}) async {
    _limit?.cancel();
    await _stop();
    _stopping = null;
    final pcm = _pcm.takeBytes();
    if (cancel) return '';
    if (_captureFailed) {
      throw const WarehouseApiException(
        'Запись прервалась. Проверьте подключение микрофона.',
      );
    }
    if (pcm.isEmpty) return '';
    try {
      return await Isolate.run(() => transcribeRussianPcm(pcm));
    } on Object {
      throw const WarehouseApiException(
        'Не удалось распознать речь. Проверьте файлы русской модели.',
      );
    }
  }

  Future<void> _stop() => _stopping ??= _stopRecording();

  Future<void> _stopRecording() async {
    try {
      await _recorder.stop();
    } on PlatformException {
      _captureFailed = true;
    } finally {
      await _audio?.cancel();
      _audio = null;
    }
  }
}
