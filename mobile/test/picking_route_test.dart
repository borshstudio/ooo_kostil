import 'dart:math';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sklad_mobile/main.dart';
import 'package:sklad_mobile/picking_route.dart';
import 'package:sklad_mobile/warehouse.dart';
import 'package:sklad_mobile/warehouse_api.dart';
import 'package:sklad_mobile/warehouse_map_2d.dart';
import 'package:sklad_mobile/warehouse_map_3d.dart';
import 'package:sklad_mobile/warehouse_scene.dart';

import 'cell_scan_test_helper.dart';
import 'shift_test_helper.dart';

final _warehouseCells = <MapCell>[
  for (final zone in ['A', 'B'])
    for (var column = 1; column <= 20; column++)
      (
        address: '$zone-1-$column',
        zone: zone,
        row: 1,
        column: column,
        occupied: zone == 'A' ? column >= 3 : column <= 12,
      ),
];

void main() {
  testWidgets('map gestures, rotation lock and focus preserve the route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target.hitTestable());
      await tester.pumpAndSettle();
    }

    WarehouseScenePainter scene() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((widget) => widget.painter)
        .whereType<WarehouseScenePainter>()
        .single;

    Future<void> twoFingers(Finder map, Offset from, Offset to) async {
      final center = tester.getCenter(map);
      final first = await tester.startGesture(center - from);
      final second = await tester.startGesture(center + from);
      for (final step in [0.25, 0.5, 0.75, 1.0]) {
        final span = Offset.lerp(from, to, step)!;
        await first.moveTo(center - span);
        await second.moveTo(center + span);
        await tester.pump();
      }
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
    }

    final reset = find.byTooltip('Вернуть карту в начальное состояние');
    final enableRotation = find.byTooltip('Включить вращение');
    final lockRotation = find.byTooltip('Зафиксировать ракурс');
    final planMap = find.byType(InteractiveViewer);
    final sceneMap = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is WarehouseScenePainter,
    );

    await tester.pumpWidget(const WarehouseApp());
    await tap(find.text('Демо маршрута'));
    await startTestShift(tester);
    expect(find.text('1 из 3'), findsOneWidget);
    expect(find.text('B-3-4'), findsOneWidget);
    final planView = tester.widget<InteractiveViewer>(planMap);
    final planTransform = planView.transformationController!;
    await tap(find.text('Показать ячейку'));
    expect(planTransform.value.getMaxScaleOnAxis(), greaterThan(1));
    await tap(reset);
    expect(planTransform.value.isIdentity(), isTrue);
    expect(enableRotation, findsNothing);
    expect(find.byTooltip('Приблизить'), findsNothing);
    expect(find.byTooltip('Отдалить'), findsNothing);
    for (final span in [
      const Offset(24, 0),
      const Offset(0, 24),
      const Offset(18, 18),
    ]) {
      await twoFingers(planMap, span, span * 2.4);
      expect(planTransform.value.getMaxScaleOnAxis(), greaterThan(1));
      await tap(reset);
    }

    await tap(find.text('3D'));
    expect(scene().nextAddress, 'A-3-3');
    final route = scene().route;
    expect(route.path.first, scene().layout.restArea);
    expect(scene().layout.tiles['A-3-3']!.cell.occupied, isTrue);
    expect(scene().layout.tiles['A-3-2']!.cell.occupied, isFalse);

    expect(find.byTooltip('Повернуть влево'), findsNothing);
    expect(find.byTooltip('Повернуть вправо'), findsNothing);
    final initialOrientation = scene().orientation;
    await tester.drag(sceneMap, const Offset(64, 34));
    await tester.pumpAndSettle();
    expect(scene().orientation, initialOrientation);
    await tap(enableRotation);
    expect(lockRotation, findsOneWidget);
    await tester.drag(sceneMap, const Offset(68, 0));
    await tester.pumpAndSettle();
    final yawed = scene().orientation;
    expect(
      yawed.entry(2, 0),
      isNot(closeTo(initialOrientation.entry(2, 0), 0.001)),
    );
    await tester.drag(sceneMap, const Offset(0, -68));
    await tester.pumpAndSettle();
    final tilted = scene().orientation;
    expect(tilted.entry(2, 1), isNot(closeTo(yawed.entry(2, 1), 0.001)));
    await twoFingers(sceneMap, const Offset(33, 0), const Offset(0, 33));
    final rotated = scene().orientation;
    expect(rotated, isNot(tilted));
    for (var axis = 0; axis < 3; axis++) {
      expect(rotated.entry(2, axis), closeTo(tilted.entry(2, axis), 0.001));
    }
    await tap(lockRotation);
    await tester.drag(sceneMap, const Offset(-58, 60));
    await tester.pumpAndSettle();
    expect(scene().orientation, rotated);
    expect(scene().route.path, route.path);

    await tap(find.text('Показать ячейку'));
    expect(scene().focused, isTrue);
    expect(scene().orientation, rotated);
    await twoFingers(sceneMap, const Offset(22, 22), const Offset(53, 53));
    expect(scene().zoom, greaterThan(1));
    expect(scene().orientation, rotated);
    await tap(reset);
    expect(scene().zoom, 1);
    expect(scene().focused, isFalse);
    expect(scene().orientation, initialOrientation);
    expect(enableRotation, findsOneWidget);
    await tap(find.text('Показать ячейку'));
    expect(scene().focused, isTrue);

    await tap(find.text('Перейти к отбору'));
    await scanCellQr(tester, scanSourceLabel, 'A-3-3');
    await scanProductUnits(tester, 3);
    await tap(find.text('Подтвердить операцию'));
    await tap(find.text('Продолжить маршрут'));
    expect(scene().nextAddress, 'B-2-1');
    expect(scene().completedStops, 1);
    expect(find.text('2 из 3'), findsOneWidget);
    expect(scene().focused, isTrue);
    expect(scene().route.path.first, scene().layout.access('A-3-3'));
    expect(scene().layout.tiles['A-3-3']!.cell.occupied, isFalse);

    await tap(find.text('2D'));
    expect(find.byType(WarehouseMap3d), findsNothing);
    expect(find.text('Ремень A-42 · 2 шт.'), findsOneWidget);
    expect(find.text('2 из 3'), findsOneWidget);
    await tap(find.text('3D'));
    expect(scene().nextAddress, 'B-2-1');
    expect(scene().route.path.first, scene().layout.access('A-3-3'));
  });

  testWidgets('the live map includes only tasks the picker selected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final warehouse = WarehouseApi(
      Uri.parse('https://warehouse.test/hs/wms/'),
      username: 'worker',
      password: 'test',
      client: MockClient((request) async {
        final response = switch (request.url.path) {
          '/hs/wms/cells' => [
            for (final cell in _warehouseCells)
              {
                'address': cell.address,
                'zone': cell.zone,
                'row': cell.row,
                'column': cell.column,
                'occupied': cell.occupied,
              },
          ],
          '/hs/wms/tasks' => [
            for (final (address, product) in [
              ('A-1-1', 'Первый товар'),
              ('B-1-20', 'Второй товар'),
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
    await startTestShift(tester);
    await tapWorkspaceIcon(tester, 'Карта');
    expect(find.text('Ориентировочная схема'), findsOneWidget);
    expect(find.text('A-1-20'), findsOneWidget);
    expect(find.text('B-1-20'), findsOneWidget);
    expect(find.text('Сектор A'), findsOneWidget);
    expect(find.text('18 из 20 занято'), findsOneWidget);
    expect(find.text('12 из 20 занято'), findsOneWidget);
    expect(
      tester.getCenter(find.text('A-1-20')).dy,
      tester.getCenter(find.text('A-1-10')).dy,
    );
    final viewport = find.descendant(
      of: find.byType(WarehouseMap2d),
      matching: find.byType(SingleChildScrollView),
    );
    final firstCell = tester.getCenter(find.text('A-1-1'));
    final secondRow = tester.getCenter(find.text('B-1-1'));
    expect(firstCell.dx, secondRow.dx);
    await tester.drag(viewport, const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('A-1-1')).dx, lessThan(firstCell.dx));
    expect(
      tester.getCenter(find.text('A-1-1')).dx,
      tester.getCenter(find.text('B-1-1')).dx,
    );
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
    await tester.tap(find.text('Показать ячейку'));
    await tester.pumpAndSettle();
    final lastCell = find.descendant(
      of: viewport,
      matching: find.text('B-1-20'),
    );
    expect(
      tester.getRect(viewport).contains(tester.getCenter(lastCell)),
      isTrue,
    );
    final plan = tester.widget<WarehouseMap2d>(find.byType(WarehouseMap2d));
    await tester.tap(find.text('3D'));
    await tester.pumpAndSettle();
    final scene = tester.widget<WarehouseMap3d>(find.byType(WarehouseMap3d));
    expect(scene.layout, same(plan.layout));
    expect(scene.route.path, plan.route.path);
    final rendered = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is WarehouseScenePainter,
    );
    WarehouseScenePainter painter() =>
        tester.widget<CustomPaint>(rendered).painter! as WarehouseScenePainter;
    expect(painter().zoom, greaterThan(2));
    final orientation = painter().orientation;
    await tester.drag(rendered, const Offset(-145, 0));
    await tester.pumpAndSettle();
    expect(painter().pan.dx, lessThan(0));
    expect(painter().orientation, orientation);
    final center = tester.getCenter(rendered);
    final left = await tester.startGesture(center - const Offset(105, 0));
    final right = await tester.startGesture(center + const Offset(105, 0));
    for (final span in [75.0, 50.0, 30.0, 16.0]) {
      await left.moveTo(center - Offset(span, 0));
      await right.moveTo(center + Offset(span, 0));
      await tester.pump();
    }
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(painter().zoom, lessThanOrEqualTo(1));
  });

  test(
    'large rack rows face the shared aisle and retain all source addresses',
    () {
      final layout = WarehouseLayout(_warehouseCells.reversed.toList());
      expect(layout.tiles, hasLength(40));
      expect(layout.racks.map((rack) => (rack.zone, rack.width)), [
        ('A', 20),
        ('B', 20),
      ]);
      expect(layout.width, 22);
      expect(layout.height, 6);
      expect(layout.restArea, const Point(0, 2));
      expect(layout.access('A-1-1'), const Point(1, 2));
      expect(layout.access('B-1-1'), const Point(1, 3));

      final route = layout.plan(_warehouseCells.map((cell) => cell.address));
      expect(route.stops, hasLength(40));
      expect(route.path.first, layout.restArea);
      expect(route.path.every(layout.isAisle), isTrue);
      final transfer = layout.plan(['B-1-20'], fromAddress: 'A-1-20');
      expect(transfer.path.first, layout.access('A-1-20'));
      expect(transfer.path.last, layout.access('B-1-20'));
      expect(transfer.path.every(layout.isAisle), isTrue);

      final withoutSlot = WarehouseLayout(
        _warehouseCells.where((cell) => cell.address != 'A-1-2').toList(),
      );
      expect(withoutSlot.tiles['A-1-10']!.point, layout.tiles['A-1-10']!.point);
      expect(
        withoutSlot.tiles['A-1-11']!.point.y,
        layout.tiles['A-1-11']!.point.y,
      );
    },
  );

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
      await startTestShift(tester);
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
        expect(find.text(address), findsWidgets);
        await scanCellQr(tester, scanSourceLabel, address);
        await scanProductUnits(
          tester,
          quantity,
          code: product == 'Ремень A-42' ? '00456' : '00123',
        );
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
