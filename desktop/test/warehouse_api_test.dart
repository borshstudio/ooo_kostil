import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_warehouse_desktop/warehouse.dart';
import 'package:smart_warehouse_desktop/warehouse_api.dart';

void main() {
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

  test('Клиент читает ячейку с локального HTTP-стенда', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final api = HttpWarehouseApi(
      Uri.parse('http://127.0.0.1:${server.port}/demo/hs/wms/'),
    );
    addTearDown(() async {
      api.close();
      await server.close(force: true);
    });

    final served = server.first.then((request) async {
      final response = request.response;
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'address': 'A-1-1',
          'items': [
            {
              'productId': 'p1',
              'productName': 'Фильтр воздушный',
              'quantity': 6,
            },
          ],
        }),
      );
      await response.close();
      return (request.method, request.uri.path);
    });

    final contents = await api.cellItems('A-1-1');
    expect(await served, ('GET', '/demo/hs/wms/cells/A-1-1'));
    expect(contents.single.productName, 'Фильтр воздушный');
    expect(contents.single.quantity, 6);
  });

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
