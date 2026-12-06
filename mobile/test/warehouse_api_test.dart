import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sklad_mobile/warehouse.dart';
import 'package:sklad_mobile/warehouse_api.dart';

void main() {
  const base = 'https://warehouse.test/demo/hs/wms';

  test('accepts a published HTTPS service and loopback HTTP', () {
    expect(parseBaseUrl('$base/'), Uri.parse(base));
    expect(parseBaseUrl('http://127.0.0.1:8080/demo/hs/wms'), isNotNull);
    expect(parseBaseUrl('http://[::1]:8080/demo/hs/wms'), isNotNull);
    expect(parseBaseUrl('http://warehouse.test/demo/hs/wms'), isNull);
    expect(parseBaseUrl('https://warehouse.test/demo'), isNull);
    expect(parseBaseUrl('$base/cells'), isNull);
    expect(parseBaseUrl('$base?status=OPEN'), isNull);
  });

  test(
    'authenticates, keeps the publication path and preserves the code',
    () async {
      final api = WarehouseApi(
        Uri.parse('$base/'),
        username: 'Кладовщик',
        password: 'test:пароль',
        client: MockClient((request) async {
          expect(
            request.headers['authorization'],
            'Basic ${base64Encode(utf8.encode('Кладовщик:test:пароль'))}',
          );
          expect(request.followRedirects, isFalse);
          if (request.method == 'GET') {
            expect(request.url, Uri.parse('$base/tasks?status=OPEN'));
            return http.Response('[]', 200);
          }
          expect(request.url, Uri.parse('$base/tasks/t-42/scan'));
          expect(
            request.headers['content-type'],
            'application/json; charset=utf-8',
          );
          expect(jsonDecode(request.body), {'code': '00123'});
          return http.Response.bytes(
            utf8.encode('{"productId":"p1","productName":"Подшипник"}'),
            200,
          );
        }),
      );
      addTearDown(api.close);
      expect(await api.openTasks(), isEmpty);
      expect(await api.scan('t-42', '00123'), (id: 'p1', name: 'Подшипник'));
    },
  );

  test(
    'looks up the exact barcode and starts a task with the assigned employee',
    () async {
      final api = WarehouseApi(
        Uri.parse(base),
        username: 'worker',
        password: 'test',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/products')) {
            expect(request.method, 'GET');
            expect(request.url.queryParameters, {'barcode': '00123'});
            return http.Response(
              '[{"id":"p1","name":"Bearing","barcode":"00123"}]',
              200,
            );
          }
          expect(request.method, 'POST');
          expect(request.url, Uri.parse('$base/tasks/t1/start'));
          expect(jsonDecode(request.body), isEmpty);
          return http.Response(
            jsonEncode({
              'id': 't1',
              'status': 'OPEN',
              'type': 'MOVE',
              'productId': 'p1',
              'productName': 'Bearing',
              'plannedQty': 1,
              'urgent': true,
              'from': 'A-1-1',
              'to': 'A-1-2',
              'employeeId': 'worker-1',
              'employeeFirstName': 'Ivan',
              'employeeLastName': 'Petrov',
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      expect(await api.productByBarcode(' 00123 '), (
        id: 'p1',
        name: 'Bearing',
      ));
      final task = await api.start('t1');
      expect(task.assigned, isTrue);
      expect(task.urgent, isTrue);
      expect(task.employeeId, 'worker-1');
      expect(task.employeeFirstName, 'Ivan');
      expect(task.employeeLastName, 'Petrov');
    },
  );

  test(
    'a legacy catalog response cannot be mistaken for a barcode match',
    () async {
      final api = WarehouseApi(
        Uri.parse(base),
        username: 'worker',
        password: 'test',
        client: MockClient(
          (_) async => http.Response('[{"id":"p1","name":"Bearing"}]', 200),
        ),
      );
      addTearDown(api.close);
      await expectLater(
        api.productByBarcode('00123'),
        throwsA(
          isA<WarehouseError>().having(
            (error) => error.code,
            'code',
            'INVALID_BARCODE_RESPONSE',
          ),
        ),
      );
    },
  );

  test('loads completed tasks with the DONE filter and the confirmed quantity', () async {
    final api = WarehouseApi(
      Uri.parse(base),
      username: 'worker',
      password: 'test',
      client: MockClient((request) async {
        expect(request.url, Uri.parse('$base/tasks?status=DONE'));
        return http.Response(
          '[{"id":"done-1","type":"PICK","status":"DONE","productId":"p1",'
          '"productName":"Sample","plannedQty":4,"actualQty":3,"from":"A-1-2",'
          '"to":null}]',
          200,
        );
      }),
    );
    addTearDown(api.close);
    final task = (await api.completedTasks()).single;
    expect(task.done, isTrue);
    expect(task.urgent, isFalse);
    expect(task.actualQty, 3);
  });

  test(
    'reports authentication, role, redirect and invalid publication responses',
    () async {
      for (final (status, body, code) in [
        (401, '<html>Unauthorized</html>', 'HTTP_401'),
        (403, '{"code":"FORBIDDEN"}', 'FORBIDDEN'),
        (404, '<html>Not found</html>', 'HTTP_404'),
        (302, '<html>Redirect</html>', 'HTTP_302'),
        (200, '{"tasks":[]}', 'INVALID_RESPONSE'),
      ]) {
        final api = WarehouseApi(
          Uri.parse(base),
          username: 'worker',
          password: 'test',
          client: MockClient((_) async => http.Response(body, status)),
        );
        addTearDown(api.close);
        await expectLater(
          api.openTasks(),
          throwsA(isA<WarehouseError>().having((e) => e.code, 'code', code)),
        );
      }
    },
  );
}
