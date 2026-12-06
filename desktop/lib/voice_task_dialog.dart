import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'voice_task.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';

class VoiceTaskDialog extends StatefulWidget {
  const VoiceTaskDialog({
    super.key,
    required this.products,
    required this.cells,
    required this.api,
    this.defaultSource,
  });

  final List<Product> products;
  final List<WarehouseCell> cells;
  final WarehouseApi api;
  final String? defaultSource;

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
  List<VoiceTaskMatch> _matches = const [];

  @override
  void initState() {
    super.initState();
    _text.addListener(() {
      if (_matches.isEmpty && _error == null) return;
      setState(() {
        _matches = const [];
        _error = null;
      });
    });
  }

  Future<void> _record() async {
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _matches = const [];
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

  Future<void> _apply() async {
    final text = _text.text;
    setState(() {
      _busy = true;
      _matches = const [];
      _error = null;
    });
    try {
      final matches = await resolveVoiceTask(
        text,
        widget.products,
        widget.cells,
        readCell: widget.api.cellItems,
        defaultSource: widget.defaultSource,
      );
      if (!mounted || text != _text.text) return;
      if (matches.length == 1) {
        Navigator.pop(context, matches.single.task);
        return;
      }
      setState(() {
        _matches = matches;
        _error = null;
      });
    } on Object catch (error) {
      if (!mounted || text != _text.text) return;
      setState(
        () => _error = switch (error) {
          FormatException(:final message) ||
          WarehouseApiException(:final message) => message,
          _ => 'Не удалось прочитать содержимое ячейки.',
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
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
          if (_matches.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('Выберите товар'),
            for (final (product: product, task: task) in _matches)
              ListTile(
                title: Text(product.name),
                subtitle: switch (product.category ?? product.barcode) {
                  final detail? => Text(detail),
                  null => null,
                },
                onTap: () => Navigator.pop(context, task),
              ),
          ],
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
