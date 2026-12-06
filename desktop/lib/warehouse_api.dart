import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'warehouse.dart';

abstract interface class WarehouseApi {
  Future<List<Product>> products(String query);
  Future<Product?> productByBarcode(String code);
  Future<List<WarehouseCell>> cells();
  Future<List<CellItem>> cellItems(String address);
  Future<List<StockPosition>> stock(String productId);
  Future<List<WarehouseTask>> tasks({bool openOnly = false});
  Future<WarehouseTask> createTask(TaskDraft draft);
  Future<List<WarehouseOperation>> operations();
  void close();
}

class WarehouseApiException implements Exception {
  const WarehouseApiException(this.message, {this.code});

  final String message;
  final String? code;
}

class TaskSubmissionUncertain extends WarehouseApiException {
  const TaskSubmissionUncertain()
    : super(
        'Сервер не подтвердил создание задания. Проверьте список заданий перед повторной отправкой.',
      );
}

/// Checks current stock before sending a Windows operator's pick or move plan.
Future<WarehouseTask> createCheckedOperatorTask(
  WarehouseApi api,
  TaskDraft draft,
) async {
  if (draft.type.requiresFrom) {
    final source = draft.from;
    if (source == null || source.isEmpty) {
      throw const WarehouseApiException(
        'Выберите ячейку, в которой есть товар.',
        code: 'SOURCE_NO_STOCK',
      );
    }
    final List<StockPosition> stock;
    try {
      stock = await api.stock(draft.productId);
    } on WarehouseApiException catch (error) {
      throw WarehouseApiException(
        'Не удалось проверить остаток в ячейке $source. ${error.message}',
        code: 'SOURCE_STOCK_UNAVAILABLE',
      );
    }
    final available = stock
        .where((position) => position.address == source)
        .fold(0, (total, position) => total + position.quantity);
    if (available <= 0) {
      throw WarehouseApiException(
        'В ячейке $source больше нет доступного остатка этого товара.',
        code: 'SOURCE_NO_STOCK',
      );
    }
    if (draft.quantity > available) {
      throw WarehouseApiException(
        'В ячейке $source доступно $available шт. Уменьшите количество.',
        code: 'SOURCE_INSUFFICIENT_STOCK',
      );
    }
  }
  return api.createTask(draft);
}

class HttpWarehouseApi implements WarehouseApi {
  factory HttpWarehouseApi(
    Uri baseUrl, {
    required String username,
    required String password,
    http.Client? client,
  }) {
    if (parseBaseUrl(baseUrl.toString()) == null) {
      throw ArgumentError('Некорректный адрес HTTP-сервиса 1С.');
    }
    if (username.trim().isEmpty || username.contains(':') || password.isEmpty) {
      throw ArgumentError('Укажите логин и пароль 1С.');
    }
    final authorization =
        'Basic ${base64Encode(utf8.encode('$username:$password'))}';
    return HttpWarehouseApi._(baseUrl, authorization, client ?? http.Client());
  }

  HttpWarehouseApi._(this.baseUrl, this._authorization, this._client);

  static Uri? parseBaseUrl(String input) {
    final url = Uri.tryParse(input.trim());
    if (url == null ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      return null;
    }
    final host = url.host.toLowerCase();
    final loopback =
        host == 'localhost' ||
        (InternetAddress.tryParse(host)?.isLoopback ?? false);
    if (url.scheme != 'https' && !(url.scheme == 'http' && loopback)) {
      return null;
    }
    final path = url.path.replaceFirst(RegExp(r'/+$'), '');
    return path.endsWith('/hs/wms') ? url : null;
  }

  final Uri baseUrl;
  final String _authorization;
  final http.Client _client;

  Future<Object?> _request(
    List<String> path, {
    Map<String, String>? query,
    Json? body,
  }) async {
    final prefix = baseUrl.pathSegments.toList();
    while (prefix.isNotEmpty && prefix.last.isEmpty) {
      prefix.removeLast();
    }
    final uri = baseUrl.replace(
      pathSegments: [...prefix, ...path],
      queryParameters: query,
    );
    final abort = Completer<void>();
    final request =
        http.AbortableRequest(
            body == null ? 'GET' : 'POST',
            uri,
            abortTrigger: abort.future,
          )
          ..headers['Accept'] = 'application/json'
          ..headers['Authorization'] = _authorization;
    request.followRedirects = false;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }

    try {
      final result = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(
            const Duration(seconds: 8),
            onTimeout: () {
              abort.complete();
              throw TimeoutException('HTTP API deadline exceeded');
            },
          );
      if (result.statusCode < 200 || result.statusCode >= 300) {
        if (result.statusCode == 401) {
          throw const WarehouseApiException(
            '1С отклонила логин или пароль.',
            code: 'UNAUTHORIZED',
          );
        }
        if (body != null &&
            (result.statusCode == 408 || result.statusCode >= 500)) {
          throw const TaskSubmissionUncertain();
        }
        final error = _readError(result.bodyBytes);
        final message = error?['message'];
        final code = error?['code'];
        throw WarehouseApiException(
          message is String
              ? message
              : switch (result.statusCode) {
                  403 => 'У учётной записи 1С нет доступа к этой операции.',
                  404 =>
                    'Маршрут API не найден. Проверьте адрес публикации 1С.',
                  >= 300 && < 400 =>
                    'Сервер перенаправил запрос. Проверьте адрес публикации 1С.',
                  _ => 'Сервер ответил с ошибкой (${result.statusCode}).',
                },
          code: code is String
              ? code
              : switch (result.statusCode) {
                  403 => 'FORBIDDEN',
                  404 => 'ROUTE_NOT_FOUND',
                  >= 300 && < 400 => 'REDIRECT',
                  _ => 'HTTP_${result.statusCode}',
                },
        );
      }
      return jsonDecode(utf8.decode(result.bodyBytes));
    } on TimeoutException {
      if (body != null) throw const TaskSubmissionUncertain();
      throw const WarehouseApiException(
        'Сервер не ответил вовремя.',
        code: 'TIMEOUT',
      );
    } on TlsException {
      throw const WarehouseApiException(
        'Не удалось установить защищённое соединение с 1С. Проверьте HTTPS-адрес и сертификат стенда.',
        code: 'TLS_FAILURE',
      );
    } on http.ClientException {
      if (body != null) throw const TaskSubmissionUncertain();
      throw const WarehouseApiException(
        'Не удалось подключиться к серверу. Проверьте сеть и адрес стенда.',
        code: 'CONNECTION_FAILURE',
      );
    } on IOException {
      if (body != null) throw const TaskSubmissionUncertain();
      throw const WarehouseApiException(
        'Не удалось подключиться к серверу. Проверьте сеть и адрес стенда.',
        code: 'CONNECTION_FAILURE',
      );
    } on FormatException {
      if (body != null) throw const TaskSubmissionUncertain();
      throw const WarehouseApiException(
        'Сервер вернул некорректный JSON.',
        code: 'INVALID_RESPONSE',
      );
    }
  }

  Json? _readError(List<int> bytes) {
    try {
      final data = jsonDecode(utf8.decode(bytes));
      return data is Json ? data : null;
    } on FormatException {
      return null;
    }
  }

  Future<List<T>> _list<T>(
    String path,
    T Function(Json) parse, {
    Map<String, String>? query,
  }) async {
    final data = await _request([path], query: query);
    return _decode(
      () => (data as List).map((item) => parse(item as Json)).toList(),
    );
  }

  T _decode<T>(T Function() decode) {
    try {
      return decode();
    } on TypeError {
      throw _invalidResponse;
    } on FormatException {
      throw _invalidResponse;
    } on StateError {
      throw _invalidResponse;
    }
  }

  static const _invalidResponse = WarehouseApiException(
    'Ответ сервера не соответствует формату API 1С.',
    code: 'INVALID_RESPONSE',
  );

  @override
  Future<List<Product>> products(String query) =>
      _list('products', Product.fromJson, query: {'query': query});

  @override
  Future<Product?> productByBarcode(String code) async {
    final barcode = code.trim();
    if (barcode.isEmpty) return null;
    try {
      final products = await _list(
        'products',
        Product.fromJson,
        query: {'barcode': barcode},
      );
      return products.length == 1 ? products.single : null;
    } on WarehouseApiException catch (error) {
      if (error.code == 'UNKNOWN_CODE') return null;
      rethrow;
    }
  }

  @override
  Future<List<WarehouseCell>> cells() => _list('cells', WarehouseCell.fromJson);

  @override
  Future<List<CellItem>> cellItems(String address) async {
    final result = await _request(['cells', address]);
    return _decode(
      () => ((result as Json)['items'] as List)
          .map((item) => CellItem.fromJson(item as Json))
          .toList(),
    );
  }

  @override
  Future<List<StockPosition>> stock(String productId) =>
      _list('stock', StockPosition.fromJson, query: {'productId': productId});

  @override
  Future<List<WarehouseTask>> tasks({bool openOnly = false}) => _list(
    'tasks',
    WarehouseTask.fromJson,
    query: openOnly ? const {'status': 'OPEN'} : null,
  );

  @override
  Future<WarehouseTask> createTask(TaskDraft draft) async {
    if (draft.quantity < 1 || draft.quantity > maxPlannedQuantity) {
      throw const WarehouseApiException(
        'Укажите целое количество от 1 до 999 999 999.',
        code: 'INVALID_QUANTITY',
      );
    }
    final response = await _request(['tasks'], body: draft.toJson());
    try {
      return _decode<WarehouseTask>(
        () => WarehouseTask.fromJson(response as Json),
      );
    } on WarehouseApiException {
      throw const TaskSubmissionUncertain();
    }
  }

  @override
  Future<List<WarehouseOperation>> operations() =>
      _list('operations', WarehouseOperation.fromJson);

  @override
  void close() => _client.close();
}

class DemoWarehouseApi implements WarehouseApi {
  static const _products = [
    Product('p1', 'Фильтр воздушный'),
    Product('p2', 'Подшипник 6204'),
    Product('p3', 'Ремень приводной'),
    Product('p4', 'Масло гидравлическое'),
    Product('p5', 'Шайба оцинкованная'),
    Product('p6', 'Хомут монтажный'),
    Product('p7', 'Кабель силовой'),
    Product('p8', 'Клапан запорный'),
    Product('p9', 'Уплотнительное кольцо'),
    Product('p10', 'Крепёжный уголок'),
  ];

  static const _initialInventory = <String, Map<String, int>>{
    'A-1-3': {'p1': 12, 'p3': 4},
    'A-1-4': {'p2': 14},
    'A-2-2': {'p5': 9},
    'A-2-4': {'p7': 12, 'p8': 6},
    'A-3-1': {'p3': 8},
    'A-3-4': {'p10': 16},
    'B-1-1': {'p1': 24},
    'B-1-3': {'p4': 8},
    'B-2-2': {'p6': 15},
    'B-2-3': {'p2': 8},
    'B-3-2': {'p9': 15},
    'B-3-4': {'p4': 12},
  };

  final _inventory = {
    for (final entry in _initialInventory.entries) entry.key: {...entry.value},
  };
  final _tasks = <String, WarehouseTask>{};
  final _operations = <WarehouseOperation>[];

  Product? _findProduct(String productId) =>
      _products.where((product) => product.id == productId).firstOrNull;

  bool _isKnownAddress(String? address) =>
      address != null && RegExp(r'^[AB]-[1-3]-[1-4]$').hasMatch(address);

  @override
  Future<List<Product>> products(String query) async => _products
      .where(
        (product) => product.name.toLowerCase().contains(query.toLowerCase()),
      )
      .toList();

  @override
  Future<Product?> productByBarcode(String code) async => _products
      .where((product) => demoCode(product.id) == code.trim())
      .firstOrNull;

  @override
  Future<List<WarehouseCell>> cells() async => [
    for (final zone in ['A', 'B'])
      for (var row = 1; row <= 3; row++)
        for (var column = 1; column <= 4; column++)
          WarehouseCell(
            '$zone-$row-$column',
            zone,
            row,
            column,
            _inventory.containsKey('$zone-$row-$column'),
          ),
  ];

  @override
  Future<List<CellItem>> cellItems(String address) async => [
    for (final entry in (_inventory[address] ?? const <String, int>{}).entries)
      CellItem(
        entry.key,
        _products.firstWhere((p) => p.id == entry.key).name,
        entry.value,
      ),
  ];

  @override
  Future<List<StockPosition>> stock(String productId) async => [
    for (final entry in _inventory.entries)
      if (entry.value.containsKey(productId))
        StockPosition(entry.key, entry.value[productId]!),
  ];

  @override
  Future<List<WarehouseTask>> tasks({bool openOnly = false}) async => _tasks
      .values
      .toList()
      .reversed
      .where((t) => !openOnly || t.isOpen)
      .toList();

  @override
  Future<WarehouseTask> createTask(TaskDraft draft) async {
    final product = _findProduct(draft.productId);
    if (product == null) {
      throw const WarehouseApiException('Товар отсутствует в каталоге.');
    }
    if (draft.quantity <= 0 || draft.quantity > maxPlannedQuantity) {
      throw const WarehouseApiException(
        'Укажите целое количество от 1 до 999 999 999.',
        code: 'INVALID_QUANTITY',
      );
    }
    if ((draft.type.requiresFrom && !_isKnownAddress(draft.from)) ||
        (draft.type.requiresTo && !_isKnownAddress(draft.to)) ||
        (draft.type == OperationType.move && draft.from == draft.to)) {
      throw const WarehouseApiException(
        'Проверьте адреса ячеек.',
        code: 'INVALID_ADDRESS',
      );
    }
    final id = 'DEMO-${(_tasks.length + 1).toString().padLeft(3, '0')}';
    final task = WarehouseTask(
      id: id,
      status: 'OPEN',
      type: draft.type,
      productId: product.id,
      productName: product.name,
      plannedQuantity: draft.quantity,
      urgent: draft.urgent,
      from: draft.type.requiresFrom ? draft.from : null,
      to: draft.type.requiresTo ? draft.to : null,
    );
    _tasks[id] = task;
    return task;
  }

  String demoCode(String productId) =>
      (_products.indexWhere((product) => product.id == productId) + 1)
          .toString()
          .padLeft(5, '0');

  WarehouseTask completeDemoTask(String id, int quantity, {String? code}) {
    final task = _tasks[id];
    if (task == null) {
      throw const WarehouseApiException(
        'Задание не найдено.',
        code: 'TASK_NOT_FOUND',
      );
    }
    if (!task.isOpen) {
      throw const WarehouseApiException(
        'Задание уже выполнено. Остатки сохранены.',
        code: 'TASK_ALREADY_COMPLETED',
      );
    }
    if (quantity <= 0 || quantity > task.plannedQuantity) {
      throw const WarehouseApiException(
        'Фактическое количество должно быть от 1 до планового.',
        code: 'INVALID_QUANTITY',
      );
    }
    if (task.type == OperationType.pick) {
      if (!_products.any((product) => demoCode(product.id) == code)) {
        throw const WarehouseApiException(
          'Неизвестный тестовый код товара.',
          code: 'UNKNOWN_CODE',
        );
      }
      if (code != demoCode(task.productId)) {
        throw const WarehouseApiException(
          'Этот код относится к другому товару.',
          code: 'WRONG_PRODUCT',
        );
      }
    }
    if (task.from case final source?) {
      final available = _inventory[source]?[task.productId] ?? 0;
      if (available < quantity) {
        throw WarehouseApiException(
          'В ячейке $source доступно $available шт.',
          code: 'INSUFFICIENT_STOCK',
        );
      }
      _setQuantity(source, task.productId, available - quantity);
    }
    if (task.to case final destination?) {
      final available = _inventory[destination]?[task.productId] ?? 0;
      _setQuantity(destination, task.productId, available + quantity);
    }
    final completed = WarehouseTask(
      id: task.id,
      status: 'DONE',
      type: task.type,
      productId: task.productId,
      productName: task.productName,
      plannedQuantity: task.plannedQuantity,
      urgent: task.urgent,
      actualQuantity: quantity,
      from: task.from,
      to: task.to,
    );
    _tasks[id] = completed;
    _operations.add(
      WarehouseOperation(
        id: task.id,
        taskId: task.id,
        type: task.type,
        productName: task.productName,
        productId: task.productId,
        employee: task.employee,
        quantity: quantity,
        completedAt: DateTime.now(),
        from: task.from,
        to: task.to,
      ),
    );
    return completed;
  }

  void _setQuantity(String address, String productId, int quantity) {
    final items = _inventory.putIfAbsent(address, () => {});
    if (quantity > 0) {
      items[productId] = quantity;
    } else {
      items.remove(productId);
      if (items.isEmpty) _inventory.remove(address);
    }
  }

  @override
  Future<List<WarehouseOperation>> operations() async =>
      _operations.reversed.toList();

  @override
  void close() {}
}
