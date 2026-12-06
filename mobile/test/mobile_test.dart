import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sklad_mobile/cell_address.dart';
import 'package:sklad_mobile/demo_warehouse.dart';
import 'package:sklad_mobile/main.dart';
import 'package:sklad_mobile/task_list.dart';
import 'package:sklad_mobile/voice_panel.dart';
import 'package:sklad_mobile/warehouse_api.dart';
import 'package:sklad_mobile/warehouse_scene.dart';

import 'cell_scan_test_helper.dart';
import 'shift_test_helper.dart';

void main() {
  testWidgets('navigation, quick actions and profile enforce the shift', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const WarehouseApp());
    await tap(find.text('Открыть деморежим'));
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      bar.destinations.cast<NavigationDestination>().map((item) => item.label),
      ['Активные', 'Новые', '', 'Карта', 'Профиль'],
    );
    expect(bar.labelBehavior, NavigationDestinationLabelBehavior.alwaysShow);
    await tap(find.text('Размещение · №1'));
    expect(find.text('Детали заказа'), findsNothing);
    expect(find.text('Начать смену'), findsOneWidget);

    const channel = MethodChannel('sklad_mobile/operator');
    final dialCalls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      dialCalls.add(call);
      return null;
    });
    await tapWorkspaceIcon(tester, 'Связь с оператором');
    expect(dialCalls.single.method, 'dial');
    expect(dialCalls.single.arguments, '+73222285267');

    await startTestShift(tester);
    await tapWorkspaceIcon(tester, 'Активные');

    Future<void> checkScreen(
      String title, {
      required bool hasNavigation,
    }) async {
      expect(find.text(title), findsOneWidget);
      expect(
        find.byType(NavigationBar),
        hasNavigation ? findsOneWidget : findsNothing,
      );
      await tap(find.byType(BackButton));
      expect(find.text('Активные заказы'), findsOneWidget);
      expect(find.text('Открыть деморежим'), findsNothing);
    }

    await tapWorkspaceIcon(tester, 'Карта');
    await checkScreen('Карта склада', hasNavigation: true);
    await showTestVoice(tester);
    await checkScreen('Голосовой запрос', hasNavigation: false);

    await tapWorkspaceIcon(tester, 'Карта');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Активные заказы'), findsOneWidget);

    await tapWorkspaceIcon(tester, 'Профиль');
    expect(find.text('demo'), findsOneWidget);
    expect(find.widgetWithText(CircleAvatar, 'D'), findsOneWidget);
    expect(find.text('Статистика склада'), findsOneWidget);
    expect(find.text('Количество заказов'), findsOneWidget);
    expect(find.text('Обработано единиц товара'), findsOneWidget);
    expect(find.text('Выполненные заказы'), findsOneWidget);
    expect(find.text('Выйти из аккаунта'), findsOneWidget);
    await withTestCamera(tester, () async {
      await tapWorkspaceIcon(tester, 'Быстрые действия');
      await tapWorkspaceIcon(tester, 'Отсканировать товар');
      expect(
        find.widgetWithText(AppBar, 'Отсканировать товар'),
        findsOneWidget,
      );
      await tap(find.byType(BackButton));
    });
    await tapWorkspaceIcon(tester, 'Быстрые действия');
    await tap(find.text('Закончить смену'));
    expect(find.text('Точно хотите закончить смену?'), findsOneWidget);
    await tap(find.text('Отмена'));
    expect(find.text('Закончить смену'), findsOneWidget);
    await tap(find.text('Закончить смену'));
    await tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Закончить смену'),
      ),
    );
    expect(find.text('Начать смену'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Смена не начата'), findsOneWidget);
    await tap(find.text('Выйти из аккаунта'));
    expect(find.text('Открыть деморежим'), findsOneWidget);
  });

  testWidgets('horizontal swipes visit the four tabs and skip quick actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const WarehouseApp());
    await tester.tap(find.text('Открыть деморежим'));
    await tester.pumpAndSettle();

    Future<void> swipe(double dx, String title, int destination) async {
      await tester.drag(find.byType(PageView), Offset(dx, 0));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, title), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        destination,
      );
      expect(find.text('Начать смену'), findsNothing);
    }

    await swipe(300, 'Активные заказы', 0);
    await swipe(-300, 'Новые заказы', 1);
    await swipe(-300, 'Карта склада', 3);
    await swipe(-300, 'Профиль', 4);
    await swipe(300, 'Карта склада', 3);
    await swipe(300, 'Новые заказы', 1);
    await tapWorkspaceIcon(tester, 'Быстрые действия');
    expect(find.text('Начать смену'), findsOneWidget);
  });

  testWidgets(
    'a recognized command looks up the cell and requests Russian speech',
    (tester) async {
      const speech = MethodChannel('plugin.csdcorp.com/speech_to_text');
      const synthesis = MethodChannel('flutter_tts');
      final messenger = tester.binding.defaultBinaryMessenger;
      final audioRequests = <MethodCall>[];
      final speechRequests = <String>[];
      messenger.setMockMethodCallHandler(speech, (call) async {
        speechRequests.add(call.method);
        if (call.method == 'locales') return ['ru-RU:Русский'];
        return true;
      });
      messenger.setMockMethodCallHandler(synthesis, (call) async {
        audioRequests.add(call);
        return 1;
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VoicePanel(warehouse: DemoWarehouse(), active: true),
          ),
        ),
      );
      final press = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('hold-to-talk'))),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(speechRequests, contains('listen'));
      expect(speechRequests, isNot(contains('stop')));
      await press.up();
      await tester.pump();
      expect(speechRequests, contains('stop'));
      final result = const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          'textRecognition',
          jsonEncode({
            'alternates': [
              {
                'recognizedWords': 'Остатки в ячейке а два один',
                'confidence': 1.0,
              },
            ],
            'resultType': 2,
          }),
        ),
      );
      await messenger.handlePlatformMessage(speech.name, result, (_) {});
      await tester.pumpAndSettle();
      expect(find.text('Ячейка A-2-1'), findsOneWidget);
      expect(find.text('8 шт.'), findsOneWidget);
      expect(
        audioRequests
            .singleWhere((call) => call.method == 'setLanguage')
            .arguments,
        'ru-RU',
      );
      expect(
        audioRequests.singleWhere((call) => call.method == 'speak').arguments,
        contains('Подшипник 6204, количество: 8'),
      );
      await tester.pump(const Duration(seconds: 10));
    },
  );

  test('normalizes Russian speech and canonical addresses', () {
    for (final phrase in [
      'Остатки в ячейке А-1-1',
      'А один один',
      'а 11',
      'A-1-1',
    ]) {
      expect(recognizeCellAddress(phrase), 'A-1-1', reason: phrase);
    }
    expect(recognizeCellAddress('остатки в ячейке бэ два три'), 'B-2-3');
    expect(recognizeCellAddress('остатки в ячейке В один двадцать'), 'B-1-20');
    expect(recognizeCellAddress('A-12-10'), 'A-12-10');
    expect(recognizeCellAddress('A-0-1'), isNull);
    expect(recognizeCellAddress('покажи остатки'), isNull);
  });

  testWidgets(
    'cell lookup distinguishes invalid input, an empty cell, a missing address and no network',
    (tester) async {
      final visited = <String>[];
      final warehouse = WarehouseApi(
        Uri.parse('https://warehouse.test/demo/hs/wms/'),
        username: 'worker',
        password: 'test',
        client: MockClient((request) async {
          expect(request.url.path, startsWith('/demo/hs/wms/cells/'));
          final address = request.url.pathSegments.last;
          visited.add(address);
          switch (address) {
            case 'B-1-20':
              return http.Response('{"address":"B-1-20","items":[]}', 200);
            case 'A-1-21':
              return http.Response('{"code":"CELL_NOT_FOUND"}', 404);
            default:
              throw http.ClientException('Offline');
          }
        }),
      );
      addTearDown(warehouse.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: VoicePanel(warehouse: warehouse, active: true)),
        ),
      );

      Future<void> lookup(String phrase) async {
        await tester.enterText(find.byType(TextField), phrase);
        await tester.tap(find.byTooltip('Найти ячейку'));
        await tester.pumpAndSettle();
      }

      await lookup('покажи остатки');
      expect(find.textContaining('Адрес не распознан'), findsOneWidget);
      expect(visited, isEmpty);
      await lookup('В один двадцать');
      expect(find.text('Ячейка B-1-20'), findsOneWidget);
      expect(find.text('Ячейка пуста'), findsOneWidget);
      await lookup('А-1-21');
      expect(find.text('Такой ячейки нет на складе.'), findsOneWidget);
      expect(find.text('Ячейка пуста'), findsNothing);
      await lookup('А-1-1');
      expect(
        find.textContaining('Не удалось связаться с сервером 1С'),
        findsOneWidget,
      );
      expect(visited, ['B-1-20', 'A-1-21', 'A-1-1']);
    },
  );

  testWidgets(
    'demo handles all operations, scan errors and alternative stock',
    (tester) async {
      tester.view.physicalSize = const Size(420, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      WarehouseScenePainter scene() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<WarehouseScenePainter>()
          .single;
      bool canConfirm() =>
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Подтвердить операцию'),
              )
              .onPressed !=
          null;

      await tester.pumpWidget(const WarehouseApp());
      await tap('Открыть деморежим');
      await startTestShift(tester);
      expect(find.text('Приоритет: Срочно'), findsOneWidget);
      await tap('Размещение · №1');
      expect(find.text('Новый'), findsOneWidget);
      expect(find.text('Приоритет'), findsOneWidget);
      expect(find.text('Срочно'), findsOneWidget);
      await tap('Принять заказ');
      expect(find.text('В работе'), findsOneWidget);
      expect(find.text('Приоритет'), findsOneWidget);
      expect(find.text('Срочно'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapWorkspaceIcon(tester, 'Активные');
      await tap('Размещение · №1');
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.text('Заказ №1'), findsNothing);
      expect(find.text('Номер задания'), findsNothing);
      expect(find.text('Операция'), findsOneWidget);
      expect(find.text('Подшипник 6204'), findsOneWidget);
      expect(canConfirm(), isFalse);
      await tap('Открыть карту');
      expect(find.text('Выбрать задания'), findsNothing);
      await tap('3D');
      expect(scene().nextAddress, 'A-1-1');
      expect(scene().route.path.first, scene().layout.restArea);
      expect(find.text('По данным 1С ячейка пуста.'), findsNothing);
      await tap('Перейти к размещению');
      expect(find.byType(TextField), findsNothing);
      expect(find.text(scanDestinationLabel), findsNothing);
      await scanProductUnits(tester, 1, repeatFrame: true);
      expect(find.text('Отсканировано 1 из 10'), findsOneWidget);
      expect(find.text(scanDestinationLabel), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap('Размещение · №1');
      expect(find.text('Отсканировано 1 из 10'), findsOneWidget);
      await scanProductUnits(tester, 9);
      await scanCellQr(
        tester,
        scanDestinationLabel,
        'A-1-2',
        checkBarcodeFormat: true,
      );
      expect(find.textContaining('Нужна ячейка A-1-1'), findsOneWidget);
      expect(find.text('Заказ №1'), findsOneWidget);
      expect(canConfirm(), isFalse);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-1');
      expect(find.text('Заказ №1'), findsNothing);
      await tap('Подтвердить операцию');
      expect(find.text('Выполнено · 10 шт.'), findsOneWidget);
      await tap('К заданиям');

      await tapWorkspaceIcon(tester, 'Профиль');
      await tap('Размещение · №1');
      expect(find.text('Срочно'), findsOneWidget);
      expect(find.text('Заказ доступен только для просмотра'), findsOneWidget);
      expect(find.text('Подтвердить операцию'), findsNothing);
      await tap('Закрыть');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapWorkspaceIcon(tester, 'Новые');
      expect(find.text('Приоритет: Обычный'), findsOneWidget);
      await tap('Перемещение · №2');
      await tap('Принять заказ');
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(find.text(scanDestinationLabel), findsNothing);
      expect(find.text('Сканировать товар'), findsNothing);
      await scanCellQr(tester, scanSourceLabel, 'A-1-2');
      expect(find.textContaining('Нужна ячейка A-1-1'), findsOneWidget);
      expect(canConfirm(), isFalse);
      await scanCellQr(tester, scanSourceLabel, 'A-1-1');
      expect(canConfirm(), isFalse);
      await tap('Открыть карту');
      expect(find.text('Выбрать задания'), findsNothing);
      await tap('3D');
      expect(scene().route.startAddress, 'A-1-1');
      expect(scene().route.path.first, scene().layout.access('A-1-1'));
      expect(scene().route.path.last, scene().layout.access('A-1-2'));
      expect(scene().nextAddress, 'A-1-2');
      await tap('Перейти к перемещению');
      expect(find.text('Сверено · A-1-1'), findsOneWidget);
      await scanProductUnits(tester, 4);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-1');
      expect(find.textContaining('Нужна ячейка A-1-2'), findsOneWidget);
      expect(canConfirm(), isFalse);
      await scanCellQr(tester, scanDestinationLabel, 'A-1-2');
      await tap('Подтвердить операцию');
      await tap('К заданиям');

      await tap('Отбор · №3');
      await tap('Принять заказ');
      await tap('Открыть карту');
      expect(find.text('Выбрать задания'), findsNothing);
      await tap('3D');
      expect(scene().nextAddress, 'A-1-2');
      expect(scene().route.path.first, scene().layout.restArea);
      await tap('Перейти к отбору');
      await scanCellQr(tester, scanSourceLabel, 'A-1-2');
      await tap('Тестовые коды');
      await tap('Неизвестный');
      expect(find.textContaining('не найдена'), findsOneWidget);
      await tap('Другой товар');
      expect(find.textContaining('другой товар:'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Подтвердить операцию'),
            )
            .onPressed,
        isNull,
      );
      await tap('Верный');
      await tap('Другой товар');
      expect(find.text('Отсканировано 1 из 3'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Подтвердить операцию'),
            )
            .onPressed,
        isNull,
      );
      await tap('Верный');
      await tap('Верный');
      await tap('Подтвердить операцию');
      await tap('К заданиям');

      await tap('Отбор · №4');
      await tap('Принять заказ');
      await scanCellQr(tester, scanSourceLabel, 'A-1-2');
      await scanProductUnits(tester, 2);
      await tap('Подтвердить операцию');
      expect(find.textContaining('Доступно: 1 шт.'), findsOneWidget);
      expect(find.textContaining('Есть 6 шт. в A-1-1'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await showTestVoice(tester);
      final address = find.byType(TextField);
      await tester.enterText(address, 'А-1-1');
      await tester.tap(find.byTooltip('Найти ячейку'));
      await tester.pumpAndSettle();
      expect(find.text('Ячейка A-1-1'), findsOneWidget);
      expect(find.text('Подшипник 6204'), findsOneWidget);
      expect(find.text('6 шт.'), findsOneWidget);
      await tester.enterText(address, 'A-1-2');
      await tester.tap(find.byTooltip('Найти ячейку'));
      await tester.pumpAndSettle();
      expect(find.text('1 шт.'), findsOneWidget);
    },
  );

  testWidgets(
    'urgent orders precede normal orders in 1C order within each group',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final warehouse = WarehouseApi(
        Uri.parse('https://test.local/warehouse/hs/wms/'),
        username: 'worker',
        password: 'test',
        client: MockClient((request) async {
          expect(request.url.queryParameters, {'status': 'OPEN'});
          return http.Response(
            jsonEncode([
              for (final (id, urgent) in [
                ('1', false),
                ('2', true),
                ('3', null),
                ('4', true),
              ])
                {
                  'id': id,
                  'type': 'PUTAWAY',
                  'status': 'OPEN',
                  'productId': 'p1',
                  'productName': 'Bearing',
                  'plannedQty': 1,
                  'to': 'A-1-1',
                  if (urgent != null) 'urgent': urgent,
                },
            ]),
            200,
          );
        }),
      );
      await tester.pumpWidget(
        MaterialApp(home: Workbench(warehouse: warehouse, demo: false)),
      );
      await tester.pumpAndSettle();

      final cards = tester.widgetList<WarehouseTaskCard>(
        find.byType(WarehouseTaskCard),
      );
      expect(cards.map((card) => card.task.id), ['2', '4', '1', '3']);
      expect(find.text('Приоритет: Срочно'), findsNWidgets(2));
      expect(find.text('Приоритет: Обычный'), findsNWidgets(2));
    },
  );

  testWidgets('after a lost confirmation response, retry keeps key and body', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final requests = <http.Request>[];
    var completed = false;
    var started = false;
    const task = {
      'id': 't1',
      'type': 'PICK',
      'status': 'OPEN',
      'productId': 'p1',
      'productName': 'Товар 1',
      'plannedQty': 3,
      'actualQty': null,
      'from': 'A-1-2',
      'to': null,
    };
    final warehouse = WarehouseApi(
      Uri.parse('https://test.local/warehouse/hs/wms/'),
      username: 'worker',
      password: 'test',
      client: MockClient((request) async {
        expectSync(request.url.path, startsWith('/warehouse/hs/wms/'));
        if (request.url.pathSegments.last == 'start') started = true;
        final current = {...task, 'employeeId': started ? 'worker-1' : null};
        final response = switch (request.url.pathSegments.last) {
          'tasks' => completed ? [] : [current],
          'start' => current,
          'scan' => {'productId': 'p1', 'productName': 'Товар 1'},
          'confirm' => {...current, 'status': 'DONE', 'actualQty': 3},
          _ => throw StateError('Unexpected URL'),
        };
        if (request.url.pathSegments.last == 'confirm') {
          requests.add(request);
          completed = true;
          if (requests.length == 1) throw http.ClientException('Lost response');
          if (requests.length == 2) return http.Response('', 401);
        }
        return http.Response.bytes(utf8.encode(jsonEncode(response)), 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(home: Workbench(warehouse: warehouse, demo: true)),
    );
    await tester.pumpAndSettle();
    await startTestShift(tester);
    await tester.tap(find.text('Отбор · №t1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Принять заказ'));
    await tester.pumpAndSettle();
    await scanCellQr(tester, scanSourceLabel, task['from'] as String);
    await scanProductUnits(tester, 3);
    final confirm = find.text('Подтвердить операцию');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Ожидает проверки результата'), findsOneWidget);
    await tester.tap(find.text('Отбор · №t1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Повторить отправку'));
    await tester.pumpAndSettle();
    expect(find.text('1С отклонила логин или пароль.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Повторить отправку'));
    await tester.pumpAndSettle();
    expect(find.text('Выполнено · 3 шт.'), findsOneWidget);
    expect(requests, hasLength(3));
    expect(
      requests.map((request) => request.headers['idempotency-key']).toSet(),
      hasLength(1),
    );
    expect(requests.map((request) => request.body).toSet(), hasLength(1));
    expect(requests.first.headers['idempotency-key'], isNotEmpty);
    expect(
      requests.first.headers['idempotency-key'],
      requests.last.headers['idempotency-key'],
    );
    expect(requests.first.body, requests.last.body);
    expect(jsonDecode(requests.last.body)['code'], '00123');
  });
}
