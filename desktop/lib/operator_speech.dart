import 'dart:async';
import 'dart:io';

import 'package:speech_to_text/speech_to_text.dart';

import 'warehouse_api.dart';
import 'windows_speech.dart';

class OperatorSpeech {
  final _speech = SpeechToText();
  final windows = Platform.isWindows ? WindowsSpeech() : null;
  _Capture? _capture;

  Future<void> start(int id) async {
    if (_capture != null) {
      throw const WarehouseApiException(
        'Дождитесь окончания предыдущей записи.',
      );
    }
    final capture = _Capture(id);
    _capture = capture;
    capture.starting = _start(capture);
    try {
      await capture.starting;
    } catch (_) {
      if (identical(_capture, capture) && !capture.released) _capture = null;
      rethrow;
    }
  }

  Future<void> _start(_Capture capture) async {
    final windowsSpeech = windows;
    if (windowsSpeech != null) {
      if (!capture.released) {
        await windowsSpeech.start();
        capture.listening = true;
      }
      return;
    }
    final ready = await _speech.initialize(
      onError: (error) {
        final current = _capture;
        if (current == null || current.finished.isCompleted) return;
        current.failed = error.permanent;
        if (current.failed) current.finished.complete();
      },
    );
    if (capture.released) return;
    if (!ready) {
      throw const WarehouseApiException(
        'Микрофон недоступен. Проверьте разрешения или введите команду вручную.',
      );
    }
    final locale = (await _speech.locales())
        .where((locale) => locale.localeId.toLowerCase().startsWith('ru'))
        .firstOrNull
        ?.localeId;
    if (capture.released) return;
    if (locale == null) {
      throw const WarehouseApiException(
        'Русское распознавание недоступно. Проверьте настройки диктовки.',
      );
    }
    await _speech.listen(
      onResult: (result) {
        if (!identical(_capture, capture)) return;
        final text = result.recognizedWords.trim();
        if (text.isNotEmpty) capture.text = text;
        if (result.finalResult && !capture.finished.isCompleted) {
          capture.finished.complete();
        }
      },
      listenOptions: SpeechListenOptions(
        localeId: locale,
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: true,
        listenFor: const Duration(seconds: 20),
      ),
    );
    capture.listening = true;
  }

  Future<String> finish(int id, {bool cancel = false}) async {
    final capture = _capture;
    if (capture == null || capture.id != id || capture.released) return '';
    capture.released = true;
    try {
      await capture.starting;
      if (!capture.listening) return '';
      final windowsSpeech = windows;
      if (windowsSpeech != null) {
        return await windowsSpeech.finish(cancel: cancel);
      }
      if (cancel) {
        await _speech.cancel();
        return '';
      }
      await _speech.stop();
      await capture.finished.future.timeout(
        const Duration(milliseconds: 1300),
        onTimeout: () {},
      );
      if (capture.failed && capture.text.isEmpty) {
        throw const WarehouseApiException(
          'Не удалось распознать речь. Проверьте микрофон или введите команду.',
        );
      }
      return capture.text;
    } finally {
      if (identical(_capture, capture)) _capture = null;
    }
  }

  Future<void> cancel() async {
    final capture = _capture;
    if (capture == null) return;
    try {
      await finish(capture.id, cancel: true);
    } on Object {
      // The recognizer can already be stopped while the window closes.
    }
  }
}

class _Capture {
  _Capture(this.id);

  final int id;
  final finished = Completer<void>();
  late Future<void> starting;
  bool released = false;
  bool listening = false;
  bool failed = false;
  String text = '';
}
