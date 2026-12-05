import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/main.dart';
import 'package:smart_warehouse_desktop/warehouse_simulation.dart';

void main() {
  test('Same events produce reproducible win, tie and loss', () {
    const expectedVisits = [(4, 3), (3, 3), (4, 5)];
    for (final (index, scenario) in SimulationScenario.values.take(3).indexed) {
      final seed = scenario.cells;
      final runs = [
        for (final strategy in PlacementStrategy.values)
          WarehouseSimulation(strategy, seed),
      ];
      for (final event in scenario.events(5)) {
        for (final run in runs) {
          run.advance(event);
        }
      }
      expect((runs.first.visits, runs[1].visits), expectedVisits[index]);
      expect(runs.map((run) => run.completed), [3, 3, 3]);
      expect(seed.fold(0, (total, cell) => total + cell.quantity), 20);
      for (final run in runs) {
        expect(
          run.cells.where((cell) => cell.product == SimulationProduct.keyboard),
          isEmpty,
        );
      }
    }
  });

  test('Insufficient capacity and stock leave the state intact', () {
    final seed = SimulationScenario.consolidation.cells;
    final run = WarehouseSimulation(PlacementStrategy.sameProductFirst, seed);
    run.advance(const SimulationEvent.putaway(SimulationProduct.keyboard, 20));
    expect(run.lastStep!.shortage, 3);
    expect(run.cells, seed);
    run.advance(const SimulationEvent.pick(SimulationProduct.keyboard, 8));
    expect(run.lastStep!.shortage, 5);
    expect(run.cells, seed);
    expect(run.visits, 0);
    expect(run.completed, 0);
  });

  test('Same shipment changes plan when order frequency changes', () {
    for (final singleUnits in [false, true]) {
      final events = SimulationScenario.height.events(
        12,
        singleUnits: singleUnits,
      );
      final demand = [
        for (final event in events.skip(1))
          (quantity: event.quantity, address: null),
      ];
      for (final strategy in PlacementStrategy.values) {
        final run = WarehouseSimulation(
          strategy,
          SimulationScenario.height.cells,
        );
        run.advance(events.first, orders: demand);
        final projected = run.lastAdvice;
        for (final event in events.skip(1)) {
          run.advance(event);
        }
        expect(run.completed, events.length);
        if (strategy == PlacementStrategy.smart) {
          expect(run.highVisits, projected!.highVisits);
          expect(run.visits, projected.visits);
          expect(projected.moves.length, singleUnits ? 2 : 1);
          expect(run.highVisits, singleUnits ? 4 : 2);
        } else {
          expect(run.highVisits, singleUnits ? 13 : 2);
        }
      }
    }
  });

  test(
    'Equipment restriction blocks inaccessible stock for every strategy',
    () {
      for (final strategy in PlacementStrategy.values) {
        final run = WarehouseSimulation(
          strategy,
          SimulationScenario.height.cells,
        );
        run.advance(
          const SimulationEvent.putaway(SimulationProduct.keyboard, 12),
          equipment: false,
        );
        expect(run.lastStep!.shortage, 3);
        expect(run.visits, 0);
      }
    },
  );

  testWidgets('Replay is available without signing into 1C', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const WarehouseApp(api: null));
    await tester.tap(find.text('Виртуальный склад'));
    await tester.pumpAndSettle();
    for (var index = 0; index < 3; index++) {
      await tester.tap(find.text('Следующее событие'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Смена завершена'), findsOneWidget);
    expect(find.text('Посещения · 4'), findsOneWidget);
    expect(find.text('Посещения · 3'), findsNWidgets(2));

    await tester.tap(find.text('С начала'));
    await tester.pumpAndSettle();
    expect(find.text('Посещения · 0'), findsNWidgets(3));
    expect(find.text('Начальные остатки'), findsNWidgets(3));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Подключение к 1С'), findsOneWidget);
  });
}
