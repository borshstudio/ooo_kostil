import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'warehouse.dart';

abstract interface class WarehouseApi {
  Future<List<Product>> products(String query);
  Future<List<WarehouseCell>> cells();
  Future<List<CellItem>> cellItems(String address);
  Future<List<StockPosition>> stock(String productId);
  Future<WarehouseTask> createTask(TaskDraft draft);
  Future<List<WarehouseOperation>> operations();
  void close();
}

class WarehouseApiException implements Exception {
  const WarehouseApiException(this.message, {this.code});

  final String message;
  final String? code;
}

class HttpWarehouseApi implements WarehouseApi {
  HttpWarehouseApi(this.baseUrl, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri baseUrl;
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
    final request = http.Request(body == null ? 'GET' : 'POST', uri)
      ..headers['Accept'] = 'application/json';
    request.followRedirects = false;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }

    try {
      final result = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 8));
      if (result.statusCode < 200 || result.statusCode >= 300) {
        final error = _readError(result.bodyBytes);
        throw WarehouseApiException(
          error?['message'] as String? ??
              'Сервер ответил с ошибкой (${result.statusCode}).',
          code: error?['code'] as String?,
        );
      }
      return jsonDecode(utf8.decode(result.bodyBytes));
    } on TimeoutException {
      throw const WarehouseApiException('Сервер не ответил вовремя.');
    } on http.ClientException {
      throw const WarehouseApiException('Не удалось подключиться к серверу.');
    } on FormatException {
      throw const WarehouseApiException('Сервер вернул некорректный JSON.');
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
    final data = await _request([path], query: query) as List;
    return data.map((item) => parse(item as Json)).toList();
  }

  @override
  Future<List<Product>> products(String query) =>
      _list('products', Product.fromJson, query: {'query': query});

  @override
  Future<List<WarehouseCell>> cells() => _list('cells', WarehouseCell.fromJson);

  @override
  Future<List<CellItem>> cellItems(String address) async {
    final result = await _request(['cells', address]) as Json;
    return (result['items'] as List)
        .map((item) => CellItem.fromJson(item as Json))
        .toList();
  }

  @override
  Future<List<StockPosition>> stock(String productId) =>
      _list('stock', StockPosition.fromJson, query: {'productId': productId});

  @override
  Future<WarehouseTask> createTask(TaskDraft draft) async =>
      WarehouseTask.fromJson(
        await _request(['tasks'], body: draft.toJson()) as Json,
      );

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

  static const _inventory = <String, Map<String, int>>{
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

  int _taskCount = 0;

  @override
  Future<List<Product>> products(String query) async => _products
      .where(
        (product) => product.name.toLowerCase().contains(query.toLowerCase()),
      )
      .toList();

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
  Future<WarehouseTask> createTask(TaskDraft draft) async => WarehouseTask(
    'DEMO-${(++_taskCount).toString().padLeft(3, '0')}',
    'OPEN',
  );

  @override
  Future<List<WarehouseOperation>> operations() async => [
    WarehouseOperation(
      id: 'demo-1',
      type: OperationType.putaway,
      productName: _products.first.name,
      quantity: 24,
      completedAt: DateTime(2026, 12, 4, 10, 15),
      to: 'B-1-1',
    ),
  ];

  @override
  void close() {}
}
