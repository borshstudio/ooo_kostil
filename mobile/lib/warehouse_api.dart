import 'dart:async';
import 'dart:convert';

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
  return url;
}

class WarehouseApi implements Warehouse {
  WarehouseApi(this._baseUrl, {http.Client? client, this.authorization})
    : _client = client ?? http.Client();

  final Uri _baseUrl;
  final http.Client _client;
  final String? authorization;

  @override
  Future<List<WarehouseTask>> openTasks() async =>
      (await _request(['tasks'], query: {'status': 'OPEN'}) as List)
          .cast<Map<String, dynamic>>()
          .map(WarehouseTask.fromJson)
          .toList();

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
      if (!task.done || task.id != taskId) {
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
    final prefix = _baseUrl.pathSegments.toList();
    while (prefix.isNotEmpty && prefix.last.isEmpty) {
      prefix.removeLast();
    }
    final url = _baseUrl.replace(
      pathSegments: [...prefix, ...path],
      queryParameters: query,
    );
    final request = http.Request(body == null ? 'GET' : 'POST', url)
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    if (authorization case final value?) {
      request.headers['Authorization'] = value;
    }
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
    } on http.ClientException {
      throw WarehouseError(
        'OFFLINE',
        'Не удалось связаться с сервером.',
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
    final code = details['code'] as String? ?? 'HTTP_${response.statusCode}';
    final message = switch (code) {
      'UNKNOWN_CODE' => 'Этикетка не найдена в справочнике товаров.',
      'WRONG_PRODUCT' =>
        'На этикетке другой товар: '
            '${details['productName'] ?? 'позиция не совпадает с заданием'}.',
      'INSUFFICIENT_STOCK' =>
        'Недостаточно товара в ${details['address'] ?? 'ячейке'}. '
            'Доступно: ${details['availableQuantity'] ?? '—'} шт.',
      'CELL_NOT_FOUND' => 'Такой ячейки нет на складе.',
      'TASK_NOT_FOUND' => 'Задание не найдено.',
      'TASK_ALREADY_COMPLETED' => 'Задание уже выполнено.',
      'KEY_REUSED' => 'Сервер обнаружил конфликт ключа подтверждения.',
      'INVALID_QUANTITY' => 'Укажите положительное целое количество.',
      'INVALID_ADDRESS' => 'Проверьте адреса задания.',
      'HTTP_401' || 'HTTP_403' => 'Проверьте данные доступа к 1С.',
      _ =>
        details['message'] as String? ??
            'Ошибка сервера (${response.statusCode}).',
    };
    throw WarehouseError(
      code,
      message,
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
