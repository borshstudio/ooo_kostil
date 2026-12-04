import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_api.dart';

void main() {
  test(
    'Демосклад проводит три операции и сохраняет остатки при ошибках',
    () async {
      final api = DemoWarehouseApi();

      Future<List<int>> balance() async => [
        for (final address in ['A-1-1', 'A-1-2'])
          (await api.cellItems(address))
              .where((item) => item.productId == 'p1')
              .fold(0, (total, item) => total + item.quantity),
      ];

      final putaway = await api.createTask(
        const TaskDraft(
          type: OperationType.putaway,
          productId: 'p1',
          quantity: 10,
          to: 'A-1-1',
        ),
      );
      expect(await balance(), [0, 0]);
      api.completeDemoTask(putaway.id, 10);
      expect(await balance(), [10, 0]);

      final move = await api.createTask(
        const TaskDraft(
          type: OperationType.move,
          productId: 'p1',
          quantity: 4,
          from: 'A-1-1',
          to: 'A-1-2',
        ),
      );
      api.completeDemoTask(move.id, 4);
      expect(await balance(), [6, 4]);

      final pick = await api.createTask(
        const TaskDraft(
          type: OperationType.pick,
          productId: 'p1',
          quantity: 3,
          from: 'A-1-2',
        ),
      );
      expect(
        () => api.completeDemoTask(pick.id, 3, code: api.demoCode('p2')),
        _errorCode('WRONG_PRODUCT'),
      );
      expect(await balance(), [6, 4]);

      api.completeDemoTask(pick.id, 3, code: api.demoCode('p1'));
      expect(await balance(), [6, 1]);
      final excessive = await api.createTask(
        const TaskDraft(
          type: OperationType.pick,
          productId: 'p1',
          quantity: 2,
          from: 'A-1-2',
        ),
      );
      expect(
        () => api.completeDemoTask(excessive.id, 2, code: api.demoCode('p1')),
        _errorCode('INSUFFICIENT_STOCK'),
      );
      expect(
        () => api.completeDemoTask(pick.id, 3, code: api.demoCode('p1')),
        _errorCode('TASK_ALREADY_COMPLETED'),
      );
      expect(await balance(), [6, 1]);
      expect((await api.operations()).map((op) => op.type), [
        OperationType.pick,
        OperationType.move,
        OperationType.putaway,
      ]);
      expect(
        (await api.tasks()).where((task) => task.isOpen).single.id,
        excessive.id,
      );
    },
  );
}

Matcher _errorCode(String code) => throwsA(
  isA<WarehouseApiException>().having((error) => error.code, 'code', code),
);
