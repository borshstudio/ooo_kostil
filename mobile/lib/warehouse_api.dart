import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'warehouse.dart';

Uri? parseBaseUrl(String text) {
  final url = Uri.tryParse(text.trim());
  if (url == null ||
      !const {'http', 'https'}.contains(url.scheme) ||
      url.host.isEmpty ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment) {
    return null;
  }
  final prefix = url.pathSegments.toList();
  while (prefix.isNotEmpty && prefix.last.isEmpty) {
    prefix.removeLast();
  }
  if (prefix.length < 2 ||
      prefix.any((segment) => segment.isEmpty) ||
      prefix[prefix.length - 2] != 'hs' ||
      prefix.last != 'wms' ||
      (url.scheme == 'http' &&
          !const {'localhost', '127.0.0.1', '::1'}.contains(url.host))) {
    return null;
  }
  return url.replace(pathSegments: prefix);
}

class WarehouseApi implements Warehouse {
  WarehouseApi(
    Uri baseUrl, {
    http.Client? client,
    required String username,
    required String password,
  }) : _baseUrl =
           parseBaseUrl(baseUrl.toString()) ??
           (throw ArgumentError('Invalid WMS base URL')),
       _client = client ?? http.Client(),
       _authorization =
           'Basic ${base64Encode(utf8.encode('$username:$password'))}';

  final Uri _baseUrl;
  final http.Client _client;
  final String _authorization;

  @override
  Future<List<Product>> products() async =>
      (await _request(['products']) as List)
          .cast<Map<String, dynamic>>()
          .map(
            (item) => (id: item['id'] as String, name: item['name'] as String),
          )
          .toList();

  @override
  Future<Product> productByBarcode(String code) async {
    final barcode = code.trim();
    final response = await _request(['products'], query: {'barcode': barcode});
    if (response
        case [
          {
            'id': final String id,
            'name': final String name,
            'barcode': final String returned,
          },
        ]
        when returned == barcode && barcode.isNotEmpty) {
      return (id: id, name: name);
    }
    throw const WarehouseError(
      'INVALID_BARCODE_RESPONSE',
      '1С не вернула товар по штрихкоду. Проверьте версию публикации.',
    );
  }

  @override
  Future<List<WarehouseTask>> openTasks() => _tasks(done: false);

  @override
  Future<List<WarehouseTask>> completedTasks() => _tasks(done: true);

  @override
  Future<WarehouseTask?> task(String id) async =>
      (await _tasks()).where((task) => task.id == id).firstOrNull;

  @override
  Future<WarehouseTask> start(String id) async {
    final json = await _request(['tasks', id, 'start'], body: const {});
    try {
      final task = WarehouseTask.fromJson(json as Map<String, dynamic>);
      if (task.done || !task.assigned || task.id != id) {
        throw const FormatException();
      }
      return task;
    } on Object {
      throw const WarehouseError(
        'INVALID_RESPONSE',
        '1С не подтвердила назначение задания. Обновите список или повторите принятие.',
      );
    }
  }

  Future<List<WarehouseTask>> _tasks({bool? done}) async {
    final response = await _request([
      'tasks',
    ], query: done == null ? null : {'status': done ? 'DONE' : 'OPEN'});
    try {
      final tasks = (response as List)
          .cast<Map<String, dynamic>>()
          .map(WarehouseTask.fromJson)
          .toList();
      if (done != null && tasks.any((task) => task.done != done)) {
        throw const FormatException();
      }
      return tasks;
    } on TypeError {
      throw const WarehouseError(
        'INVALID_RESPONSE',
        'Публикация 1С вернула неверный формат списка заданий.',
      );
    } on ArgumentError {
      throw const WarehouseError(
        'INVALID_RESPONSE',
        'Публикация 1С вернула неизвестный тип задания.',
      );
    } on FormatException {
      throw const WarehouseError(
        'INVALID_RESPONSE',
        'Публикация 1С вернула неверный статус задания.',
      );
    }
  }

  @override
  Future<List<MapCell>> mapCells() async => (await _request(['cells']) as List)
      .cast<Map<String, dynamic>>()
      .map((cell) {
        return (
          address: cell['address'] as String,
          zone: cell['zone'] as String,
          row: cell['row'] as int,
          column: cell['column'] as int,
          occupied: cell['occupied'] as bool,
        );
      })
      .toList();

  @override
  Future<Product> scan(String taskId, String code) async {
    final json = await _request(
      ['tasks', taskId, 'scan'],
      body: {'code': code},
    ) as Map<String, dynamic>;
    return (
      id: json['productId'] as String,
      name: json['productName'] as String,
    );
  }

  @override
  Future<WarehouseTask> confirm(String taskId, Confirmation request) async {
    final json = await _request(
      ['tasks', taskId, 'confirm'],
      body: request.toJson(),
      key: request.key,
    );
    try {
      final task = WarehouseTask.fromJson(json as Map<String, dynamic>);
      if (!task.done ||
          task.id != taskId ||
          task.actualQty != request.quantity ||
          task.from != request.from ||
          task.to != request.to) {
        throw const FormatException('Expected completed task');
      }
      return task;
    } on Object {
      throw const WarehouseError(
        'INVALID_RESPONSE',
        'Сервер не подтвердил итог операции.',
        uncertain: true,
      );
    }
  }

  @override
  Future<WarehouseCell> cell(String address) async {
    final json = await _request(['cells', address]) as Map<String, dynamic>;
    if (json['address'] != address) {
      throw const WarehouseError(
        'INVALID_RESPONSE',
        'Сервер вернул содержимое другой ячейки.',
      );
    }
    return (
      address: json['address'] as String,
      items: (json['items'] as List).cast<Map<String, dynamic>>().map((item) {
        return (
          productId: item['productId'] as String,
          name: item['productName'] as String,
          quantity: item['quantity'] as int,
        );
      }).toList(),
    );
  }

  @override
  Future<List<StockLocation>> stock(String productId) async {
    final json = await _request(['stock'], query: {'productId': productId});
    return (json as List).cast<Map<String, dynamic>>().map((item) {
      return (
        address: item['address'] as String,
        quantity: item['quantity'] as int,
      );
    }).toList();
  }

  Future<Object?> _request(
    List<String> path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
    String? key,
  }) async {
    final url = _baseUrl.replace(
      pathSegments: [..._baseUrl.pathSegments, ...path],
      queryParameters: query,
    );
    final request = http.Request(body == null ? 'GET' : 'POST', url)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json'
      ..headers['Authorization'] = _authorization;
    if (key != null) request.headers['Idempotency-Key'] = key;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      throw WarehouseError(
        'TIMEOUT',
        'Сервер не ответил вовремя.',
        uncertain: key != null,
      );
    } on HandshakeException {
      throw WarehouseError(
        'TLS',
        'Не удалось установить HTTPS-соединение. Проверьте сертификат публикации 1С.',
        uncertain: key != null,
      );
    } on http.ClientException {
      throw WarehouseError(
        'OFFLINE',
        'Не удалось связаться с сервером 1С. Проверьте адрес и сеть.',
        uncertain: key != null,
      );
    } on IOException {
      throw WarehouseError(
        'OFFLINE',
        'Не удалось связаться с сервером 1С. Проверьте адрес и сеть.',
        uncertain: key != null,
      );
    }
    final ok = response.statusCode >= 200 && response.statusCode < 300;
    Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      if (ok) {
        throw WarehouseError(
          'INVALID_RESPONSE',
          'Некорректный ответ сервера.',
          uncertain: key != null,
        );
      }
    }
    if (ok) return data;

    final details = data is Map<String, dynamic>
        ? data
        : const <String, dynamic>{};
    final code = switch (response.statusCode) {
      401 => 'HTTP_401',
      403 => 'FORBIDDEN',
      _ =>
        details['code'] is String
            ? details['code'] as String
            : 'HTTP_${response.statusCode}',
    };
    final serverMessage = details['message'];
    final productId = details['productId'];
    final message = switch (code) {
      'UNKNOWN_CODE' => 'Этикетка не найдена в справочнике товаров.',
      'WRONG_PRODUCT' =>
        'На этикетке другой товар: '
            '${details['productName'] ?? 'позиция не совпадает с заданием'}.',
      'INSUFFICIENT_STOCK' =>
        'Недостаточно товара в ${details['address'] ?? 'ячейке'}. '
            'Доступно: ${details['availableQuantity'] ?? '—'} шт.',
      'CELL_NOT_FOUND' => 'Такой ячейки нет на складе.',
      'TASK_NOT_FOUND' =>
        'Задание больше недоступно. Его мог взять другой кладовщик.',
      'TASK_ALREADY_COMPLETED' => 'Задание уже выполнено.',
      'KEY_REUSED' => 'Сервер обнаружил конфликт ключа подтверждения.',
      'INVALID_QUANTITY' =>
        serverMessage is String
            ? serverMessage
            : 'Укажите целое количество от 1 до планового.',
      'INVALID_ADDRESS' =>
        serverMessage is String ? serverMessage : 'Проверьте адреса задания.',
      'HTTP_401' => '1С отклонила логин или пароль.',
      'FORBIDDEN' =>
        'Недостаточно прав. Проверьте роль «КладовщикСклада» в 1С.',
      'HTTP_404' => 'HTTP-сервис 1С не найден. Проверьте адрес публикации и суффикс /hs/wms.',
      'HTTP_301' || 'HTTP_302' || 'HTTP_303' || 'HTTP_307' || 'HTTP_308' => 'Публикация перенаправляет запрос. Введите конечный адрес сервиса /hs/wms.',
      _ =>
        serverMessage is String
            ? serverMessage
            : 'Ошибка сервера (${response.statusCode}).',
    };
    throw WarehouseError(
      code,
      message,
      productId: productId is String ? productId : null,
      uncertain:
          key != null &&
          (response.statusCode >= 500 ||
              response.statusCode == 408 ||
              response.statusCode == 429),
    );
  }

  @override
  void close() => _client.close();
}
