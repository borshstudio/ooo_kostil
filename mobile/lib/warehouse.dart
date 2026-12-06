enum TaskType {
  putaway('Размещение'),
  move('Перемещение'),
  pick('Отбор');

  const TaskType(this.label);
  final String label;
}

class WarehouseTask {
  const WarehouseTask({
    required this.id,
    required this.type,
    required this.productId,
    required this.productName,
    required this.plannedQty,
    this.actualQty,
    this.from,
    this.to,
    this.done = false,
    this.urgent = false,
    this.employeeId,
    this.employeeFirstName,
    this.employeeLastName,
  });

  factory WarehouseTask.fromJson(Map<String, dynamic> json) => WarehouseTask(
    id: json['id'] as String,
    type: TaskType.values.byName((json['type'] as String).toLowerCase()),
    productId: json['productId'] as String,
    productName: json['productName'] as String,
    plannedQty: json['plannedQty'] as int,
    actualQty: json['actualQty'] as int?,
    from: json['from'] as String?,
    to: json['to'] as String?,
    urgent: json['urgent'] == true,
    employeeId: json['employeeId'] as String?,
    employeeFirstName: json['employeeFirstName'] as String?,
    employeeLastName: json['employeeLastName'] as String?,
    done: switch (json['status']) {
      'OPEN' => false,
      'DONE' => true,
      _ => throw const FormatException('Unknown task status'),
    },
  );

  final String id;
  final TaskType type;
  final String productId;
  final String productName;
  final int plannedQty;
  final int? actualQty;
  final String? from;
  final String? to;
  final bool done;
  final bool urgent;
  final String? employeeId;
  final String? employeeFirstName;
  final String? employeeLastName;

  bool get assigned => employeeId != null;

  String get priorityLabel => urgent ? 'Срочно' : 'Обычный';

  bool matchesExecution(WarehouseTask other) =>
      id == other.id &&
      type == other.type &&
      productId == other.productId &&
      plannedQty == other.plannedQty &&
      from == other.from &&
      to == other.to;

  String get route => [from, to].whereType<String>().join(' → ');

  String? get routeDestination => switch (type) {
    TaskType.pick => from,
    TaskType.putaway => to,
    TaskType.move => from == null || from == to ? null : to,
  };
}

typedef Product = ({String id, String name});
typedef StockItem = ({String productId, String name, int quantity});
typedef StockLocation = ({String address, int quantity});
typedef WarehouseCell = ({String address, List<StockItem> items});
typedef MapCell = ({
  String address,
  String zone,
  int row,
  int column,
  bool occupied,
});

class Confirmation {
  const Confirmation({
    required this.key,
    required this.quantity,
    required this.from,
    required this.to,
    this.code,
  });

  final String key;
  final int quantity;
  final String? from;
  final String? to;
  final String? code;

  Map<String, Object?> toJson() => {
    'actualQty': quantity,
    'from': from,
    'to': to,
    if (code != null) 'code': code,
  };
}

class ConfirmationAttempt {
  ConfirmationAttempt(this.task, this.request);

  final WarehouseTask task;
  final Confirmation request;
  bool outcomeUnknown = false;
  WarehouseError? reconciliationError;
}

class WarehouseError implements Exception {
  const WarehouseError(
    this.code,
    this.message, {
    this.uncertain = false,
    this.productId,
  });

  final String code;
  final String message;
  final bool uncertain;
  final String? productId;
}

abstract interface class Warehouse {
  Future<List<Product>> products();
  Future<Product> productByBarcode(String code);
  Future<List<WarehouseTask>> openTasks();
  Future<List<WarehouseTask>> completedTasks();
  Future<WarehouseTask?> task(String id);
  Future<WarehouseTask> start(String id);
  Future<List<MapCell>> mapCells();
  Future<Product> scan(String taskId, String code);
  Future<WarehouseTask> confirm(String taskId, Confirmation request);
  Future<WarehouseCell> cell(String address);
  Future<List<StockLocation>> stock(String productId);
  void close();
}
