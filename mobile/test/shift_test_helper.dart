import 'package:flutter_test/flutter_test.dart';

Future<void> tapWorkspaceIcon(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip(label));
  await tester.pumpAndSettle();
}

Future<void> startTestShift(WidgetTester tester) async {
  await tapWorkspaceIcon(tester, 'Быстрые действия');
  await tester.tap(find.text('Начать смену'));
  await tester.pumpAndSettle();
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> showTestVoice(WidgetTester tester) async {
  await tapWorkspaceIcon(tester, 'Быстрые действия');
  await tapWorkspaceIcon(tester, 'Голосовые команды');
}
