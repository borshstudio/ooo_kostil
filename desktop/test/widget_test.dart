import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/main.dart';
import 'package:smart_warehouse_desktop/task_dialog.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_api.dart';

class _RecordedDemo extends DemoWarehouseApi {
  TaskDraft? submitted;
  final quantities = {'A-1-1': 0, 'A-1-2': 0};
  List<WarehouseOperation> completed = [];

  @override
  Future<List<WarehouseCell>> cells() async => [
    for (final cell in await super.cells())
      WarehouseCell(
        cell.address,
        cell.zone,
        cell.row,
        cell.column,
        (quantities[cell.address] ?? 0) > 0 || cell.occupied,
      ),
  ];

  @override
  Future<List<CellItem>> cellItems(String address) async {
    final quantity = quantities[address];
    if (quantity == null) return super.cellItems(address);
    return [if (quantity > 0) CellItem('p1', 'Фильтр воздушный', quantity)];
  }

  @override
  Future<List<StockPosition>> stock(String productId) async => [
    ...await super.stock(productId),
    if (productId == 'p1')
      for (final entry in quantities.entries)
        if (entry.value > 0) StockPosition(entry.key, entry.value),
  ];

  @override
  Future<List<WarehouseOperation>> operations() async => completed;

  @override
  Future<WarehouseTask> createTask(TaskDraft draft) {
    submitted = draft;
    return super.createTask(draft);
  }
}

class _UnavailableJournal extends DemoWarehouseApi {
  @override
  Future<List<WarehouseOperation>> operations() async =>
      throw const WarehouseApiException('Журнал временно недоступен.');
}

class _LostCreateResponse extends DemoWarehouseApi {
  var submissions = 0;

  @override
  Future<WarehouseTask> createTask(TaskDraft draft) async {
    submissions++;
    await super.createTask(draft);
    throw const TaskSubmissionUncertain();
  }
}

class _FlakyStock extends DemoWarehouseApi {
  bool offline = false;
  int quantity = 12;

  @override
  Future<List<StockPosition>> stock(String productId) async {
    if (offline) throw const WarehouseApiException('Остатки недоступны.');
    return [StockPosition('A-1-3', quantity)];
  }
}

Future<void> _launch(WidgetTester tester, WarehouseApi api) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(WarehouseApp(api: api, isDemo: true));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Отбор из ячейки подставляет тип, адрес и единственный товар', (
    tester,
  ) async {
    final api = _RecordedDemo()..quantities['A-1-1'] = 4;
    await _launch(tester, api);
    await tester.tap(find.text('A-1-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отобрать отсюда'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '2');
    await tester.tap(find.text('Создать задание'));
    await tester.pumpAndSettle();
    expect(api.submitted?.toJson(), {
      'type': 'PICK',
      'productId': 'p1',
      'plannedQty': 2,
      'from': 'A-1-1',
      'to': null,
    });
  });

  testWidgets(
    'Остатки сохраняются при обрыве и перечитываются после восстановления',
    (tester) async {
      final api = _FlakyStock();
      await _launch(tester, api);
      await tester.enterText(find.byType(TextField), 'фильтр');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('A-1-3 · 12 шт.'), findsOneWidget);

      api.offline = true;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Остатки недоступны. Последнее обновление:'),
        findsOneWidget,
      );
      expect(find.text('A-1-3 · 12 шт.'), findsOneWidget);

      api.offline = false;
      api.quantity = 9;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.textContaining('Остатки недоступны.'), findsNothing);
      expect(find.text('A-1-3 · 9 шт.'), findsOneWidget);
    },
  );

  testWidgets('Потерянный ответ ведёт к проверке списка без второго POST', (
    tester,
  ) async {
    final api = _LostCreateResponse();
    await _launch(tester, api);
    await tester.enterText(find.byType(TextField), 'фильтр');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A-1-1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Разместить сюда'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '1000000000');
    await tester.tap(find.text('Создать задание'));
    await tester.pumpAndSettle();
    expect(
      find.text('Введите целое число от 1 до 999 999 999.'),
      findsOneWidget,
    );
    expect(api.submissions, 0);

    await tester.enterText(find.byType(TextFormField), '5');
    await tester.tap(find.text('Создать задание'));
    await tester.pumpAndSettle();
    expect(find.text('Создать задание'), findsNothing);
    expect(find.text('Задание DEMO-001 создано · Открыто'), findsOneWidget);
    expect(api.submissions, 1);
  });

  testWidgets(
    'Карточка задания показывает факт и позволяет прогнать демоподтверждение',
    (tester) async {
      final api = DemoWarehouseApi();
      final task = await api.createTask(
        const TaskDraft(
          type: OperationType.putaway,
          productId: 'p1',
          quantity: 10,
          to: 'A-1-1',
        ),
      );
      await _launch(tester, api);
      await tester.tap(find.text('Задания'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(task.id));
      await tester.pumpAndSettle();
      expect(find.text('План: 10 шт.'), findsOneWidget);

      await tester.tap(find.text('Имитировать выполнение'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Подтвердить в деморежиме'));
      await tester.pumpAndSettle();
      expect(find.text('Факт: 10 шт.'), findsOneWidget);
      await tester.tap(find.text('Проверить повторное подтверждение'));
      await tester.pumpAndSettle();
      expect(
        find.text('Задание уже выполнено. Остатки сохранены.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Куда: A-1-1'));
      await tester.pumpAndSettle();
      expect(find.text('Ячейка A-1-1'), findsOneWidget);
      expect(find.text('10 шт.'), findsOneWidget);
    },
  );

  testWidgets('Каталог связывает остатки товара с ячейкой на карте', (
    tester,
  ) async {
    await _launch(tester, DemoWarehouseApi());
    await tester.tap(find.text('Товары и остатки'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Фильтр воздушный'));
    await tester.pumpAndSettle();
    expect(find.text('Всего: 36 шт.'), findsOneWidget);
    await tester.tap(find.text('B-1-1 · 24 шт.'));
    await tester.pumpAndSettle();
    expect(find.text('Ячейка B-1-1'), findsOneWidget);
  });

  testWidgets('Карта доступна при ошибке загрузки журнала', (tester) async {
    await _launch(tester, _UnavailableJournal());

    await tester.tap(find.text('A-1-1'));
    await tester.pumpAndSettle();
    expect(find.text('Ячейка свободна.'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Журнал'));
    await tester.pumpAndSettle();
    expect(find.text('Журнал временно недоступен.'), findsOneWidget);
  });

  testWidgets(
    'Оператор находит товар, выдаёт задание из ячейки и видит синхронизацию',
    (tester) async {
      final api = _RecordedDemo();
      await _launch(tester, api);

      await tester.enterText(find.byType(TextField), 'фильтр');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('A-1-3 · 12 шт.'), findsOneWidget);
      expect(find.text('B-1-1 · 24 шт.'), findsOneWidget);

      await tester.tap(find.text('A-1-1'));
      await tester.pumpAndSettle();
      expect(find.text('Ячейка свободна.'), findsOneWidget);
      await tester.tap(find.text('Разместить сюда'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), '10');
      await tester.tap(find.text('Создать задание'));
      await tester.pumpAndSettle();
      expect(api.submitted?.toJson(), {
        'type': 'PUTAWAY',
        'productId': 'p1',
        'plannedQty': 10,
        'from': null,
        'to': 'A-1-1',
      });
      expect(find.text('Задание DEMO-001 создано · Открыто'), findsOneWidget);
      expect(find.byType(TaskDialog), findsNothing);
      await tester.tap(find.text('A-1-1'));
      await tester.pumpAndSettle();
      expect(find.text('Ячейка свободна.'), findsOneWidget);

      final time = DateTime.utc(2026, 12, 4);
      final operations = [
        WarehouseOperation(
          id: '1',
          type: OperationType.putaway,
          productName: 'Фильтр воздушный',
          quantity: 10,
          to: 'A-1-1',
          completedAt: time,
        ),
        WarehouseOperation(
          id: '2',
          type: OperationType.move,
          productName: 'Фильтр воздушный',
          quantity: 4,
          from: 'A-1-1',
          to: 'A-1-2',
          completedAt: time,
        ),
        WarehouseOperation(
          id: '3',
          type: OperationType.pick,
          productName: 'Фильтр воздушный',
          quantity: 3,
          from: 'A-1-2',
          completedAt: time,
        ),
      ];
      const snapshots = [(10, 0), (6, 4), (6, 1)];
      for (var index = 0; index < snapshots.length; index++) {
        final (first, second) = snapshots[index];
        api.quantities['A-1-1'] = first;
        api.quantities['A-1-2'] = second;
        api.completed = operations.take(index + 1).toList().reversed.toList();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.text('A-1-1 · $first шт.'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('selected-cell-panel')),
            matching: find.text('$first шт.'),
          ),
          findsOneWidget,
        );
        if (second > 0) {
          expect(find.text('A-1-2 · $second шт.'), findsOneWidget);
        } else {
          expect(find.text('A-1-2 · 0 шт.'), findsNothing);
        }
      }

      await tester.tap(find.byTooltip('Закрыть'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Журнал'));
      await tester.pumpAndSettle();
      expect(find.text('Журнал операций'), findsOneWidget);
      expect(
        tester.widget<DataTable>(find.byType(DataTable)).rows,
        hasLength(3),
      );
      for (final operation in ['Размещение', 'Перемещение', 'Отбор']) {
        expect(
          find.descendant(
            of: find.byType(DataTable),
            matching: find.text(operation),
          ),
          findsOneWidget,
        );
      }
      await tester.tap(find.widgetWithText(ChoiceChip, 'Отбор'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<DataTable>(find.byType(DataTable)).rows,
        hasLength(1),
      );
    },
  );

  testWidgets(
    'Предложенная ячейка становится источником отбора только после выбора',
    (tester) async {
      final api = _RecordedDemo();
      await _launch(tester, api);
      await tester.enterText(find.byType(TextField), 'фильтр');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      await tester.tap(find.text('A-1-3'));
      await tester.pumpAndSettle();
      final pick = find.text('Отобрать отсюда');
      await tester.ensureVisible(pick);
      await tester.tap(pick);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '20');
      await tester.pumpAndSettle();

      expect(find.textContaining('В A-1-3 сейчас 12 шт.'), findsOneWidget);
      expect(api.submitted, isNull);
      final suggestion = find.descendant(
        of: find.byType(TaskDialog),
        matching: find.text('B-1-1 · 24 шт.'),
      );
      await tester.ensureVisible(suggestion);
      await tester.tap(suggestion);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Создать задание'));
      await tester.pumpAndSettle();
      expect(api.submitted?.from, 'B-1-1');
      expect(api.submitted?.to, isNull);
    },
  );
}
