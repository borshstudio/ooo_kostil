import 'warehouse.dart';

class DemoWarehouse implements Warehouse {
  DemoWarehouse({this.routeDemo = false}) {
    if (routeDemo) {
      _stock['A-3-3']!['p1'] = 3;
      _stock['B-2-1']!['p2'] = 2;
      _stock['B-1-3']!['p1'] = 4;
    }
  }

  final bool routeDemo;

  static const _control = (id: 'p1', name: 'Подшипник 6204');
  static const _other = (id: 'p2', name: 'Ремень A-42');
  static const _products = {'00123': _control, '00456': _other};
  static Iterable<(String, String)> testCodes(String productId) sync* {
    for (final entry in _products.entries) {
      yield (
        entry.value.id == productId ? 'Верный' : 'Другой товар',
        entry.key,
      );
    }
    yield ('Неизвестный', '00999');
  }

  static const _plan = [
    WarehouseTask(
      id: '1',
      type: TaskType.putaway,
      productId: 'p1',
      productName: 'Подшипник 6204',
      plannedQty: 10,
      to: 'A-1-1',
      urgent: true,
    ),
    WarehouseTask(
      id: '2',
      type: TaskType.move,
      productId: 'p1',
      productName: 'Подшипник 6204',
      plannedQty: 4,
      from: 'A-1-1',
      to: 'A-1-2',
    ),
    WarehouseTask(
      id: '3',
      type: TaskType.pick,
      productId: 'p1',
      productName: 'Подшипник 6204',
      plannedQty: 3,
      from: 'A-1-2',
    ),
    WarehouseTask(
      id: '4',
      type: TaskType.pick,
      productId: 'p1',
      productName: 'Подшипник 6204',
      plannedQty: 2,
      from: 'A-1-2',
    ),
  ];

  static const _routePlan = [
    WarehouseTask(
      id: '1042-3',
      type: TaskType.pick,
      productId: 'p1',
      productName: 'Подшипник 6204',
      plannedQty: 4,
      from: 'B-1-3',
    ),
    WarehouseTask(
      id: '1042-1',
      type: TaskType.pick,
      productId: 'p1',
      productName: 'Подшипник 6204',
      plannedQty: 3,
      from: 'A-3-3',
    ),
    WarehouseTask(
      id: '1042-2',
      type: TaskType.pick,
      productId: 'p2',
      productName: 'Ремень A-42',
      plannedQty: 2,
      from: 'B-2-1',
    ),
  ];

  final _stock =
      <String, Map<String, int>>{
          for (final zone in ['A', 'B'])
            for (var row = 1; row <= 3; row++)
              for (var col = 1; col <= 4; col++) '$zone-$row-$col': {},
        }
        ..['A-2-1']!['p1'] = 8
        ..['B-1-1']!['p2'] = 12;

  final _completed = <String, WarehouseTask>{};
  final _assigned = <String>{};
  final _replays = <(String, String), (Map<String, Object?>, WarehouseTask)>{};

  @override
  Future<List<Product>> products() async => _products.values.toList();

  @override
  Future<Product> productByBarcode(String code) async => _lookupProduct(code);

  @override
  Future<List<WarehouseTask>> openTasks() async {
    final visible = routeDemo
        ? _routePlan.where((task) => !_completed.containsKey(task.id))
        : [if (_completed.length < _plan.length) _plan[_completed.length]];
    return [
      for (final task in visible)
        _assigned.contains(task.id) ? _withEmployee(task) : task,
    ];
  }

  @override
  Future<List<WarehouseTask>> completedTasks() async =>
      _completed.values.toList().reversed.toList();

  @override
  Future<WarehouseTask?> task(String id) async =>
      _completed[id] ??
      (await openTasks()).where((task) => task.id == id).firstOrNull;

  @override
  Future<WarehouseTask> start(String id) async {
    final current = await task(id);
    if (current == null) {
      throw const WarehouseError('TASK_NOT_FOUND', 'Задание не найдено.');
    }
    if (current.done) {
      throw const WarehouseError(
        'TASK_ALREADY_COMPLETED',
        'Задание уже выполнено.',
      );
    }
    _assigned.add(id);
    return _withEmployee(current);
  }

  WarehouseTask _withEmployee(WarehouseTask task, {int? actualQty}) =>
      WarehouseTask(
        id: task.id,
        type: task.type,
        productId: task.productId,
        productName: task.productName,
        plannedQty: task.plannedQty,
        actualQty: actualQty,
        from: task.from,
        to: task.to,
        done: actualQty != null,
        urgent: task.urgent,
        employeeId: 'demo-worker',
      );

  @override
  Future<List<MapCell>> mapCells() async => [
    for (final entry in _stock.entries)
      (
        address: entry.key,
        zone: entry.key.split('-')[0],
        row: int.parse(entry.key.split('-')[1]),
        column: int.parse(entry.key.split('-')[2]),
        occupied: entry.value.values.any((quantity) => quantity > 0),
      ),
  ];

  WarehouseTask _findTask(String id) {
    final tasks = (routeDemo ? _routePlan : _plan).where(
      (task) => task.id == id,
    );
    if (tasks.isEmpty) {
      throw const WarehouseError('TASK_NOT_FOUND', 'Задание не найдено.');
    }
    return tasks.single;
  }

  Product _lookupProduct(String code) {
    final product = _products[code.trim()];
    if (product == null) {
      throw const WarehouseError(
        'UNKNOWN_CODE',
        'Этикетка не найдена в справочнике товаров.',
      );
    }
    return product;
  }

  Product _scan(WarehouseTask task, String code) {
    final product = _lookupProduct(code);
    if (product.id != task.productId) {
      throw WarehouseError(
        'WRONG_PRODUCT',
        'На этикетке другой товар: ${product.name}.',
        productId: product.id,
      );
    }
    return product;
  }

  @override
  Future<Product> scan(String taskId, String code) async {
    final task = _findTask(taskId);
    if (_completed.containsKey(taskId)) {
      throw const WarehouseError(
        'TASK_ALREADY_COMPLETED',
        'Задание уже выполнено.',
      );
    }
    if (task.type != TaskType.pick) {
      throw const WarehouseError(
        'INVALID_TYPE',
        'Этот запрос предназначен для отбора.',
      );
    }
    final product = _scan(task, code);
    await start(taskId);
    return product;
  }

  @override
  Future<WarehouseTask> confirm(String taskId, Confirmation request) async {
    final task = _findTask(taskId);
    final replayKey = (taskId, request.key);
    final body = request.toJson();
    if (_replays[replayKey] case final replay?) {
      if (body.entries.every((e) => replay.$1[e.key] == e.value) &&
          body.length == replay.$1.length) {
        return replay.$2;
      }
      throw const WarehouseError(
        'KEY_REUSED',
        'Ключ уже использован для другого запроса.',
      );
    }
    if (_completed.containsKey(taskId)) {
      throw const WarehouseError(
        'TASK_ALREADY_COMPLETED',
        'Задание уже выполнено.',
      );
    }
    if (task.from != request.from || task.to != request.to) {
      throw const WarehouseError(
        'INVALID_ADDRESS',
        'Проверьте адреса задания.',
      );
    }
    if (request.quantity <= 0 || request.quantity > task.plannedQty) {
      throw const WarehouseError(
        'INVALID_QUANTITY',
        'Укажите положительное количество в пределах плана.',
      );
    }
    if (task.type == TaskType.pick) {
      _scan(task, request.code ?? '');
    }

    final productId = task.productId;
    if (request.from case final from?) {
      final available = _stock[from]![productId] ?? 0;
      if (available < request.quantity) {
        throw WarehouseError(
          'INSUFFICIENT_STOCK',
          'Недостаточно товара в $from. Доступно: $available шт.',
        );
      }
      _stock[from]![productId] = available - request.quantity;
    }
    if (request.to case final to?) {
      final items = _stock[to]!;
      items[productId] = (items[productId] ?? 0) + request.quantity;
    }
    final completed = _withEmployee(task, actualQty: request.quantity);
    _completed[taskId] = completed;
    _replays[replayKey] = (body, completed);
    return completed;
  }

  @override
  Future<WarehouseCell> cell(String address) async {
    final items = _stock[address];
    if (items == null) {
      throw const WarehouseError(
        'CELL_NOT_FOUND',
        'Такой ячейки нет на складе.',
      );
    }
    return (
      address: address,
      items: [
        for (final product in _products.values)
          if ((items[product.id] ?? 0) > 0)
            (
              productId: product.id,
              name: product.name,
              quantity: items[product.id]!,
            ),
      ],
    );
  }

  @override
  Future<List<StockLocation>> stock(String productId) async => [
    for (final entry in _stock.entries)
      if ((entry.value[productId] ?? 0) > 0)
        (address: entry.key, quantity: entry.value[productId]!),
  ];

  @override
  void close() {}
}
