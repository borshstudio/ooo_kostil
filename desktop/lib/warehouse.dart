enum OperationType {
  putaway('PUTAWAY', 'Размещение'),
  move('MOVE', 'Перемещение'),
  pick('PICK', 'Отбор');

  const OperationType(this.code, this.label);
  final String code;
  final String label;

  bool get requiresFrom => this != putaway;
  bool get requiresTo => this != pick;

  static OperationType parse(String code) =>
      values.firstWhere((type) => type.code == code);
}

typedef Json = Map<String, dynamic>;
const maxPlannedQuantity = 999999999;

class Product {
  const Product(this.id, this.name);

  factory Product.fromJson(Json data) =>
      Product(data['id'] as String, data['name'] as String);

  final String id;
  final String name;
}

class WarehouseCell {
  const WarehouseCell(
    this.address,
    this.zone,
    this.row,
    this.column,
    this.occupied,
  );

  factory WarehouseCell.fromJson(Json data) => WarehouseCell(
    data['address'] as String,
    data['zone'] as String,
    data['row'] as int,
    data['column'] as int,
    data['occupied'] as bool,
  );

  final String address;
  final String zone;
  final int row;
  final int column;
  final bool occupied;
}

class CellItem {
  const CellItem(this.productId, this.productName, this.quantity);

  factory CellItem.fromJson(Json data) => CellItem(
    data['productId'] as String,
    data['productName'] as String,
    data['quantity'] as int,
  );

  final String productId;
  final String productName;
  final int quantity;
}

class StockPosition {
  const StockPosition(this.address, this.quantity);

  factory StockPosition.fromJson(Json data) =>
      StockPosition(data['address'] as String, data['quantity'] as int);

  final String address;
  final int quantity;
}

class TaskDraft {
  const TaskDraft({
    required this.type,
    required this.productId,
    required this.quantity,
    this.from,
    this.to,
  });

  final OperationType type;
  final String productId;
  final int quantity;
  final String? from;
  final String? to;

  Json toJson() => {
    'type': type.code,
    'productId': productId,
    'plannedQty': quantity,
    'from': from,
    'to': to,
  };
}

class WarehouseTask {
  const WarehouseTask({
    required this.id,
    required this.status,
    required this.type,
    required this.productId,
    required this.productName,
    required this.plannedQuantity,
    this.actualQuantity,
    this.from,
    this.to,
  });

  factory WarehouseTask.fromJson(Json data) => WarehouseTask(
    id: data['id'] as String,
    status: data['status'] as String,
    type: OperationType.parse(data['type'] as String),
    productId: data['productId'] as String,
    productName: data['productName'] as String,
    plannedQuantity: data['plannedQty'] as int,
    actualQuantity: data['actualQty'] as int?,
    from: data['from'] as String?,
    to: data['to'] as String?,
  );

  final String id;
  final String status;
  final OperationType type;
  final String productId;
  final String productName;
  final int plannedQuantity;
  final int? actualQuantity;
  final String? from;
  final String? to;

  bool get isOpen => status == 'OPEN';
  bool get isDone => status == 'DONE';

  String get statusLabel => switch (status) {
    'OPEN' => 'Открыто',
    'DONE' => 'Выполнено',
    _ => status,
  };
}

class WarehouseOperation {
  const WarehouseOperation({
    required this.id,
    required this.type,
    required this.productName,
    required this.quantity,
    required this.completedAt,
    this.from,
    this.to,
  });

  factory WarehouseOperation.fromJson(Json data) => WarehouseOperation(
    id: data['id'] as String,
    type: OperationType.parse(data['type'] as String),
    productName: data['productName'] as String,
    quantity: data['actualQty'] as int,
    completedAt: DateTime.parse(data['completedAt'] as String),
    from: data['from'] as String?,
    to: data['to'] as String?,
  );

  final String id;
  final OperationType type;
  final String productName;
  final int quantity;
  final DateTime completedAt;
  final String? from;
  final String? to;
}
