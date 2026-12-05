import '../warehouse.dart';
import '../warehouse_api.dart';

class WarehouseSnapshot {
  WarehouseSnapshot({
    required List<WarehouseCell> cells,
    required Map<String, List<CellItem>> contents,
    required List<WarehouseTask> tasks,
    required List<WarehouseOperation> operations,
    required this.fullReadAt,
  }) : cells = List.unmodifiable(cells),
       contents = Map.unmodifiable(contents),
       tasks = List.unmodifiable(tasks),
       operations = List.unmodifiable(operations);

  final List<WarehouseCell> cells;
  final Map<String, List<CellItem>> contents;
  final List<WarehouseTask> tasks;
  final List<WarehouseOperation> operations;
  final DateTime fullReadAt;

  Map<String, int> stockOf(String productId) => {
    for (final entry in contents.entries)
      for (final item in entry.value)
        if (item.productId == productId && item.quantity > 0)
          entry.key: item.quantity,
  };
}

class SnapshotReader {
  const SnapshotReader(this.api);

  final WarehouseApi api;

  Future<WarehouseSnapshot> read({
    required WarehouseSnapshot? previous,
    required bool full,
    void Function(List<WarehouseCell>)? onInitialLayout,
  }) async {
    final (cells, tasks, operations) = await (
      api.cells().then((cells) {
        final sorted = [...cells]
          ..sort((a, b) {
            final zone = a.zone.compareTo(b.zone);
            if (zone != 0) return zone;
            final row = a.row.compareTo(b.row);
            return row == 0 ? a.column.compareTo(b.column) : row;
          });
        if (previous == null) onInitialLayout?.call(sorted);
        return sorted;
      }),
      api.tasks(),
      api.operations(),
    ).wait;

    final now = DateTime.now();
    full =
        full ||
        previous == null ||
        now.difference(previous.fullReadAt) >= const Duration(seconds: 30);
    final oldCells = {
      for (final cell in previous?.cells ?? <WarehouseCell>[])
        cell.address: cell,
    };
    final oldOperations = previous?.operations
        .map((operation) => operation.id)
        .toSet();
    final touched = {
      for (final op in operations)
        if (!(oldOperations?.contains(op.id) ?? false)) ...[
          if (op.from != null) op.from!,
          if (op.to != null) op.to!,
        ],
    };
    final contents = <String, List<CellItem>>{};
    final addresses = <String>[];
    for (final cell in cells) {
      final old = previous?.contents[cell.address];
      if (full ||
          old == null ||
          touched.contains(cell.address) ||
          oldCells[cell.address]?.occupied != cell.occupied) {
        addresses.add(cell.address);
      } else {
        contents[cell.address] = old;
      }
    }

    var cursor = 0;
    Future<void> readCells() async {
      while (cursor < addresses.length) {
        final address = addresses[cursor++];
        try {
          contents[address] = List.unmodifiable(await api.cellItems(address));
        } catch (_) {
          cursor = addresses.length;
          rethrow;
        }
      }
    }

    await Future.wait(
      List.generate(addresses.length.clamp(0, 6), (_) => readCells()),
    );
    return WarehouseSnapshot(
      cells: cells,
      contents: contents,
      tasks: tasks,
      operations: operations,
      fullReadAt: full ? now : previous.fullReadAt,
    );
  }
}
