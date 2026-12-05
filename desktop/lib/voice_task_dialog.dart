import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'voice_task.dart';
import 'warehouse.dart';

class VoiceTaskDialog extends StatefulWidget {
  const VoiceTaskDialog({
    super.key,
    required this.products,
    required this.cells,
  });

  final List<Product> products;
  final List<WarehouseCell> cells;

  @override
  State<VoiceTaskDialog> createState() => _VoiceTaskDialogState();
}

class _VoiceTaskDialogState extends State<VoiceTaskDialog> {
  final _speech = SpeechToText();
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  bool _listening = false;
  String? _error;

  Future<void> _record() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ready = await _speech.initialize();
      if (!mounted) return;
      if (!ready) {
        setState(
          () => _error =
              'Разрешите доступ к микрофону и распознаванию речи в настройках macOS.',
        );
        return;
      }
      _speech.statusListener = (status) {
        if (mounted && status == SpeechToText.doneStatus) {
          setState(() => _listening = false);
        }
      };
      _speech.errorListener = (_) {
        if (!mounted) return;
        setState(() {
          _listening = false;
          _error = 'Речь не распознана. Повторите запись или введите фразу.';
        });
      };
      final locales = await _speech.locales();
      if (!mounted) return;
      final russian = locales
          .where((locale) => locale.localeId.toLowerCase().startsWith('ru'))
          .firstOrNull;
      if (russian == null) {
        setState(
          () => _error =
              'Русское распознавание недоступно. Проверьте язык диктовки в настройках macOS.',
        );
        return;
      }
      setState(() => _listening = true);
      await _speech.listen(
        onResult: (result) {
          if (mounted && result.recognizedWords.trim().isNotEmpty) {
            _text.text = result.recognizedWords;
          }
        },
        listenOptions: SpeechListenOptions(
          localeId: russian.localeId,
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 4),
          listenMode: ListenMode.dictation,
          partialResults: true,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _listening = false;
          _error = 'Не удалось включить микрофон. Можно ввести фразу вручную.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    if (_speech.isAvailable) {
      _speech.statusListener = null;
      _speech.errorListener = null;
      unawaited(_speech.cancel());
    }
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _apply() {
    try {
      Navigator.pop(
        context,
        parseVoiceTask(_text.text, widget.products, widget.cells),
      );
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Голосовой ввод'),
    scrollable: true,
    content: SizedBox(
      width: 430,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            Platform.isWindows
                ? 'Выберите русский язык ввода и нажмите Win + H в поле ниже. Продиктуйте команду.'
                : 'Нажмите на микрофон и продиктуйте команду.',
          ),
          const SizedBox(height: 8),
          const Text('Например: разместить 5 клавиатур в A-1-3.'),
          const SizedBox(height: 12),
          TextField(
            controller: _text,
            focusNode: _focus,
            autofocus: Platform.isWindows,
            readOnly: _listening,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Команда'),
          ),
          if (Platform.isMacOS)
            TextButton.icon(
              onPressed: _busy ? null : _record,
              icon: Icon(
                _listening ? Icons.stop_circle_outlined : Icons.mic_none,
              ),
              label: Text(
                _listening ? 'Остановить запись' : 'Включить микрофон',
              ),
            ),
          if (_error case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: _busy || _listening ? null : _apply,
        child: const Text('Заполнить форму'),
      ),
    ],
  );
}
