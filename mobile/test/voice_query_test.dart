import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sklad_mobile/demo_warehouse.dart';
import 'package:sklad_mobile/voice_panel.dart';
import 'package:sklad_mobile/voice_query.dart';
import 'package:sklad_mobile/warehouse.dart';

void main() {
  const catalog = <Product>[
    (id: 'p1', name: 'Подшипник 6204'),
    (id: 'p2', name: 'Подшипник 6301'),
    (id: 'p3', name: 'Ремень A-42'),
    (id: 'p4', name: 'Плёнка упаковочная'),
    (id: 'p5', name: 'Ремень B-42'),
  ];

  test('only the first address or product mention is selected', () {
    List<String> titles(String query) =>
        matchVoiceQuery(query, catalog).map((target) => target.title).toList();

    expect(titles('А 11, затем Б-1-2, потом подшипник 6204'), ['Ячейка A-1-1']);
    expect(titles('Ремень А-42 и Б-1-2'), ['Ремень A-42']);
    expect(titles('Подшипники 6301, потом ремень'), ['Подшипник 6301']);
    expect(titles('Найди плёнку упаковочную'), ['Плёнка упаковочная']);
    expect(titles('Подшипник, потом ячейка А-1-1'), [
      'Подшипник 6204',
      'Подшипник 6301',
    ]);
    expect(titles('Подшипник 9999'), isEmpty);
    expect(titles('Сколько у нас всего?'), isEmpty);
  });

  testWidgets('lookup waits for release and confirms uncertain results aloud', (
    tester,
  ) async {
    const speech = MethodChannel('plugin.csdcorp.com/speech_to_text');
    const tts = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    final requests = <String>[];
    final spoken = <String>[];
    messenger.setMockMethodCallHandler(speech, (call) async {
      requests.add(call.method);
      if (call.method == 'locales') return ['ru-RU:Русский'];
      return true;
    });
    messenger.setMockMethodCallHandler(tts, (call) async {
      if (call.method == 'speak') spoken.add(call.arguments as String);
      return 1;
    });
    final warehouse = DemoWarehouse(routeDemo: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VoicePanel(warehouse: warehouse, active: true)),
      ),
    );

    Future<TestGesture> holdMic() async {
      final press = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('hold-to-talk'))),
      );
      await tester.pump(const Duration(milliseconds: 150));
      return press;
    }

    Future<void> result(String transcript, double confidence) async {
      final event = const StandardMethodCodec().encodeMethodCall(
        MethodCall(
          'textRecognition',
          jsonEncode({
            'alternates': [
              {'recognizedWords': transcript, 'confidence': confidence},
            ],
            'resultType': 2,
          }),
        ),
      );
      await messenger.handlePlatformMessage(speech.name, event, (_) {});
      await tester.pumpAndSettle();
    }

    final productPress = await holdMic();
    await result('Подшипник 6204, потом А-1-1', .4);
    expect(spoken, isEmpty);
    await productPress.up();
    await tester.pumpAndSettle();
    expect(spoken.single, contains('Подшипник 6204. Это верно?'));
    expect(find.text('Ячейка A-2-1'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Подшипник 6204'));
    await tester.pumpAndSettle();
    expect(find.text('Ячейка A-2-1'), findsOneWidget);
    expect(find.text('Ячейка A-3-3'), findsOneWidget);
    expect(find.text('Ячейка B-1-3'), findsOneWidget);
    expect(spoken.last, contains('Ячейка а, 2, 1, количество: 8'));

    final cellPress = await holdMic();
    await cellPress.up();
    await tester.pump();
    expect(requests, contains('stop'));
    final stopped = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('notifyStatus', 'doneNoResult'),
    );
    await messenger.handlePlatformMessage(speech.name, stopped, (_) {});
    await result('Б-1-1, потом подшипник', .95);
    expect(find.text('Ячейка B-1-1'), findsOneWidget);
    expect(spoken.last, contains('Ремень A-42, количество: 12'));

    final unknownPress = await holdMic();
    await unknownPress.up();
    await tester.pump();
    await result('непонятный звук', .95);
    expect(spoken.last, 'Повторите адрес ячейки или название товара.');
    await tester.pump(const Duration(seconds: 10));
  });
}
