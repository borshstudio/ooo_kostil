import 'dart:math';

import 'placement_planner.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';

/// Geometry, capacities and roles from the organizers' locations.csv.
bool matchesOrganizerLayout(List<WarehouseCell> cells) {
  return cells.length == 40 &&
      cells.map((c) => c.address).toSet().length == 40 &&
      cells.every(
        (c) =>
            (c.zone == 'A' || c.zone == 'B') &&
            c.row == 1 &&
            c.column >= 1 &&
            c.column <= 20 &&
            c.address == '${c.zone}-1-${c.column}',
      );
}

Future<({PlacementAdvice plan, String basis})?> suggestOperatorPlacement(
  WarehouseApi api,
  Product product,
  int quantity, {
  required bool uniqueName,
  String? fromAddress,
}) async {
  final cells = await api.cells();
  if (!matchesOrganizerLayout(cells)) {
    throw const WarehouseApiException(
      'Схема склада отличается от схемы организаторов.',
    );
  }
  if (fromAddress != null &&
      !cells.any((cell) => cell.address == fromAddress)) {
    throw const WarehouseApiException('Выберите исходную ячейку на карте.');
  }
  final tasks = await api.tasks(openOnly: true);
  final incoming = <String, int>{};
  for (final t in tasks) {
    if (t.to case final address?) {
      incoming.update(
        address,
        (q) => q + t.plannedQuantity,
        ifAbsent: () => t.plannedQuantity,
      );
    }
  }
  final slots = <PlacementSlot>[];
  for (var i = 0; i < cells.length; i += 5) {
    slots.addAll(
      await Future.wait(
        cells.skip(i).take(5).map((cell) async {
          final List<CellItem> items;
          try {
            items = cell.occupied || cell.address == fromAddress
                ? await api.cellItems(cell.address)
                : [];
          } on WarehouseApiException catch (error) {
            throw WarehouseApiException(
              'Не удалось сверить остатки в ячейке ${cell.address}. ${error.message}',
              code: error.code,
            );
          }
          final total = items.fold(0, (n, item) => n + item.quantity);
          final stock = items
              .where((item) => item.productId == product.id)
              .fold(0, (n, item) => n + item.quantity);
          final pending = incoming[cell.address] ?? 0;
          return PlacementSlot(
            cell.address,
            stock: stock,
            room: max(0, 100 - total - pending),
            pickFace: cell.column <= 10,
            empty: total + pending == 0,
          );
        }),
      ),
    );
  }
  final source = slots.where((slot) => slot.address == fromAddress).firstOrNull;
  if (source != null && source.stock < quantity) {
    throw WarehouseApiException(
      'В ячейке ${source.address} доступно ${source.stock} шт. Уменьшите количество.',
      code: 'SOURCE_INSUFFICIENT_STOCK',
    );
  }

  final demand = <PickDemand>[
    for (final task in tasks)
      if (task.productId == product.id &&
          task.type.requiresFrom &&
          task.from != null)
        (address: task.from, quantity: task.plannedQuantity),
  ];
  var basis = 'Открытые отборы и перемещения: ${demand.length}.';
  if (demand.isEmpty) {
    final cutoff = DateTime.now().toUtc().subtract(const Duration(hours: 24));
    List<WarehouseOperation>? operations;
    try {
      operations = await api.operations();
    } on WarehouseApiException {
      basis =
          'Журнал недоступен. Подбор выполнен по остаткам и открытым заданиям.';
    }
    if (operations != null) {
      final history =
          operations
              .where(
                (op) =>
                    op.type == OperationType.pick &&
                    (op.productId != null
                        ? op.productId == product.id
                        : uniqueName && op.productName == product.name) &&
                    op.completedAt.isAfter(cutoff),
              )
              .toList()
            ..sort((a, b) => a.completedAt.compareTo(b.completedAt));
      for (final op in history) {
        demand.add((quantity: op.quantity, address: null));
      }
      basis = history.isEmpty
          ? 'Открытых заданий и отборов за сутки нет.'
          : 'Прогноз по последним 24 часам: ${history.length} отборов.';
    }
  }
  if (source != null) {
    final remaining = source.stock - quantity;
    final planned = demand
        .where((order) => order.address == source.address)
        .fold(0, (sum, order) => sum + order.quantity);
    basis += ' После перемещения в ${source.address} останется $remaining шт.';
    if (planned > remaining) {
      basis +=
          ' Внимание: для открытых заданий по этой ячейке требуется $planned шт.';
    }
  }
  final plan = recommendPlacement(
    slots,
    quantity,
    demand,
    allowSplit: false,
    fromAddress: fromAddress,
  );
  return plan == null ? null : (plan: plan, basis: basis);
}
