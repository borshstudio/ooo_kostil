import 'dart:math';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sklad_mobile/main.dart';
import 'package:sklad_mobile/picking_route.dart';
import 'package:sklad_mobile/warehouse_api.dart';

void main() {
  testWidgets('the live map includes only tasks the picker selected', (
    tester,
  ) async {
    final warehouse = WarehouseApi(
      Uri.parse('https://warehouse.test/hs/wms/'),
      username: 'worker',
      password: 'test',
      client: MockClient((request) async {
        final response = switch (request.url.path) {
          '/hs/wms/cells' => [
            {
              'address': 'A-1-1',
              'zone': 'A',
              'row': 1,
              'column': 1,
              'occupied': true,
            },
            {
              'address': 'A-1-2',
              'zone': 'A',
              'row': 1,
              'column': 2,
              'occupied': false,
            },
          ],
          '/hs/wms/tasks' => [
            for (final (address, product) in [
              ('A-1-1', 'Первый товар'),
              ('A-1-2', 'Второй товар'),
            ])
              {
                'id': address,
                'type': 'PICK',
                'status': 'OPEN',
                'productId': address,
                'productName': product,
                'plannedQty': 1,
                'from': address,
                'to': null,
              },
          ],
          _ => throw StateError('Unexpected URL ${request.url}'),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(home: Workbench(warehouse: warehouse, demo: false)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Карта'));
    await tester.pumpAndSettle();
    expect(find.text('Перейти к отбору'), findsNothing);
    await tester.tap(find.text('Выбрать задания'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Второй товар'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Построить маршрут'));
    await tester.pumpAndSettle();
    expect(find.text('Второй товар · 1 шт.'), findsOneWidget);
    expect(find.text('Первый товар · 1 шт.'), findsNothing);
    expect(find.text('По данным 1С ячейка пуста.'), findsOneWidget);
  });

  test(
    'plans the shortest open route using only aisles and one stop per cell',
    () {
      final layout = WarehouseLayout([
        for (final zone in ['A', 'B'])
          for (var row = 1; row <= 3; row++)
            for (var column = 1; column <= 4; column++)
              (
                address: '$zone-$row-$column',
                zone: zone,
                row: row,
                column: column,
                occupied: true,
              ),
      ]);
      const addresses = ['B-1-3', 'A-1-1', 'B-2-1', 'A-3-3'];
      final plan = layout.plan([...addresses, addresses.first]);

      expect(plan.path.first, layout.restArea);
      expect(plan.path.every(layout.isAisle), isTrue);
      for (var index = 1; index < plan.path.length; index++) {
        final delta = plan.path[index] - plan.path[index - 1];
        expect(delta.x.abs() + delta.y.abs(), 1);
      }
      expect(
        plan.stops.map((stop) => stop.address),
        unorderedEquals(addresses),
      );
      expect(plan.path.last, layout.access(plan.stops.last.address));
      expect(plan.steps, plan.path.length - 1);

      int bruteForce(List<String> pending, String? from) {
        if (pending.isEmpty) return 0;
        return pending
            .map((next) {
              return layout.plan([next], fromAddress: from).steps +
                  bruteForce(
                    pending.where((address) => address != next).toList(),
                    next,
                  );
            })
            .reduce(min);
      }

      expect(plan.steps, bruteForce(addresses, null));
      final nextLeg = layout.plan(['B-1-3', 'A-3-3'], fromAddress: 'A-3-3');
      expect(nextLeg.stops.first.address, 'A-3-3');
      expect(nextLeg.path.first, layout.access('A-3-3'));
    },
  );

  testWidgets(
    'map demo follows the route and advances after each confirmed pick',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(const WarehouseApp());
      await tap('Демо маршрута');
      expect(find.text('Заказ № 1042'), findsOneWidget);
      expect(find.text('Зона отдыха'), findsOneWidget);
      expect(find.text('Подшипник 6204 · 3 шт.'), findsOneWidget);

      for (final (address, product, quantity) in [
        ('A-3-3', 'Подшипник 6204', 3),
        ('B-2-1', 'Ремень A-42', 2),
        ('B-1-3', 'Подшипник 6204', 4),
      ]) {
        expect(find.text('$product · $quantity шт.'), findsOneWidget);
        await tap('Перейти к отбору');
        expect(find.text('Откуда · $address'), findsOneWidget);
        await tap('Тестовые коды');
        await tap('Верный');
        await tap('Адрес сверен');
        await tap('Подтвердить операцию');
        await tap('Продолжить маршрут');
      }

      expect(find.text('Маршрут завершён'), findsOneWidget);
      expect(find.text('Перейти к отбору'), findsNothing);
      final cellLabels = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .map((widget) => widget.properties.label);
      expect(cellLabels, containsAll(['A-3-3, Пусто', 'B-1-3, Пусто']));
    },
  );
}
