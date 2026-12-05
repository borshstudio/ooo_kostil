import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'cell_address.dart';
import 'voice_query.dart';
import 'warehouse.dart';
import 'warehouse_design.dart';

class VoicePanel extends StatefulWidget {
  const VoicePanel({super.key, required this.warehouse, required this.active});

  final Warehouse warehouse;
  final bool active;

  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoiceCapture {
  bool released = false;
  bool ready = false;
  bool ended = false;
  SpeechRecognitionResult? result;
  String? failure;
  Timer? timeout;
}

typedef _VoiceAnswer = ({
  List<({String label, int quantity})> rows,
  String empty,
  String spoken,
});

class _VoicePanelState extends State<VoicePanel> {
  static _VoicePanelState? _recognizerOwner;
  static const _repeatPrompt = 'Повторите адрес ячейки или название товара.';
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  final _addressInput = TextEditingController();
  _VoiceCapture? _capture;
  List<Product>? _catalog;
  bool _starting = false;
  bool _busy = false;
  bool _usedAudio = false;
  int _revision = 0;
  String _transcript = '';
  String? _message;
  String? _audioError;
  List<VoiceTarget> _choices = const [];
  VoiceTarget? _target;
  _VoiceAnswer? _answer;

  bool _current(_VoiceCapture capture) =>
      mounted && widget.active && identical(_capture, capture);

  bool _currentQuery(int revision) =>
      mounted && widget.active && _revision == revision;

  Future<void> _startCapture() async {
    if (_starting || _busy || _capture != null || !widget.active) return;
    final capture = _VoiceCapture();
    setState(() {
      _revision++;
      _capture = capture;
      _starting = true;
      _transcript = '';
      _clearAnswer();
    });
    try {
      _recognizerOwner = this;
      if (_usedAudio) await _stopAudio();
      final ready = await _speech.initialize(
        onError: (error) => _recognizerOwner?._speechError(error),
      );
      if (!_current(capture)) return;
      if (!ready) {
        final hasPermission = await _speech.hasPermission;
        if (!_current(capture)) return;
        _finishCapture(
          capture,
          failure: hasPermission
              ? 'Служба распознавания речи недоступна на этом устройстве.'
              : 'Разрешите доступ к микрофону в настройках Android.',
        );
        return;
      }
      final locales = await _speech.locales();
      if (!_current(capture)) return;
      if (capture.released) {
        _finishCapture(capture);
        return;
      }
      final russian = locales
          .where((locale) => locale.localeId.toLowerCase().startsWith('ru'))
          .firstOrNull;
      await _speech.listen(
        onResult: (result) {
          if (!_current(capture)) return;
          setState(() {
            capture.result = result;
            if (result.finalResult) capture.ended = true;
            _transcript = result.recognizedWords;
          });
          if (capture.released && capture.ended) _finishCapture(capture);
        },
        listenOptions: SpeechListenOptions(
          localeId: russian?.localeId ?? 'ru-RU',
          listenMode: ListenMode.dictation,
          cancelOnError: true,
        ),
      );
      if (!_current(capture)) {
        await _cancelSpeech();
        return;
      }
      setState(() => capture.ready = true);
      if (capture.released) _stopCapture(capture);
    } on Object {
      if (_current(capture)) {
        _finishCapture(
          capture,
          failure: 'Не удалось запустить распознавание речи.',
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _releaseCapture() {
    final capture = _capture;
    if (capture == null || capture.released) return;
    setState(() => capture.released = true);
    if (capture.ready || capture.ended) _stopCapture(capture);
  }

  void _stopCapture(_VoiceCapture capture) {
    if (capture.ended) {
      _finishCapture(capture);
      return;
    }
    capture.timeout = Timer(const Duration(seconds: 3), () {
      if (!_current(capture)) return;
      unawaited(_cancelSpeech());
      _finishCapture(capture);
    });
    unawaited(_stopSpeech(capture));
  }

  Future<void> _stopSpeech(_VoiceCapture capture) async {
    try {
      await _speech.stop();
    } on Object {
      if (_current(capture)) {
        await _cancelSpeech();
        if (_current(capture)) _finishCapture(capture);
      }
    }
  }

  void _speechError(SpeechRecognitionError error) {
    final capture = _capture;
    if (capture == null) return;
    setState(() {
      capture.ended = true;
      capture.failure = switch (error.errorMsg) {
        'error_permission' =>
          'Разрешите доступ к микрофону в настройках Android.',
        'error_network' || 'error_network_timeout' => 'Сервис распознавания речи недоступен. Проверьте подключение к интернету.',
        'error_language_not_supported' || 'error_language_unavailable' =>
          'Русский язык недоступен в службе распознавания Android.',
        _ => null,
      };
    });
    if (capture.released) _finishCapture(capture);
  }

  void _finishCapture(_VoiceCapture capture, {String? failure}) {
    capture.timeout?.cancel();
    setState(() => _capture = null);
    final message = failure ?? capture.failure;
    final result = capture.result;
    if (message != null) {
      setState(() => _message = message);
      return;
    }
    final phrase = result?.recognizedWords.trim() ?? '';
    unawaited(
      _query(
        () => _findTargets(phrase),
        speak: true,
        confident:
            result?.finalResult == true && result!.isConfident(threshold: .55),
      ),
    );
  }

  Future<List<VoiceTarget>> _findTargets(String phrase) async {
    if (phrase.isEmpty) return const [];
    final revision = _revision;
    final catalog = _catalog ?? await widget.warehouse.products();
    if (!_currentQuery(revision)) return const [];
    _catalog = catalog;
    return matchVoiceQuery(phrase, catalog);
  }

  void _cancelCapture() {
    final capture = _capture;
    if (capture == null) return;
    capture.timeout?.cancel();
    setState(() => _capture = null);
    unawaited(_cancelSpeech());
  }

  Future<void> _cancelSpeech() async {
    try {
      await _speech.cancel();
    } on Object {
      // The service may already have stopped.
    }
  }

  void _clearAnswer() {
    _target = null;
    _answer = null;
    _message = null;
    _audioError = null;
    _choices = const [];
  }

  Future<void> _manualLookup(String phrase) => _query(
    () async => [
      if (recognizeCellAddress(phrase) case final address?) VoiceCell(address),
    ],
    speak: false,
  );

  Future<void> _query(
    Future<List<VoiceTarget>> Function() resolve, {
    required bool speak,
    bool confident = true,
  }) async {
    if (_busy || !widget.active) return;
    final revision = ++_revision;
    setState(() {
      _busy = true;
      _clearAnswer();
      if (!speak) _transcript = '';
    });
    try {
      if (_usedAudio) await _stopAudio();
      if (!_currentQuery(revision)) return;
      final matches = await resolve();
      if (!_currentQuery(revision)) return;
      if (matches.isEmpty) {
        final message = speak
            ? _repeatPrompt
            : 'Адрес не распознан. Укажите ячейку, например А-1-1.';
        setState(() => _message = message);
        if (speak) await _speak(message, revision);
      } else if (matches.length > 1 || !confident) {
        final message = matches.length > 1
            ? 'Уточните, какой товар вы ищете.'
            : 'Проверьте, правильно ли я расслышал.';
        setState(() {
          _choices = matches;
          _message = message;
        });
        final spoken = matches.length == 1
            ? 'Я услышал ${_spokenTarget(matches.single)}. Это верно?'
            : message;
        await _speak(spoken, revision);
      } else {
        final target = matches.single;
        setState(() => _target = target);
        final answer = await _read(target);
        if (!_currentQuery(revision)) return;
        setState(() => _answer = answer);
        if (speak) await _speak(answer.spoken, revision);
      }
    } on WarehouseError catch (error) {
      if (!_currentQuery(revision)) return;
      final missing =
          error.code == 'CELL_NOT_FOUND' || error.code == 'PRODUCT_NOT_FOUND';
      final message = speak && missing
          ? '${error.message} $_repeatPrompt'
          : error.message;
      setState(() => _message = message);
      if (speak && missing) await _speak(message, revision);
    } on Object {
      if (_currentQuery(revision)) {
        setState(() => _message = 'Не удалось прочитать данные склада.');
      }
    } finally {
      if (_currentQuery(revision)) setState(() => _busy = false);
    }
  }

  Future<_VoiceAnswer> _read(VoiceTarget target) async {
    switch (target) {
      case VoiceCell(:final address):
        final cell = await widget.warehouse.cell(address);
        return (
          rows: [
            for (final item in cell.items)
              (label: item.name, quantity: item.quantity),
          ],
          empty: 'Ячейка пуста',
          spoken:
              'Ячейка ${_spokenAddress(address)}. ${cell.items.isEmpty ? 'Ячейка пуста.' : cell.items.map((item) => '${item.name}, количество: ${item.quantity}').join('. ')}',
        );
      case VoiceProduct(:final product):
        final locations = await widget.warehouse.stock(product.id);
        return (
          rows: [
            for (final location in locations)
              (
                label: 'Ячейка ${location.address}',
                quantity: location.quantity,
              ),
          ],
          empty: 'Товара сейчас нет в доступных ячейках',
          spoken:
              '${product.name}. ${locations.isEmpty ? 'Товара сейчас нет в доступных ячейках.' : locations.map((location) => 'Ячейка ${_spokenAddress(location.address)}, количество: ${location.quantity}').join('. ')}',
        );
    }
  }

  String _spokenTarget(VoiceTarget target) => switch (target) {
    VoiceCell(:final address) => 'ячейку ${_spokenAddress(address)}',
    VoiceProduct(:final product) => product.name,
  };

  String _spokenAddress(String address) {
    final parts = address.split('-');
    final zone = switch (parts.first) {
      'A' => 'а',
      'B' => 'бэ',
      final zone => zone,
    };
    return [zone, ...parts.skip(1)].join(', ');
  }

  Future<void> _speak(String text, int revision) async {
    _usedAudio = true;
    try {
      final languageSet = await _tts.setLanguage('ru-RU');
      if (!_currentQuery(revision)) return;
      if (languageSet != 1 && languageSet != true) {
        throw StateError('Russian voice unavailable');
      }
      final started = await _tts.speak(text);
      if (started != 1 && started != true) throw StateError('TTS failed');
    } on Object {
      if (_currentQuery(revision)) {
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
    _revision++;
    _catalog = null;
    _busy = false;
    if (_recognizerOwner == this) {
      _recognizerOwner = null;
      if (_capture != null) unawaited(_cancelSpeech());
    }
    _capture?.timeout?.cancel();
    _capture = null;
    if (_usedAudio) unawaited(_stopAudio());
  }

  @override
  void didUpdateWidget(covariant VoicePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active && oldWidget.active) _leaveVoice();
  }

  @override
  void dispose() {
    _addressInput.dispose();
    _leaveVoice();
    super.dispose();
  }

  Widget _micButton() {
    final capture = _capture;
    final canStart = widget.active && !_busy && !_starting && capture == null;
    final holding = capture != null && !capture.released;
    final label = capture == null
        ? 'Удерживайте, чтобы говорить'
        : capture.released
        ? 'Распознаём…'
        : capture.ended
        ? 'Отпустите кнопку'
        : capture.ready
        ? 'Говорите…'
        : 'Включаем микрофон…';
    return Semantics(
      button: true,
      enabled: canStart || holding,
      onTap: canStart
          ? _startCapture
          : holding
          ? _releaseCapture
          : null,
      child: GestureDetector(
        key: const ValueKey('hold-to-talk'),
        excludeFromSemantics: true,
        onTapDown: canStart ? (_) => unawaited(_startCapture()) : null,
        onTapUp: (_) => _releaseCapture(),
        onTapCancel: _cancelCapture,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: holding
                ? wmsAccent
                : canStart
                ? wmsOrange
                : wmsBorder,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  holding ? Icons.mic : Icons.mic_none,
                  color: canStart || holding ? wmsBackground : wmsMuted,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: canStart || holding ? wmsBackground : wmsMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 15, 16, 20),
    children: [
      WarehouseSurface(
        radius: 18,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Поиск по складу',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            const Text(
              'Назовите адрес ячейки или товар.',
              style: TextStyle(color: wmsMuted),
            ),
            const SizedBox(height: 14),
            _micButton(),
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
        enabled: !_busy && _capture == null,
        textCapitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.search,
        onSubmitted: _manualLookup,
        decoration: InputDecoration(
          labelText: 'Ввести адрес',
          hintText: 'A-1-1',
          suffixIcon: IconButton(
            tooltip: 'Найти ячейку',
            onPressed: _busy || _capture != null
                ? null
                : () => _manualLookup(_addressInput.text),
            icon: const Icon(Icons.search),
          ),
        ),
      ),
      if (_target case final target?)
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: Text(
            target.title,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      if (_busy)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: LinearProgressIndicator(),
        ),
      if (_answer case final answer?)
        WarehouseSurface(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(
            children: [
              if (answer.rows.isEmpty) ListTile(title: Text(answer.empty)),
              for (final row in answer.rows)
                ListTile(
                  title: Text(row.label),
                  trailing: Text('${row.quantity} шт.'),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _speak(answer.spoken, _revision),
                  icon: const Icon(Icons.volume_up_outlined),
                  label: const Text('Озвучить'),
                ),
              ),
            ],
          ),
        ),
      for (final message in [_message, _audioError].whereType<String>())
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(message, style: const TextStyle(color: wmsText)),
        ),
      for (final choice in _choices)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton(
            onPressed: _busy
                ? null
                : () => _query(() async => [choice], speak: true),
            child: Text(choice.title),
          ),
        ),
    ],
  );
}
