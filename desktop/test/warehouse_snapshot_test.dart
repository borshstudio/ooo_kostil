import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/core/warehouse_snapshot.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_api.dart';

class _TrackingApi extends DemoWarehouseApi {
  final reads = <String>[];
  int activeReads = 0;
  int peakReads = 0;
  String? failedAddress;

  @override
  Future<List<CellItem>> cellItems(String address) async {
    reads.add(address);
    activeReads++;
    if (activeReads > peakReads) peakReads = activeReads;
    try {
      await Future<void>.delayed(Duration.zero);
      if (address == failedAddress) {
        throw const WarehouseApiException('Не удалось прочитать ячейку.');
      }
      return await super.cellItems(address);
    } finally {
      activeReads--;
    }
  }
}

void main() {
  test(
    'Перечитывает обе ячейки перемещения с сохранением старого снимка при сбое',
    () async {
      final api = _TrackingApi();
      final reader = SnapshotReader(api);
      final task = await api.createTask(
        TaskDraft(
          type: OperationType.move,
          productId: 'p1',
          quantity: 4,
          from: 'A-1-3',
          to: 'B-1-1',
        ),
      );
      final before = await reader.read(previous: null, full: false);
      expect(api.peakReads, 6);
      expect(before.stockOf('p1'), {'A-1-3': 12, 'B-1-1': 24});

      api.completeDemoTask(task.id, 4);
      api.failedAddress = 'B-1-1';
      await expectLater(
        reader.read(previous: before, full: false),
        throwsA(isA<WarehouseApiException>()),
      );
      expect(before.stockOf('p1'), {'A-1-3': 12, 'B-1-1': 24});
      expect(before.operations, isEmpty);

      api.failedAddress = null;
      api.reads.clear();
      final after = await reader.read(previous: before, full: false);
      expect(api.reads, unorderedEquals(['A-1-3', 'B-1-1']));
      expect(after.stockOf('p1'), {'A-1-3': 8, 'B-1-1': 28});
      expect(after.tasks.single.isDone, isTrue);
      expect(after.operations.single.id, task.id);
    },
  );
}
