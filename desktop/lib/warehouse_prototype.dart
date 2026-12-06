import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_windows/webview_windows.dart';

import 'demo_checkpoint.dart';
import 'operator_placement.dart';
import 'operator_speech.dart';
import 'operator_storage.dart';
import 'voice_lookup.dart';
import 'voice_task.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';
import 'windows_clipboard_history.dart';

/// Sends scroll deltas and their WebView-local target to the browser bridge.
class PrototypeScrollInput extends StatelessWidget {
  const PrototypeScrollInput({
    super.key,
    required this.onScroll,
    required this.child,
  });

  final void Function(Offset position, double deltaY) onScroll;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerSignal: (event) {
      if (event is PointerScrollEvent &&
          event.scrollDelta.dy != 0 &&
          !HardwareKeyboard.instance.isControlPressed) {
        onScroll(event.localPosition, event.scrollDelta.dy);
      }
    },
    onPointerPanZoomUpdate: (event) {
      final deltaY = event.localPanDelta.dy;
      if (deltaY != 0) onScroll(event.localPosition, -deltaY);
    },
    child: child,
  );
}

class WarehousePrototype extends StatefulWidget {
  const WarehousePrototype({
    super.key,
    required this.useMock,
    required this.initialUrl,
  });

  final bool useMock;
  final String initialUrl;

  @override
  State<WarehousePrototype> createState() => _WarehousePrototypeState();
}

class _WarehousePrototypeState extends State<WarehousePrototype> {
  final _windowsView = Platform.isWindows ? WebviewController() : null;
  WebViewController? _macView;
  StreamSubscription<dynamic>? _messages;
  HttpWarehouseApi? _api;
  final _operatorSpeech = OperatorSpeech();
  final _checkpoint = DemoCheckpoint();
  bool _ready = false;
  bool _failed = false;
  void _paste() => unawaited(_pasteIntoField());

  @override
  void initState() {
    super.initState();
    if (_windowsView != null) {
      WindowsClipboardHistory.instance.pasteInWebView = _paste;
    }
    unawaited(_load());
  }

  Future<void> _pasteIntoField() async {
    if (!_ready || ModalRoute.of(context)?.isCurrent != true) return;
    try {
      final editable = await _windowsView!.executeScript('canPasteIntoField()');
      if (editable != true || !mounted) return;
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (text == null || !mounted) return;
      await _windowsView.executeScript('pasteIntoField(${_scriptJson(text)})');
    } on PlatformException {
      // The WebView can close while the clipboard operation is in flight.
    }
  }

  Future<void> _scroll(Offset position, double deltaY) async {
    if (!_ready || ModalRoute.of(context)?.isCurrent != true) return;
    try {
      final args = _scriptJson([position.dx, position.dy, deltaY]);
      await _windowsView!.executeScript('window.scrollPrototype?.(...$args)');
    } on PlatformException {
      // The window can close before the event reaches WebView2.
    }
  }

  Future<void> _load() async {
    try {
      final template = await rootBundle.loadString(
        'assets/prototype/index.html',
      );
      final adapter = await rootBundle.loadString('assets/prototype/live.js');
      final choices = await rootBundle.loadString(
        'assets/prototype/choices.js',
      );
      final dashboard = await rootBundle.loadString(
        'assets/prototype/dashboard.js',
      );
      final analytics = await rootBundle.loadString(
        'assets/prototype/analytics.js',
      );
      final rackScene = await rootBundle.loadString(
        'assets/prototype/rack_scene.js',
      );
      final voiceAssistant = await rootBundle.loadString(
        'assets/prototype/voice_assistant.js',
      );
      final styles = await rootBundle.loadString(
        'packages/ui_kit/warehouse.css',
      );
      final categoryArt = await rootBundle.load(
        'assets/categories/category-sheet.jpg',
      );
      final categoryImage = base64Encode(
        categoryArt.buffer.asUint8List(
          categoryArt.offsetInBytes,
          categoryArt.lengthInBytes,
        ),
      );
      final font = await rootBundle.load('assets/fonts/Inter.ttf');
      final inter = base64Encode(
        font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes),
      );
      final theme = await _readTheme();
      if (!mounted) return;
      final isMacOS = Platform.isMacOS;
      final transport = isMacOS
          ? 'const sendWarehouseRequest = payload => WarehouseBridge.postMessage(JSON.stringify(payload));'
          : '''
const sendWarehouseRequest = payload => window.chrome.webview.postMessage(payload);
window.chrome.webview.addEventListener('message', event => window.receiveWarehouseResponse(event.data));
''';
      final html = template
          .replaceFirst('data-theme="dark"', 'data-theme="$theme"')
          .replaceFirst('/* WAREHOUSE_STYLES */', styles)
          .replaceFirst(
            '/* CATEGORY_ART */',
            ':root { --category-art: url(data:image/jpeg;base64,$categoryImage); }',
          )
          .replaceFirst('/* LOCAL_FONT */', '''
@font-face {
  font-family: Inter;
  src: url(data:font/ttf;base64,$inter) format('truetype');
  font-weight: 400 700;
  font-display: swap;
}
''')
          .replaceFirst('/* MODE */ false', widget.useMock.toString())
          .replaceFirst(
            '/* WINDOWS_MICROPHONE */ false',
            Platform.isWindows.toString(),
          )
          .replaceFirst('/* RACK_SCENE */', rackScene)
          .replaceFirst('/* CHOICES */', choices)
          .replaceFirst('/* DASHBOARD_ADAPTER */', dashboard)
          .replaceFirst('/* ANALYTICS_ADAPTER */', analytics)
          .replaceFirst('/* HOST_TRANSPORT */', transport)
          .replaceFirst(
            '/* LIVE_ADAPTER */',
            widget.useMock
                ? ''
                : '''
const initialServiceUrl = ${_scriptJson(widget.initialUrl)};
const isMacOS = $isMacOS;
$adapter
$voiceAssistant
''',
          );
      final windowsView = _windowsView;
      if (windowsView != null) {
        await windowsView.initialize();
        if (!mounted) return;
        await windowsView.setPopupWindowPolicy(WebviewPopupWindowPolicy.deny);
        if (!mounted) return;
        _messages = windowsView.webMessage.listen(_handleMessage);
        await windowsView.loadStringContent(html);
      } else {
        await _loadMacView(html);
      }
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _loadMacView(String html) async {
    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) => request.url == 'about:blank'
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
      ),
    );
    await controller.addJavaScriptChannel(
      'WarehouseBridge',
      onMessageReceived: (message) {
        try {
          unawaited(_handleMessage(jsonDecode(message.message)));
        } on FormatException {
          // Only JSON requests from the bundled interface are accepted.
        }
      },
    );
    if (!mounted) return;
    _macView = controller;
    await controller.loadHtmlString(html);
  }

  String _scriptJson(Object? value) =>
      jsonEncode(value).replaceAll('<', r'\u003c');

  Future<void> _handleMessage(dynamic raw) async {
    if (raw is! Map || raw['id'] is! int) return;
    if (widget.useMock &&
        !const {
          'saveTheme',
          'microphoneSettings',
          'saveMicrophone',
        }.contains(raw['action'])) {
      return;
    }
    final id = raw['id'] as int;
    final Map<dynamic, dynamic> data = raw;
    Object? result;
    String? error;
    String? errorCode;
    var uncertain = false;
    try {
      result = await _dispatch(data);
    } on WarehouseApiException catch (exception) {
      error = exception.message;
      errorCode = exception.code;
      uncertain = exception is TaskSubmissionUncertain;
    } catch (_) {
      error = 'Не удалось выполнить действие.';
    }
    if (!mounted) return;
    try {
      final response = _scriptJson({
        'id': id,
        if (error == null) 'result': result else 'error': error,
        'code': ?errorCode,
        if (uncertain) 'uncertain': true,
      });
      final windowsView = _windowsView;
      if (windowsView != null) {
        await windowsView.postWebMessage(response);
      } else {
        await _macView?.runJavaScript(
          'window.receiveWarehouseResponse($response)',
        );
      }
    } on PlatformException {
      // The window can close while the response is being delivered.
    }
  }

  Future<Object?> _dispatch(Map<dynamic, dynamic> data) async {
    switch (data['action']) {
      case 'saveTheme':
        final theme = data['theme'];
        if (theme != 'light' && theme != 'dark') {
          throw const WarehouseApiException('Неизвестная тема оформления.');
        }
        await _saveTheme(theme as String);
        return null;
      case 'microphoneSettings':
        return _operatorSpeech.windows?.settings();
      case 'saveMicrophone':
        final deviceId = data['deviceId'];
        final speech = _operatorSpeech.windows;
        if (deviceId is! String || speech == null) {
          throw const WarehouseApiException('Не удалось выбрать микрофон.');
        }
        await speech.select(deviceId);
        return null;
      case 'connect':
        final url = HttpWarehouseApi.parseBaseUrl(data['url'] as String);
        final username = (data['username'] as String).trim();
        final password = data['password'] as String;
        if (url == null) {
          throw const WarehouseApiException(
            'Укажите HTTPS-адрес, оканчивающийся на /hs/wms.',
          );
        }
        if (username.isEmpty || username.contains(':') || password.isEmpty) {
          throw const WarehouseApiException('Укажите логин и пароль 1С.');
        }
        final candidate = HttpWarehouseApi(
          url,
          username: username,
          password: password,
        );
        try {
          final cells = await candidate.cells();
          if (!mounted) {
            candidate.close();
            return null;
          }
          _api?.close();
          _api = candidate;
          return _cellsJson(cells);
        } catch (_) {
          candidate.close();
          rethrow;
        }
      case 'disconnect':
        unawaited(_operatorSpeech.cancel());
        _api?.close();
        _api = null;
        return null;
      case 'copyTaskId':
        final taskId = data['taskId'] as String;
        await Clipboard.setData(ClipboardData(text: taskId));
        return null;
      case 'speechStop':
        return _operatorSpeech.finish(
          data['captureId'] as int,
          cancel: data['cancel'] == true,
        );
      case 'demoRollbackAvailable':
        return _checkpoint.available();
      case 'demoRollback':
        if (data['confirmation'] != 'ОТКАТ' ||
            data['publicationStopped'] != true) {
          throw const WarehouseApiException(
            'Подтвердите полный откат демобазы.',
          );
        }
        await _checkpoint.restore();
        _api?.close();
        _api = null;
        return null;
    }
    final api = _api;
    if (api == null) throw const WarehouseApiException('Войдите в 1С.');
    switch (data['action']) {
      case 'speechStart':
        await _operatorSpeech.start(data['captureId'] as int);
        return null;
      case 'cells':
        return _cellsJson(await api.cells());
      case 'cell':
        return [
          for (final item in await api.cellItems(data['address'] as String))
            {
              'productId': item.productId,
              'name': item.productName,
              'quantity': item.quantity,
            },
        ];
      case 'products':
        return [
          for (final product in await api.products(data['query'] as String))
            {
              'id': product.id,
              'name': product.name,
              'category': product.category,
            },
        ];
      case 'productByBarcode':
        final product = await api.productByBarcode(data['code'] as String);
        return product == null
            ? null
            : {
                'id': product.id,
                'name': product.name,
                'barcode': product.barcode,
                'category': product.category,
              };
      case 'stock':
        return [
          for (final location in await api.stock(data['productId'] as String))
            {'address': location.address, 'quantity': location.quantity},
        ];
      case 'tasks':
        return (await api.tasks()).map(_taskJson).toList();
      case 'operations':
        return [
          for (final operation in await api.operations())
            {
              'type': operation.type.label,
              'taskId': operation.taskId,
              'product': operation.productName,
              'productId': operation.productId,
              'employeeId': operation.employee?.id,
              'employeeName': operation.employee?.label,
              'quantity': operation.quantity,
              'from': operation.from,
              'to': operation.to,
              'completedAt': operation.completedAt.toIso8601String(),
            },
        ];
      case 'voiceAssistant':
        final text = data['text'] as String;
        final address = voiceLookupCell(text);
        switch (voiceAssistantIntent(text)) {
          case VoiceAssistantIntent.form:
            return {'kind': 'form'};
          case VoiceAssistantIntent.draft:
            return {
              'kind': 'draft',
              'matches': await _voiceDrafts(
                api,
                text,
                data['source'] as String?,
              ),
            };
          case VoiceAssistantIntent.cell:
            return {'kind': 'cell', 'address': address};
          case VoiceAssistantIntent.stock:
            final query = stripVoiceLookupCell(text);
            if (address != null && !namesVoiceStockProduct(query)) {
              return {'kind': 'cell', 'address': address};
            }
            final products = await api.products('');
            final matches = matchVoiceStockProducts(query, products);
            if (matches.isEmpty) {
              final sample = products.firstOrNull?.name;
              throw WarehouseApiException(
                sample == null
                    ? 'В каталоге этой базы пока нет товаров.'
                    : 'Товар не найден в каталоге этой базы. Попробуйте «Сколько товара „$sample“?»',
              );
            }
            return {
              'kind': 'stock',
              'address': address,
              'matches': [
                for (final product in matches)
                  {
                    'id': product.id,
                    'name': product.name,
                    'barcode': product.barcode,
                  },
              ],
            };
        }
      case 'placement':
        final quantity = _quantity(data);
        final fromAddress = data['from'] as String?;
        final products = await api.products('');
        final product = products
            .where((product) => product.id == data['productId'])
            .firstOrNull;
        if (product == null) {
          throw const WarehouseApiException('Выберите товар из каталога.');
        }
        final advice = await suggestOperatorPlacement(
          api,
          product,
          quantity,
          fromAddress: fromAddress,
          uniqueName:
              products.where((item) => item.name == product.name).length == 1,
        );
        if (advice == null) return null;
        return {
          'address': advice.plan.moves.single.address,
          'reason': advice.plan.comparison,
          'basis': advice.basis,
          'visits': advice.plan.visits,
          'missed': advice.plan.missed,
        };
      case 'createTask':
        final task = await createCheckedOperatorTask(
          api,
          TaskDraft(
            type: OperationType.parse(data['type'] as String),
            productId: data['productId'] as String,
            quantity: _quantity(data),
            from: data['from'] as String?,
            to: data['to'] as String?,
            urgent: data['urgent'] == true,
          ),
        );
        return _taskJson(task);
      default:
        throw const WarehouseApiException('Действие недоступно.');
    }
  }

  Future<List<Json>> _voiceDrafts(
    WarehouseApi api,
    String text,
    String? source,
  ) async {
    final (products, cells) = await (api.products(''), api.cells()).wait;
    try {
      return [
        for (final (product: product, task: task) in await resolveVoiceTask(
          text,
          products,
          cells,
          readCell: api.cellItems,
          defaultSource: source,
        ))
          {
            'type': task.type.code,
            'productId': product.id,
            'name': product.name,
            'barcode': product.barcode,
            'category': product.category,
            'quantity': task.quantity,
            'from': task.from,
            'to': task.to,
          },
      ];
    } on FormatException catch (error) {
      throw WarehouseApiException(error.message);
    }
  }

  Future<String> _readTheme() async {
    try {
      final directory = await operatorStorageDirectory();
      if (directory != null) {
        final file = File.fromUri(directory.uri.resolve('theme.txt'));
        if (await file.exists() &&
            (await file.readAsString()).trim() == 'light') {
          return 'light';
        }
      }
    } on FileSystemException {
      // Use the default theme if the preference cannot be read.
    } on PlatformException {
      // Use the default theme if storage is unavailable.
    } on MissingPluginException {
      // Use the default theme if native storage is unavailable.
    }
    return 'dark';
  }

  Future<void> _saveTheme(String theme) async {
    try {
      final directory = await operatorStorageDirectory();
      if (directory != null) {
        await directory.create(recursive: true);
        final file = File.fromUri(directory.uri.resolve('theme.txt'));
        await file.writeAsString(theme, flush: true);
        return;
      }
    } on FileSystemException {
      // The WebView keeps the selected theme for the current session.
    } on PlatformException {
      // The WebView keeps the selected theme for the current session.
    } on MissingPluginException {
      // The WebView keeps the selected theme for the current session.
    }
    throw const WarehouseApiException(
      'Не удалось сохранить тему на этом компьютере.',
    );
  }

  int _quantity(Map<dynamic, dynamic> data) {
    final quantity = data['quantity'];
    if (quantity is! int || quantity < 1 || quantity > maxPlannedQuantity) {
      throw const WarehouseApiException(
        'Введите целое число от 1 до 999 999 999.',
      );
    }
    return quantity;
  }

  List<Json> _cellsJson(List<WarehouseCell> cells) => [
    for (final cell in cells)
      {
        'address': cell.address,
        'zone': cell.zone,
        'row': cell.row,
        'column': cell.column,
        'occupied': cell.occupied,
      },
  ];

  Json _taskJson(WarehouseTask task) => {
    'id': task.id,
    'type': task.type.label,
    'product': task.productName,
    'productId': task.productId,
    'qty': task.plannedQuantity,
    'actual': task.actualQuantity,
    'from': task.from,
    'to': task.to,
    'status': task.isDone ? 'done' : 'active',
    'employeeId': task.employee?.id,
    'employeeName': task.employee?.label,
    'startedAt': task.startedAt?.toUtc().toIso8601String(),
    'assignmentId': task.assignmentId,
    'urgent': task.urgent,
  };

  @override
  void dispose() {
    unawaited(_operatorSpeech.cancel());
    if (WindowsClipboardHistory.instance.pasteInWebView == _paste) {
      WindowsClipboardHistory.instance.pasteInWebView = null;
    }
    unawaited(_messages?.cancel());
    _api?.close();
    unawaited(_windowsView?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: _failed
        ? Center(
            child: Text(
              Platform.isWindows
                  ? 'Не удалось открыть интерфейс. Проверьте установленный Microsoft Edge WebView2.'
                  : 'Не удалось открыть интерфейс склада.',
            ),
          )
        : _ready
        ? Column(
            children: [
              if (widget.useMock)
                MaterialBanner(
                  backgroundColor: Theme.of(context).colorScheme.errorContainer,
                  content: const Text('Тестовые данные, не 1С'),
                  actions: const [SizedBox.shrink()],
                ),
              Expanded(
                child: _windowsView != null
                    ? PrototypeScrollInput(
                        onScroll: (position, deltaY) =>
                            unawaited(_scroll(position, deltaY)),
                        child: Webview(_windowsView),
                      )
                    : WebViewWidget(controller: _macView!),
              ),
            ],
          )
        : const Center(child: CircularProgressIndicator()),
  );
}
