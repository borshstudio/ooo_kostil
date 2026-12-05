import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/task_dialog.dart';
import 'package:smart_warehouse_desktop/voice_task.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_api.dart';

const _products = [Product('p1', 'Клавиатура'), Product('p2', 'Мышь')];
const _cells = [
  WarehouseCell('A-1-3', 'A', 1, 3, false),
  WarehouseCell('B-1-2', 'B', 1, 2, false),
];

class _VoiceApi extends DemoWarehouseApi {
  TaskDraft? submitted;
  @override
  Future<List<Product>> products(String query) async => _products;
  @override
  Future<WarehouseTask> createTask(TaskDraft draft) async {
    submitted = draft;
    return super.createTask(draft);
  }
}

void main() {
  test('Parses a catalog item spoken in the genitive plural', () {
    final draft = parseVoiceTask(
      'Разместить десять коробок упаковочных в А один два',
      const [Product('box', 'Коробка упаковочная')],
      const [WarehouseCell('A-1-2', 'A', 1, 2, false)],
    );
    expect(draft.productId, 'box');
    expect(draft.quantity, 10);
    expect(draft.to, 'A-1-2');
  });
  test(
    'Parses Russian inflections, numbers and explicit address directions',
    () {
      final placement = parseVoiceTask(
        'Разместить двадцать пять клавиатур в А один три',
        _products,
        _cells,
      );
      expect(
        (placement.type, placement.productId, placement.quantity, placement.to),
        (OperationType.putaway, 'p1', 25, 'A-1-3'),
      );
      final move = parseVoiceTask(
        'Переместить 5 клавиатур в Б-1-2 из A-1-3',
        _products,
        _cells,
      );
      expect(
        (move.type, move.from, move.to),
        (OperationType.move, 'A-1-3', 'B-1-2'),
      );
      final pick = parseVoiceTask(
        'Отобрать две мыши из Б тире один тире два',
        _products,
        _cells,
      );
      expect(
        (pick.type, pick.productId, pick.quantity, pick.from),
        (OperationType.pick, 'p2', 2, 'B-1-2'),
      );
    },
  );

  test(
    'Rejects unknown addresses, ambiguous products and invalid quantity',
    () {
      for (final phrase in [
        'разместить 5 клавиатур в A-1-9',
        'разместить -5 клавиатур',
        'отобрать 0 клавиатур',
      ]) {
        expect(
          () => parseVoiceTask(phrase, _products, _cells),
          throwsFormatException,
        );
      }
      expect(
        () => parseVoiceTask('разместить 5 клавиатур', const [
          Product('a', 'Клавиатура (SKU-001)'),
          Product('b', 'Клавиатура (SKU-002)'),
        ], _cells),
        throwsFormatException,
      );
    },
  );

  test('Parses the accusative form of one', () {
    final task = parseVoiceTask(
      'Отобрать одну клавиатуру из А один три',
      _products,
      _cells,
    );
    expect((task.quantity, task.from), (1, 'A-1-3'));
  });

  test('Parses the documented demo command', () {
    final task = parseVoiceTask(
      'Переместить пять фильтров воздушных из А один три в Б один два',
      const [Product('p1', 'Фильтр воздушный')],
      _cells,
    );
    expect((task.productId, task.from, task.to), ('p1', 'A-1-3', 'B-1-2'));
  });

  testWidgets('Transcript fills editable form before explicit submission', (
    tester,
  ) async {
    final api = _VoiceApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskDialog(api: api, cells: _cells),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Заполнить голосом'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Команда'),
      'Переместить пять клавиатур из A-1-3 в B-1-2',
    );
    await tester.tap(find.text('Заполнить форму'));
    await tester.pumpAndSettle();
    expect(api.submitted, isNull);
    expect(find.text('Перемещение'), findsOneWidget);
    expect(find.text('Клавиатура'), findsOneWidget);
    expect(find.text('A-1-3'), findsOneWidget);
    expect(find.text('B-1-2'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    await tester.tap(find.text('Создать задание'));
    await tester.pumpAndSettle();
    expect(api.submitted?.to, 'B-1-2');
  });
}
