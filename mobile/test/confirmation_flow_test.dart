import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sklad_mobile/main.dart';
import 'package:sklad_mobile/warehouse_api.dart';

import 'cell_scan_test_helper.dart';
import 'shift_test_helper.dart';

const openTask = {
  'id': 't1',
  'type': 'PUTAWAY',
  'status': 'OPEN',
  'productId': 'p1',
  'productName': 'Товар 1',
  'plannedQty': 3,
  'actualQty': null,
  'from': null,
  'to': 'A-1-2',
  'employeeId': 'worker-1',
};

http.Response jsonResponse(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

Future<void> showTasks(
  WidgetTester tester,
  Future<http.Response> Function(http.Request) respond,
) async {
  final api = WarehouseApi(
    Uri.parse('https://warehouse.test/demo/hs/wms/'),
    username: 'worker',
    password: 'test',
    client: MockClient((request) {
      if (request.url.path.endsWith('/products')) {
        expectSync(request.url.queryParameters, {'barcode': '00123'});
        return Future.value(
          jsonResponse([
            {'id': 'p1', 'name': 'Товар 1', 'barcode': '00123'},
          ]),
        );
      }
      return respond(request);
    }),
  );
  await tester.pumpWidget(
    MaterialApp(home: Workbench(warehouse: api, demo: false)),
  );
  await tester.pumpAndSettle();
  await startTestShift(tester);
  await tapWorkspaceIcon(tester, 'Активные');
}

Future<void> tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
  final accept = find.text('Принять заказ');
  if (label == 'Размещение · №t1' && accept.evaluate().isNotEmpty) {
    await tester.tap(accept);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'a task assigned by 1C is active and a competing claim blocks scans',
    (tester) async {
      final free = {...openTask, 'id': 'free', 'employeeId': null};
      final requests = <String>[];
      var taken = false;
      await showTasks(tester, (request) async {
        if (request.method == 'POST') {
          requests.add(request.url.pathSegments.last);
          expectSync(request.url.path, endsWith('/tasks/free/start'));
          taken = true;
          return jsonResponse({'code': 'TASK_NOT_FOUND'}, 404);
        }
        return jsonResponse([openTask, if (!taken) free]);
      });
      expect(find.text('Размещение · №t1'), findsOneWidget);
      expect(find.text('Размещение · №free'), findsNothing);
      await tapWorkspaceIcon(tester, 'Новые');
      expect(find.text('Размещение · №t1'), findsNothing);
      await tap(tester, 'Размещение · №free');
      await tap(tester, 'Принять заказ');
      expect(
        find.textContaining('Его мог взять другой кладовщик'),
        findsOneWidget,
      );
      expect(find.text('Сканировать товар'), findsNothing);
      await tap(tester, 'К заданиям');
      expect(find.text('Размещение · №free'), findsNothing);
      expect(requests, ['start']);
    },
  );

  testWidgets(
    'an already completed confirmation reads and displays the actual result',
    (tester) async {
      var confirmations = 0;
      var statusReads = 0;
      await showTasks(tester, (request) async {
        if (request.method == 'POST') {
          expectSync(request.url.path, endsWith('/tasks/t1/confirm'));
          confirmations++;
          return jsonResponse({'code': 'TASK_ALREADY_COMPLETED'}, 409);
        }
        if (request.url.queryParameters['status'] == 'OPEN') {
          return jsonResponse(confirmations == 0 ? [openTask] : []);
        }
        expectSync(request.url.hasQuery, isFalse);
        statusReads++;
        return jsonResponse([
          {...openTask, 'status': 'DONE', 'actualQty': 2},
        ]);
      });

      await tap(tester, 'Размещение · №t1');
      await scanProductUnits(tester, 3);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-2');
      await tap(tester, 'Подтвердить операцию');
      expect(find.text('Задание уже выполнено.'), findsOneWidget);
      expect(find.text('Заказ №t1'), findsOneWidget);
      expect(find.text('Выполнено · 2 шт.'), findsOneWidget);
      await tap(tester, 'К заданиям');
      expect(find.text('Размещение · №t1'), findsNothing);
      expect(confirmations, 1);
      expect(statusReads, 1);
    },
  );

  testWidgets(
    'key conflict stays locked until a fresh task is read and checked',
    (tester) async {
      final requests = <http.Request>[];
      var statusReads = 0;
      final updatedTask = {...openTask, 'plannedQty': 4, 'to': 'A-1-3'};
      await showTasks(tester, (request) async {
        if (request.method == 'POST') {
          requests.add(request);
          if (requests.length == 1) {
            return jsonResponse({'code': 'KEY_REUSED'}, 409);
          }
          return jsonResponse({
            ...updatedTask,
            'status': 'DONE',
            'actualQty': 4,
          });
        }
        if (request.url.queryParameters['status'] == 'OPEN') {
          return jsonResponse(requests.length < 2 ? [openTask] : []);
        }
        statusReads++;
        if (statusReads == 1) throw http.ClientException('Offline');
        return jsonResponse([updatedTask]);
      });

      await tap(tester, 'Размещение · №t1');
      await scanProductUnits(tester, 3);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-2');
      await tap(tester, 'Подтвердить операцию');
      expect(find.textContaining('Сервер обнаружил конфликт'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, 'Размещение · №t1');
      await tap(tester, 'Проверить состояние');

      expect(requests, hasLength(1));
      expect(statusReads, 2);
      expect(find.text('A-1-3'), findsWidgets);
      expect(find.text('4 шт.'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Подтвердить операцию'),
            )
            .onPressed,
        isNull,
      );
      expect(find.text(scanDestinationLabel), findsNothing);
      await scanProductUnits(tester, 4);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-2');
      expect(find.textContaining('Нужна ячейка A-1-3'), findsOneWidget);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-3');
      await tap(tester, 'Подтвердить операцию');
      expect(find.text('Выполнено · 4 шт.'), findsOneWidget);
      expect(requests, hasLength(2));
      expect(
        requests[0].headers['idempotency-key'],
        isNot(requests[1].headers['idempotency-key']),
      );
      expect(jsonDecode(requests[1].body), {
        'actualQty': 4,
        'from': null,
        'to': 'A-1-3',
      });
    },
  );

  testWidgets(
    'confirmation requires the full scanned quantity and removes unavailable tasks',
    (tester) async {
      var confirmations = 0;
      await showTasks(tester, (request) async {
        if (request.method == 'POST') {
          confirmations++;
          return jsonResponse({'code': 'TASK_NOT_FOUND'}, 404);
        }
        return jsonResponse(confirmations == 0 ? [openTask] : []);
      });
      await tap(tester, 'Размещение · №t1');
      await scanProductUnits(tester, 1, repeatFrame: true);
      expect(find.text('Отсканировано 1 из 3'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text(scanDestinationLabel), findsNothing);
      expect(confirmations, 0);
      await scanProductUnits(tester, 2);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-2');
      await tap(tester, 'Подтвердить операцию');
      expect(find.textContaining('Задание больше недоступно.'), findsOneWidget);
      await tap(tester, 'К заданиям');
      expect(find.text('Размещение · №t1'), findsNothing);
      expect(confirmations, 1);
    },
  );
}
