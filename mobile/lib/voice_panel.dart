import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'cell_address.dart';
import 'warehouse.dart';
import 'warehouse_design.dart';

class VoicePanel extends StatefulWidget {
  const VoicePanel({super.key, required this.warehouse, required this.active});

  final Warehouse warehouse;
  final bool active;

  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<VoicePanel> {
  static _VoicePanelState? _recognizerOwner;
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  final _addressInput = TextEditingController();
  bool _listening = false;
  bool _busy = false;
  bool _usedAudio = false;
  String _transcript = '';
  String? _address;
  String? _error;
  String? _audioError;
  WarehouseCell? _result;

  Future<void> _listen() async {
    setState(() {
      _listening = true;
      _transcript = '';
      _address = null;
      _error = null;
      _audioError = null;
      _result = null;
    });
    try {
      _recognizerOwner = this;
      if (_usedAudio) await _stopAudio();
      final ready = await _speech.initialize(
        onStatus: (status) => _recognizerOwner?._speechStatus(status),
        onError: (error) => _recognizerOwner?._speechError(error),
      );
      if (!mounted || !_listening) return;
      if (!ready) {
        final hasPermission = await _speech.hasPermission;
        if (!mounted || !_listening) return;
        setState(() {
          _listening = false;
          _error = hasPermission
              ? 'Служба распознавания речи недоступна на этом устройстве.'
              : 'Разрешите доступ к микрофону в настройках Android.';
        });
        return;
      }
      final locales = await _speech.locales();
      if (!mounted || !_listening) return;
      final russian = locales
          .where((locale) => locale.localeId.toLowerCase().startsWith('ru'))
          .firstOrNull;
      await _speech.listen(
        onResult: (result) {
          if (!mounted || !_listening) return;
          setState(() => _transcript = result.recognizedWords);
          if (result.finalResult) {
            unawaited(_lookup(result.recognizedWords, speak: true));
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: russian?.localeId ?? 'ru-RU',
          listenFor: const Duration(seconds: 9),
          pauseFor: const Duration(seconds: 3),
          listenMode: ListenMode.confirmation,
          cancelOnError: true,
        ),
      );
    } on Object {
      if (mounted && _listening) {
        setState(() {
          _listening = false;
          _error = 'Не удалось запустить распознавание речи.';
        });
      }
    }
  }

  void _speechStatus(String status) {
    if (status == SpeechToText.doneStatus && mounted && _listening) {
      unawaited(_lookup(_transcript, speak: true));
    }
  }

  void _speechError(SpeechRecognitionError error) {
    if (!mounted || !_listening) return;
    setState(() {
      _listening = false;
      _error = switch (error.errorMsg) {
        'error_permission' =>
          'Разрешите доступ к микрофону в настройках Android.',
        'error_network' || 'error_network_timeout' => 'Сервис распознавания речи недоступен. Проверьте подключение к интернету.',
        'error_language_not_supported' || 'error_language_unavailable' =>
          'Русский язык недоступен в службе распознавания Android.',
        _ => 'Речь не распознана. Повторите команду.',
      };
    });
  }

  Future<void> _lookup(String phrase, {required bool speak}) async {
    if (_busy || !widget.active) return;
    final address = recognizeCellAddress(phrase);
    setState(() {
      _listening = false;
      _busy = address != null;
      _address = address;
      _result = null;
      _audioError = null;
      _error = address == null
          ? 'Адрес не распознан. Укажите ячейку, например А-1-1.'
          : null;
    });
    if (address == null) {
      if (_usedAudio) unawaited(_stopAudio());
      return;
    }
    try {
      if (_usedAudio) await _stopAudio();
      if (!mounted) return;
      final result = await widget.warehouse.cell(address);
      if (!mounted) return;
      setState(() => _result = result);
      if (speak && widget.active) await _speak(result);
    } on WarehouseError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on Object {
      if (mounted) {
        setState(() => _error = 'Не удалось прочитать содержимое ячейки.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _speak(WarehouseCell result) async {
    _usedAudio = true;
    if (mounted) setState(() => _audioError = null);
    try {
      final languageSet = await _tts.setLanguage('ru-RU');
      if (!mounted || !widget.active) return;
      if (languageSet != 1 && languageSet != true) {
        throw StateError('Russian voice unavailable');
      }
      final addressParts = result.address.split('-');
      final zone = addressParts.first == 'A' ? 'а' : 'бэ';
      final spokenAddress = [zone, ...addressParts.skip(1)].join(', ');
      final contents = result.items.isEmpty
          ? 'Ячейка пуста.'
          : result.items
                .map((item) => '${item.name}, количество: ${item.quantity}')
                .join('. ');
      final started = await _tts.speak('Ячейка $spokenAddress. $contents');
      if (started != 1 && started != true) throw StateError('TTS failed');
    } on Object {
      if (mounted) {
        setState(
          () => _audioError = 'Не удалось озвучить ответ. Проверьте русский голос в настройках Android.',
        );
      }
    }
  }

  Future<void> _stopAudio() async {
    try {
      await _tts.stop();
    } on Object {
      // The service may already have stopped while leaving the screen.
    }
  }

  void _leaveVoice() {
    if (_recognizerOwner == this) {
      _recognizerOwner = null;
      if (_listening) unawaited(_speech.cancel());
    }
    _listening = false;
    if (_usedAudio) unawaited(_stopAudio());
  }

  @override
  void didUpdateWidget(covariant VoicePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active && oldWidget.active) {
      _leaveVoice();
    }
  }

  @override
  void dispose() {
    _addressInput.dispose();
    _leaveVoice();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 20),
      children: [
        WarehouseSurface(
          radius: 18,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Остатки по адресу',
                style: TextStyle(
                  color: wmsText,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Скажите «Остатки в ячейке А-1-1».',
                style: TextStyle(color: wmsMuted),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : _listening
                    ? () => unawaited(_speech.stop())
                    : _listen,
                icon: Icon(
                  _listening ? Icons.stop_circle_outlined : Icons.mic_none,
                ),
                label: Text(_listening ? 'Завершить запись' : 'Сказать адрес'),
              ),
            ],
          ),
        ),
        if (_transcript.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_transcript, style: const TextStyle(color: wmsMuted)),
          ),
        const SizedBox(height: 12),
        TextField(
          controller: _addressInput,
          enabled: !_busy && !_listening,
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.search,
          onSubmitted: (text) => _lookup(text, speak: false),
          decoration: InputDecoration(
            labelText: 'Ввести адрес',
            hintText: 'A-1-1',
            suffixIcon: IconButton(
              tooltip: 'Найти ячейку',
              onPressed: _busy || _listening
                  ? null
                  : () => _lookup(_addressInput.text, speak: false),
              icon: const Icon(Icons.search),
            ),
          ),
        ),
        if (_address case final address?)
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Text(
              'Ячейка $address',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        if (_result case final result?)
          WarehouseSurface(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              children: [
                if (result.items.isEmpty)
                  const ListTile(
                    textColor: wmsText,
                    title: Text('Ячейка пуста'),
                  ),
                for (final item in result.items)
                  ListTile(
                    textColor: wmsText,
                    title: Text(item.name),
                    trailing: Text('${item.quantity} шт.'),
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _busy ? null : () => _speak(result),
                    icon: const Icon(Icons.volume_up_outlined),
                    label: const Text('Озвучить'),
                  ),
                ),
              ],
            ),
          ),
        for (final message in [_error, _audioError].whereType<String>())
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }
}
