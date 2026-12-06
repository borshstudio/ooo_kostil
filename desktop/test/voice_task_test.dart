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
  Future<List<CellItem>> cellItems(String address) async =>
      address == 'A-1-3' ? const [CellItem('p1', 'Клавиатура', 5)] : [];
  @override
  Future<WarehouseTask> createTask(TaskDraft draft) async {
    submitted = draft;
    return super.createTask(draft);
  }
}

void main() {
  test(
    'Mixed spoken addresses preserve quantity and filter the source inventory',
    () async {
      const cells = [
        WarehouseCell('A-1-3', 'A', 1, 3, true),
        WarehouseCell('A-1-2', 'A', 1, 2, false),
      ];
      const products = [
        Product('plain', 'Кукуруза консервированная'),
        Product('large', 'Кукуруза консервированная 1 л'),
        Product('standard', 'Кукуруза консервированная стандарт'),
        Product('economy', 'Кукуруза консервированная эконом'),
        Product('water', 'Вода питьевая'),
      ];
      const speech =
          'Перемести из ячейки A1 три кукурузу три штуки в ячейку а один два';
      final matches = await resolveVoiceTask(
        speech,
        products,
        cells,
        readCell: (address) async {
          expect(address, 'A-1-3');
          return const [
            CellItem('large', 'Кукуруза консервированная 1 л', 5),
            CellItem('standard', 'Кукуруза консервированная стандарт', 0),
            CellItem('economy', 'Кукуруза консервированная эконом', 4),
            CellItem('water', 'Вода питьевая', 7),
          ];
        },
      );
      expect(matches.map((match) => match.product.id), ['large', 'economy']);
      for (final match in matches) {
        expect(
          (match.task.from, match.task.to, match.task.quantity),
          ('A-1-3', 'A-1-2', 3),
        );
      }
      final pick = await resolveVoiceTask(
        'Отбери три кукурузы',
        products,
        cells,
        defaultSource: 'A-1-3',
        readCell: (_) async => const [
          CellItem('large', 'Кукуруза консервированная 1 л', 5),
        ],
      );
      expect(
        (pick.single.product.id, pick.single.task.from),
        ('large', 'A-1-3'),
      );
      await expectLater(
        resolveVoiceTask(
          speech,
          products,
          cells,
          readCell: (_) async => const [CellItem('water', 'Вода питьевая', 5)],
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('A-1-3'),
          ),
        ),
      );
    },
  );

  test('Fills the spoken cell without inventing a missing quantity', () {
    const cells = [WarehouseCell('A-1-2', 'A', 1, 2, false)];
    const products = [
      Product('note', 'Блокнот 1 л'),
      Product('aa', 'Батарейки AA'),
      Product('aaa', 'Батарейки AAA'),
    ];
    for (final speech in [
      'Разместить блокнот в ячейке а один два',
      'Разместить блокнот в ячейке а 1 2',
    ]) {
      final task = parseVoiceTask(speech, products, cells);
      expect((task.productId, task.to, task.quantity), ('note', 'A-1-2', null));
    }
    final alternatives = matchVoiceTask(
      'Разместить батарейки а в ячейке один два',
      products,
      cells,
    );
    expect(alternatives.map((match) => match.product.id), ['aa', 'aaa']);
    expect(alternatives.map((match) => match.task.to), ['A-1-2', 'A-1-2']);
    expect(alternatives.map((match) => match.task.quantity), [null, null]);
    final withQuantity = parseVoiceTask(
      'Разместить пять блокнотов а в ячейке один два',
      products,
      cells,
    );
    expect((withQuantity.to, withQuantity.quantity), ('A-1-2', 5));
  });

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

  test('Recognizes different word forms and positions of the command', () {
    for (final (speech, type) in [
      ('Пять клавиатур в A-1-3, пожалуйста, разместите', OperationType.putaway),
      ('Из A-1-3 в B-1-2 пять клавиатур перенеси', OperationType.move),
      ('Две мыши из Б-1-2 отбери', OperationType.pick),
      ('Задание на отбор двух мышей из Б-1-2', OperationType.pick),
    ]) {
      expect(parseVoiceTask(speech, _products, _cells).type, type);
    }
  });

  test('Returns relevant variants and resolves an exact model or SKU', () {
    const products = [
      Product('aa', 'Батарейки AA (SKU-001)'),
      Product('aaa', 'Батарейки AAA (SKU-002)'),
      Product('other', 'Клавиатура'),
    ];
    final options = matchVoiceTask(
      'Пять батареек из B-1-2, пожалуйста, выдай',
      products,
      _cells,
    );
    expect(options.map((option) => option.product.id), ['aa', 'aaa']);
    expect(options.map((option) => option.task.quantity), [5, 5]);
    expect(options.map((option) => option.task.from), ['B-1-2', 'B-1-2']);
    expect(
      parseVoiceTask('Размести 5 батареек AAA', products, _cells).productId,
      'aaa',
    );
    expect(
      parseVoiceTask('Положи 5 SKU-001', products, _cells).productId,
      'aa',
    );
  });

  test('Distinguishes a quantity from a number in the product name', () {
    const products = [Product('a', 'Блокнот 1 л'), Product('b', 'Блокнот 2 л')];
    final task = parseVoiceTask('Размести 5 блокнотов 1 л', products, _cells);
    expect((task.productId, task.quantity), ('a', 5));
    final options = matchVoiceTask('Блокнотов 2 размести', products, _cells);
    expect(options.map((match) => match.product.id), ['a', 'b']);
    expect(options.map((match) => match.task.quantity), [2, 2]);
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
