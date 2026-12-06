import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sklad_mobile/main.dart';
import 'package:sklad_mobile/warehouse_api.dart';

import 'cell_scan_test_helper.dart';
import 'shift_test_helper.dart';

Future<void> openQuickScanner(WidgetTester tester) async {
  await tapWorkspaceIcon(tester, 'Быстрые действия');
  await tapWorkspaceIcon(tester, 'Отсканировать товар');
}

Future<void> scan(WidgetTester tester, String code) async {
  final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
  final capture = BarcodeCapture(
    barcodes: [Barcode(rawValue: code, format: BarcodeFormat.ean13)],
  );
  scanner.onDetect!(capture);
  scanner.onDetect!(capture);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a quick scan suggests a new placement without accepting it', (
    tester,
  ) async {
    await tester.pumpWidget(const WarehouseApp());
    await tapText(tester, 'Открыть деморежим');
    await startTestShift(tester);
    await withTestCamera(tester, () async {
      await openQuickScanner(tester);
      await scan(tester, '00456');
      expect(
        find.text('Для этого товара нет новых заданий на размещение.'),
        findsOneWidget,
      );
      expect(find.text('Приступить'), findsNothing);
      await tapText(tester, 'Сканировать другой товар');
      await scan(tester, '00123');
      expect(find.text('10 шт. · Ячейка A-1-1'), findsOneWidget);
      expect(find.text('Приступить'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Новые заказы'), findsOneWidget);
      expect(find.text('Размещение · №1'), findsOneWidget);

      await openQuickScanner(tester);
      await scan(tester, '00123');
      await tapText(tester, 'Приступить');
      expect(find.text('Детали заказа'), findsOneWidget);
      expect(find.text('Статус'), findsOneWidget);
      expect(find.text('В работе'), findsOneWidget);
      expect(find.text('Отсканировано 1 из 10'), findsOneWidget);
      expect(find.text(scanDestinationLabel), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Активные заказы'), findsOneWidget);
      expect(find.text('Размещение · №1'), findsOneWidget);
    });
  });

  testWidgets(
    'the quick scanner lets the worker choose among current matching placements',
    (tester) async {
      var changed = false;
      var assigned = false;
      final mutations = <String>[];
      final lookups = <String>[];
      Map<String, Object?> task(
        String id,
        String product,
        String address, {
        String type = 'PUTAWAY',
      }) => {
        'id': id,
        'type': type,
        'status': 'OPEN',
        'productId': product,
        'productName': product == 'p1' ? 'Плёнка' : 'Коробка',
        'plannedQty': 1,
        'from': type == 'MOVE' ? 'B-1-1' : null,
        'to': address,
        'employeeId': id == '3' && assigned ? 'worker-1' : null,
      };
      final warehouse = WarehouseApi(
        Uri.parse('https://warehouse.test/hs/wms/'),
        username: 'worker',
        password: 'test',
        client: MockClient((request) async {
          http.Response response(Object json, [int status = 200]) =>
              http.Response.bytes(utf8.encode(jsonEncode(json)), status);
          final path = request.url.path;
          if (path == '/hs/wms/tasks') {
            return response([
              task('1', 'p1', 'A-1-1'),
              task('2', 'p2', changed ? 'A-1-3' : 'A-1-2'),
              task('3', 'p2', 'A-1-4'),
              task('4', 'p2', 'B-1-2', type: 'MOVE'),
            ]);
          }
          if (path == '/hs/wms/products') {
            expectSync(request.method, 'GET');
            final barcode = request.url.queryParameters['barcode'];
            expectSync(barcode, '2000000000022');
            lookups.add(barcode!);
            return response([
              {'id': 'p2', 'name': 'Коробка', 'barcode': barcode},
            ]);
          }
          mutations.add(path);
          expectSync(request.method, 'POST');
          expectSync(path, '/hs/wms/tasks/3/start');
          expectSync(jsonDecode(request.body), isEmpty);
          assigned = true;
          return response(task('3', 'p2', 'A-1-4'));
        }),
      );
      await tester.pumpWidget(
        MaterialApp(home: Workbench(warehouse: warehouse, demo: false)),
      );
      await tester.pumpAndSettle();
      await startTestShift(tester);
      await withTestCamera(tester, () async {
        await openQuickScanner(tester);
        await scan(tester, '2000000000022');
        expect(find.text('Приступить'), findsNWidgets(2));
        expect(find.text('Размещение · №2'), findsOneWidget);
        expect(find.text('Размещение · №3'), findsOneWidget);
        expect(find.text('Перемещение · №4'), findsNothing);
        expect(mutations, isEmpty);

        changed = true;
        await tester.tap(find.text('Приступить').first);
        await tester.pumpAndSettle();
        expect(
          find.text('Задание изменилось или уже недоступно.'),
          findsOneWidget,
        );
        expect(find.text('Детали заказа'), findsNothing);

        await tapText(tester, 'Приступить');
        expect(find.text('Заказ №3'), findsNothing);
        expect(find.text('Номер задания'), findsNothing);
        expect(find.text('Операция'), findsOneWidget);
        expect(find.text('Размещение'), findsOneWidget);
        expect(find.text('Товар'), findsOneWidget);
        expect(find.text('Коробка'), findsOneWidget);
        expect(find.text('Отсканировано 1 из 1'), findsOneWidget);
        expect(find.text(scanDestinationLabel), findsOneWidget);
        expect(lookups, ['2000000000022', '2000000000022']);
        expect(mutations, ['/hs/wms/tasks/3/start']);
      });
    },
  );
}
