import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_api.dart';

void main() {
  test('Срочное задание передаётся в 1С и читается из ответа', () async {
    final api = HttpWarehouseApi(
      Uri.parse('https://warehouse.example/hs/wms'),
      username: 'operator',
      password: 'fixture-password',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/hs/wms/tasks');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['urgent'], isTrue);
        return http.Response(
          jsonEncode({
            ...body,
            'id': 't1',
            'status': 'OPEN',
            'productName': 'Вода',
            'assignmentId': null,
          }),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(api.close);
    final task = await api.createTask(
      const TaskDraft(
        type: OperationType.putaway,
        productId: 'p1',
        quantity: 3,
        to: 'A-1-2',
        urgent: true,
      ),
    );
    expect(task.urgent, isTrue);
    expect(task.assignmentId, isNull);
  });

  test(
    'Штрихкод передаётся строкой, исполнитель читается из заданий и журнала',
    () async {
      final api = HttpWarehouseApi(
        Uri.parse('https://warehouse.example/hs/wms'),
        username: 'operator',
        password: 'fixture-password',
        client: MockClient((request) async {
          const employee = {
            'employeeId': 'worker-1',
            'employeeLastName': 'Иванов',
            'employeeFirstName': 'Алексей',
          };
          switch (request.url.pathSegments.last) {
            case 'products':
              expect(request.url.queryParameters.containsKey('query'), false);
              final code = request.url.queryParameters['barcode'];
              if (code != '00015') {
                return http.Response('{"code":"UNKNOWN_CODE"}', 404);
              }
              return http.Response(
                '[{"id":"p1","name":"Товар","barcode":"00015","category":"Напитки"}]',
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            case 'tasks':
              expect(request.url.queryParameters, isEmpty);
              final task = {
                'id': 't1',
                'type': 'PICK',
                'status': 'OPEN',
                'productId': 'p1',
                'productName': 'Товар',
                'plannedQty': 5,
                'from': 'A-1-2',
              };
              return http.Response(
                jsonEncode([
                  {...task, ...employee, 'startedAt': '2026-12-04T16:57:35Z'},
                  {...task, 'id': 't2'},
                ]),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            case 'operations':
              return http.Response(
                jsonEncode([
                  {
                    'id': 'o1',
                    'taskId': 't1',
                    'type': 'PICK',
                    'productId': 'p1',
                    'productName': 'Товар',
                    'actualQty': 3,
                    'completedAt': '2026-12-04T17:00:00Z',
                    ...employee,
                  },
                ]),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
          }
          fail('Непредвиденный запрос ${request.url}');
        }),
      );
      addTearDown(api.close);

      final product = await api.productByBarcode(' 00015 ');
      expect(product?.barcode, '00015');
      expect(product?.category, 'Напитки');
      expect(await api.productByBarcode('15'), isNull);
      final tasks = await api.tasks();
      expect(tasks.first.employee?.label, 'Иванов Алексей');
      expect(tasks.first.statusLabel, 'В работе');
      expect(tasks.first.startedAt, DateTime.utc(2026, 12, 4, 16, 57, 35));
      expect(tasks.last.employee, isNull);
      expect(tasks.last.statusLabel, 'Открыто');
      expect(tasks.last.startedAt, isNull);
      final operation = (await api.operations()).single;
      expect(operation.productId, 'p1');
      expect(operation.employee?.id, 'worker-1');
      expect(operation.taskId, 't1');
    },
  );

  test('Оператор проверяет свежий остаток источника до POST задания', () async {
    final requests = <String>[];
    var available = 4;
    var stockUnavailable = false;
    final api = HttpWarehouseApi(
      Uri.parse('https://warehouse.example/hs/wms'),
      username: 'operator',
      password: 'fixture-password',
      client: MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        if (request.method == 'GET') {
          expect(request.url.queryParameters['productId'], 'p1');
          return stockUnavailable
              ? http.Response('Unavailable', 503)
              : http.Response(
                  jsonEncode([
                    {'address': 'A-1-2', 'quantity': 20},
                    if (available > 0)
                      {'address': 'A-1-1', 'quantity': available},
                  ]),
                  200,
                );
        }
        final response = jsonEncode({
          ...jsonDecode(request.body) as Map<String, dynamic>,
          'id': 't1',
          'status': 'OPEN',
          'productName': 'Фильтр',
          'actualQty': null,
        });
        return http.Response.bytes(utf8.encode(response), 201);
      }),
    );
    addTearDown(api.close);

    const pick = TaskDraft(
      type: OperationType.pick,
      productId: 'p1',
      quantity: 5,
      from: 'A-1-1',
    );
    const move = TaskDraft(
      type: OperationType.move,
      productId: 'p1',
      quantity: 5,
      from: 'A-1-1',
      to: 'A-1-2',
    );
    Matcher errorCode(String code) => throwsA(
      isA<WarehouseApiException>().having((error) => error.code, 'code', code),
    );

    await expectLater(
      createCheckedOperatorTask(api, pick),
      errorCode('SOURCE_INSUFFICIENT_STOCK'),
    );
    available = 0;
    await expectLater(
      createCheckedOperatorTask(api, move),
      errorCode('SOURCE_NO_STOCK'),
    );
    stockUnavailable = true;
    await expectLater(
      createCheckedOperatorTask(api, pick),
      errorCode('SOURCE_STOCK_UNAVAILABLE'),
    );
    expect(requests, List.filled(3, 'GET /hs/wms/stock'));

    stockUnavailable = false;
    available = 5;
    final task = await createCheckedOperatorTask(api, move);
    expect(task.plannedQuantity, 5);
    expect(requests.skip(3), ['GET /hs/wms/stock', 'POST /hs/wms/tasks']);

    await createCheckedOperatorTask(
      api,
      const TaskDraft(
        type: OperationType.putaway,
        productId: 'p1',
        quantity: 8,
        to: 'A-1-2',
      ),
    );
    expect(requests.skip(5), ['POST /hs/wms/tasks']);
  });

  test(
    'Чтение различает сбой TLS, потерю сети, тайм-аут, HTML и неожиданный JSON',
    () async {
      final client = MockClient(
        (request) async => switch (request.url.queryParameters['query']) {
          'tls' => throw const HandshakeException('fixture'),
          'network' => throw const SocketException('fixture'),
          'timeout' => throw TimeoutException('fixture'),
          'unavailable' => http.Response('<html>Forbidden</html>', 403),
          'route' => http.Response('<html>Not Found</html>', 404),
          'redirect' => http.Response('', 302, headers: {'location': '/other'}),
          'invalid-json' => http.Response('<html>Tunnel</html>', 200),
          _ => http.Response('{"cells":[]}', 200),
        },
      );
      final api = HttpWarehouseApi(
        Uri.parse('https://warehouse.example/hs/wms'),
        username: 'operator',
        password: 'fixture-password',
        client: client,
      );
      addTearDown(api.close);

      final errorCodes = {
        'tls': 'TLS_FAILURE',
        'network': 'CONNECTION_FAILURE',
        'timeout': 'TIMEOUT',
        'unavailable': 'FORBIDDEN',
        'route': 'ROUTE_NOT_FOUND',
        'redirect': 'REDIRECT',
        'invalid-json': 'INVALID_RESPONSE',
        'invalid-shape': 'INVALID_RESPONSE',
      };
      for (final entry in errorCodes.entries) {
        await expectLater(
          api.products(entry.key),
          throwsA(
            isA<WarehouseApiException>().having(
              (error) => error.code,
              'code',
              entry.value,
            ),
          ),
        );
      }

      await expectLater(
        api.createTask(
          const TaskDraft(
            type: OperationType.putaway,
            productId: 'p1',
            quantity: 5,
            to: 'A-1-1',
          ),
        ),
        throwsA(isA<TaskSubmissionUncertain>()),
      );
    },
  );

  test('Адрес стенда разрешает HTTPS и HTTP только у loopback', () {
    final parse = HttpWarehouseApi.parseBaseUrl;
    expect(parse('https://warehouse.example/demo/hs/wms/'), isNotNull);
    expect(parse('http://127.0.0.1:8080/demo/hs/wms'), isNotNull);
    expect(parse('http://[::1]:8080/demo/hs/wms'), isNotNull);
    expect(parse('http://warehouse.example/demo/hs/wms'), isNull);
    expect(parse('https://warehouse.example/'), isNull);
    expect(parse('https://test:secret@warehouse.example/hs/wms'), isNull);
  });

  test(
    'HTML-ответ 401 от веб-сервера обрабатывается как ошибка входа',
    () async {
      final api = HttpWarehouseApi(
        Uri.parse('https://warehouse.example/hs/wms'),
        username: 'operator',
        password: 'fixture-password',
        client: MockClient(
          (_) async => http.Response('<html>Unauthorized</html>', 401),
        ),
      );
      addTearDown(api.close);
      await expectLater(
        api.cells(),
        throwsA(
          isA<WarehouseApiException>().having(
            (error) => error.code,
            'code',
            'UNAUTHORIZED',
          ),
        ),
      );
    },
  );

  test(
    'Неопределённый ответ POST не приводит к автоматической отправке дубля',
    () async {
      var attempts = 0;
      final api = HttpWarehouseApi(
        Uri.parse('https://warehouse.example/hs/wms'),
        username: 'operator',
        password: 'fixture-password',
        client: MockClient((request) async {
          expect(request.method, 'POST');
          attempts++;
          return http.Response('<html>Bad gateway</html>', 502);
        }),
      );
      addTearDown(api.close);
      await expectLater(
        api.createTask(
          const TaskDraft(
            type: OperationType.putaway,
            productId: 'p1',
            quantity: 5,
            to: 'A-1-1',
          ),
        ),
        throwsA(isA<TaskSubmissionUncertain>()),
      );
      expect(attempts, 1);
    },
  );

  test('Список и карточка задания используют поля общего контракта', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/demo/hs/wms/tasks');
      expect(request.method, 'GET');
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            {
              'id': 't1',
              'type': 'MOVE',
              'status': 'DONE',
              'productId': 'p1',
              'productName': 'Фильтр',
              'plannedQty': 4,
              'actualQty': 3,
              'from': 'A-1-1',
              'to': 'A-1-2',
            },
          ]),
        ),
        200,
      );
    });
    final api = HttpWarehouseApi(
      Uri.parse('https://warehouse.example/demo/hs/wms/'),
      username: 'operator',
      password: 'fixture-password',
      client: client,
    );
    addTearDown(api.close);

    final task = (await api.tasks()).single;
    expect(task.isDone, isTrue);
    expect(task.type, OperationType.move);
    expect(task.productName, 'Фильтр');
    expect((task.plannedQuantity, task.actualQuantity), (4, 3));
    expect((task.from, task.to), ('A-1-1', 'A-1-2'));
  });

  test(
    'HTTP-стенд проверяет Basic Auth, чтение ячейки и выдачу задания',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final url = Uri.parse('http://127.0.0.1:${server.port}/demo/hs/wms/');
      final api = HttpWarehouseApi(
        url,
        username: 'operator',
        password: 'fixture-password',
      );
      final denied = HttpWarehouseApi(
        url,
        username: 'operator',
        password: 'wrong-password',
      );
      addTearDown(() async {
        api.close();
        denied.close();
        await server.close(force: true);
      });

      final expectedHeader =
          'Basic ${base64Encode(utf8.encode('operator:fixture-password'))}';
      final issued = <Json>[];
      server.listen((request) async {
        final response = request.response;
        if (request.headers.value(HttpHeaders.authorizationHeader) !=
            expectedHeader) {
          response
            ..statusCode = 401
            ..headers.contentType = ContentType.html
            ..write('<html>Unauthorized</html>');
          await response.close();
          return;
        }

        final (status, data) = switch ((request.method, request.uri.path)) {
          ('GET', '/demo/hs/wms/cells/A-1-1') => (
            200,
            {
              'address': 'A-1-1',
              'items': [
                {
                  'productId': 'p1',
                  'productName': 'Фильтр воздушный',
                  'quantity': 6,
                },
              ],
            },
          ),
          ('GET', '/demo/hs/wms/tasks') => (200, issued),
          ('POST', '/demo/hs/wms/tasks') => (
            201,
            {
              ...(jsonDecode(await utf8.decoder.bind(request).join()) as Json),
              'id': 'issued-1',
              'status': 'OPEN',
              'productName': 'Фильтр воздушный',
              'actualQty': null,
            },
          ),
          _ => (404, {'code': 'NOT_FOUND', 'message': 'Неизвестный маршрут'}),
        };
        if (status == 201) issued.add(data as Json);
        response
          ..statusCode = status
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(data));
        await response.close();
      });

      await expectLater(
        denied.cellItems('A-1-1'),
        throwsA(isA<WarehouseApiException>()),
      );
      final contents = await api.cellItems('A-1-1');
      expect(contents.single.productName, 'Фильтр воздушный');
      expect(contents.single.quantity, 6);
      final created = await api.createTask(
        const TaskDraft(
          type: OperationType.putaway,
          productId: 'p1',
          quantity: 5,
          to: 'A-1-1',
        ),
      );
      final listed = (await api.tasks()).single;
      expect(listed.id, created.id);
      expect(listed.isOpen, isTrue);
      expect(
        (listed.plannedQuantity, listed.from, listed.to),
        (5, null, 'A-1-1'),
      );
    },
  );

  test(
    'Клиент сохраняет префикс 1С, кодирует запрос и читает русский JSON',
    () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/demo/hs/wms/products');
        expect(request.url.queryParameters, {'query': 'фильтр & масло'});
        return http.Response.bytes(
          utf8.encode('[{"id":"p1","name":"Фильтр"}]'),
          200,
        );
      });
      final api = HttpWarehouseApi(
        Uri.parse('https://warehouse.example/demo/hs/wms/'),
        username: 'operator',
        password: 'fixture-password',
        client: client,
      );
      addTearDown(api.close);

      final products = await api.products('фильтр & масло');
      expect(products.single.name, 'Фильтр');
    },
  );

  test(
    'Создание задания передаёт неиспользуемый адрес как null и читает код ошибки',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/hs/wms/tasks');
        expect(jsonDecode(request.body), {
          'type': 'PICK',
          'productId': 'p1',
          'plannedQty': 3,
          'from': 'A-1-1',
          'to': null,
        });
        return http.Response.bytes(
          utf8.encode('{"code":"INVALID_ADDRESS","message":"Неверный адрес"}'),
          400,
        );
      });
      final api = HttpWarehouseApi(
        Uri.parse('https://warehouse.example/hs/wms'),
        username: 'operator',
        password: 'fixture-password',
        client: client,
      );
      addTearDown(api.close);

      await expectLater(
        api.createTask(
          const TaskDraft(
            type: OperationType.pick,
            productId: 'p1',
            quantity: 3,
            from: 'A-1-1',
          ),
        ),
        throwsA(
          isA<WarehouseApiException>()
              .having((error) => error.code, 'code', 'INVALID_ADDRESS')
              .having((error) => error.message, 'message', 'Неверный адрес'),
        ),
      );
    },
  );
}
