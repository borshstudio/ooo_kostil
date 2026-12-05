import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_map.dart';

void main() {
  testWidgets('Long zones display every shelf at desktop width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1140, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    String? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WarehouseMap(
            cells: [
              for (final (zone, occupied) in [('A', 20), ('B', 12)])
                for (var column = 1; column <= 20; column++)
                  WarehouseCell(
                    '$zone-1-$column',
                    zone,
                    1,
                    column,
                    column <= occupied,
                  ),
            ],
            selectedAddress: null,
            matches: const {'A-1-20': 7},
            onSelect: (address) => selected = address,
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('100% · 20 из 20 занято'), findsOneWidget);
    expect(find.text('60% · 12 из 20 занято'), findsOneWidget);
    expect(find.text('7 шт.'), findsOneWidget);
    for (final zone in ['A', 'B']) {
      for (var column = 1; column <= 20; column++) {
        expect(find.text('$zone-1-$column').hitTestable(), findsOneWidget);
      }
    }
    await tester.tap(find.text('B-1-20'));
    expect(selected, 'B-1-20');
  });
}
