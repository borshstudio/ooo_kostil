import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const russianSpeechSampleRate = 16000;

Uri get _release => File(Platform.resolvedExecutable).absolute.parent.uri;
Uri get _model => _release.resolve('data/speech/vosk-model-small-ru-0.22/');
Uri get _library => _release.resolve('libvosk.dll');

bool russianSpeechAvailable() =>
    File.fromUri(_library).existsSync() &&
    File.fromUri(_model.resolve('am/final.mdl')).existsSync();

/// Transcribes 16 kHz, mono, signed 16-bit little-endian PCM on a worker isolate.
String transcribeRussianPcm(Uint8List pcm) {
  final lib = DynamicLibrary.open(_library.toFilePath());
  final log = lib.lookupFunction<Void Function(Int), void Function(int)>(
    'vosk_set_log_level',
  );
  final openModel = lib
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>)
      >('vosk_model_new');
  final openRecognizer = lib
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Float),
        Pointer<Void> Function(Pointer<Void>, double)
      >('vosk_recognizer_new');
  final accept = lib
      .lookupFunction<
        Int Function(Pointer<Void>, Pointer<Uint8>, Int),
        int Function(Pointer<Void>, Pointer<Uint8>, int)
      >('vosk_recognizer_accept_waveform');
  final result = lib.lookupFunction<_VoskResult, _VoskResult>(
    'vosk_recognizer_result',
  );
  final finalResult = lib.lookupFunction<_VoskResult, _VoskResult>(
    'vosk_recognizer_final_result',
  );
  final freeModel = lib.lookupFunction<_VoskFree, _Free>('vosk_model_free');
  final freeRecognizer = lib.lookupFunction<_VoskFree, _Free>(
    'vosk_recognizer_free',
  );

  log(-1);
  return using((arena) {
    final path = _model.toFilePath().toNativeUtf8(allocator: arena);
    final model = arena.using(openModel(path), (model) {
      if (model != nullptr) freeModel(model);
    });
    if (model == nullptr) throw StateError('Could not load the Russian model');

    final recognizer = arena.using(
      openRecognizer(model, russianSpeechSampleRate.toDouble()),
      (recognizer) {
        if (recognizer != nullptr) freeRecognizer(recognizer);
      },
    );
    if (recognizer == nullptr) {
      throw StateError('Could not open the recognizer');
    }

    final buffer = arena<Uint8>(pcm.length);
    buffer.asTypedList(pcm.length).setAll(0, pcm);
    final phrases = <String>[];
    const chunkSize = 4000;
    for (var offset = 0; offset < pcm.length; offset += chunkSize) {
      final remaining = pcm.length - offset;
      final count = remaining < chunkSize ? remaining : chunkSize;
      final status = accept(recognizer, buffer + offset, count);
      if (status < 0) throw StateError('Could not process the audio');
      if (status > 0) phrases.add(_text(result(recognizer)));
    }
    phrases.add(_text(finalResult(recognizer)));
    return phrases.where((phrase) => phrase.isNotEmpty).join(' ');
  });
}

String _text(Pointer<Utf8> result) =>
    (jsonDecode(result.toDartString()) as Map<String, dynamic>)['text']
        as String;

typedef _VoskResult = Pointer<Utf8> Function(Pointer<Void>);
typedef _VoskFree = Void Function(Pointer<Void>);
typedef _Free = void Function(Pointer<Void>);
