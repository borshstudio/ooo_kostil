import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/operator_placement.dart';
import 'package:smart_warehouse_desktop/task_dialog.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_api.dart';

class _OrganizerApi extends DemoWarehouseApi {
  final layout = [
    for (final zone in ['A', 'B'])
      for (var i = 1; i <= 20; i++)
        WarehouseCell('$zone-1-$i', zone, 1, i, i == 2),
  ];
  final open = <WarehouseTask>[];
  final cellReads = <String>[];
  bool failJournal = false;
  TaskDraft? submitted;
  @override
  Future<List<WarehouseCell>> cells() async => layout;
  @override
  Future<List<CellItem>> cellItems(String address) async {
    cellReads.add(address);
    return const [CellItem('p1', 'Клавиатуры', 3), CellItem('p2', 'Мыши', 90)];
  }

  @override
  Future<List<WarehouseTask>> tasks({bool openOnly = false}) async {
    expect(openOnly, isTrue);
    return open;
  }

  @override
  Future<List<WarehouseOperation>> operations() async {
    if (failJournal) {
      throw const WarehouseApiException(
        'Сервер не ответил вовремя.',
        code: 'TIMEOUT',
      );
    }
    return [];
  }

  @override
  Future<List<Product>> products(String query) async => [
    const Product('p1', 'Клавиатуры'),
  ];
  @override
  Future<WarehouseTask> createTask(TaskDraft draft) async {
    submitted = draft;
    return WarehouseTask(
      id: 'test',
      status: 'OPEN',
      type: draft.type,
      productId: draft.productId,
      productName: 'Клавиатуры',
      plannedQuantity: draft.quantity,
      to: draft.to,
    );
  }
}

void main() {
  test(
    'Counts mixed stock, pending receipts and address-bound demand',
    () async {
      final api = _OrganizerApi();
      api.open.add(
        const WarehouseTask(
          id: '1',
          status: 'OPEN',
          type: OperationType.pick,
          productId: 'p1',
          productName: 'Клавиатуры',
          plannedQuantity: 8,
          from: 'B-1-2',
        ),
      );
      Future<String> recommend() async => (await suggestOperatorPlacement(
        api,
        const Product('p1', 'Клавиатуры'),
        5,
        uniqueName: true,
      ))!.plan.moves.single.address;
      expect(await recommend(), 'B-1-2');
      expect(api.cellReads, ['A-1-2', 'B-1-2']);
      api.open.add(
        const WarehouseTask(
          id: '2',
          status: 'OPEN',
          type: OperationType.putaway,
          productId: 'p2',
          productName: 'Мыши',
          plannedQuantity: 3,
          to: 'B-1-2',
        ),
      );
      expect(await recommend(), isNot('B-1-2'));
      expect(
        await suggestOperatorPlacement(
          api,
          const Product('p1', 'Клавиатуры'),
          101,
          uniqueName: true,
        ),
        isNull,
      );
    },
  );
  testWidgets('Operator applies the suggestion before submitting the task', (
    tester,
  ) async {
    final api = _OrganizerApi()..failJournal = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<Object>(
              context: context,
              builder: (_) => TaskDialog(
                api: api,
                cells: api.layout,
                product: const Product('p1', 'Клавиатуры'),
              ),
            ),
            child: const Text('Открыть форму'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть форму'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '5');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Подобрать по схеме организаторов'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Журнал недоступен'), findsOneWidget);
    final apply = find.widgetWithText(OutlinedButton, 'Выбрать A-1-2');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(api.submitted, isNull);
    await tester.tap(find.text('Создать задание'));
    await tester.pumpAndSettle();
    expect(api.submitted?.to, 'A-1-2');
  });
}
