import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

const scanSourceLabel = 'Сканировать QR ячейки-источника';
const scanDestinationLabel = 'Сканировать QR ячейки назначения';

Future<void> scanCellQr(
  WidgetTester tester,
  String label,
  String code, {
  bool checkBarcodeFormat = false,
}) => withTestCamera(tester, () async {
  final scanner = await _openScanner(tester, label);
  expect(scanner.scanWindow!.width, scanner.scanWindow!.height);
  if (checkBarcodeFormat) {
    scanner.onDetect!(_capture(code, BarcodeFormat.code128));
    await tester.pumpAndSettle();
    expect(find.byType(MobileScanner), findsOneWidget);
  }
  scanner.onDetect!(_capture(code, BarcodeFormat.qrCode));
  await tester.pumpAndSettle();
});

Future<void> scanProductUnits(
  WidgetTester tester,
  int quantity, {
  String code = '00123',
  bool repeatFrame = false,
}) => withTestCamera(tester, () async {
  for (var unit = 0; unit < quantity; unit++) {
    final label = find.byType(MobileScanner).evaluate().isEmpty
        ? 'Сканировать товар'
        : 'Следующая единица';
    final scanner = await _openScanner(tester, label);
    expect(scanner.scanWindow!.width, greaterThan(scanner.scanWindow!.height));
    final frame = _capture(code, BarcodeFormat.code128);
    scanner.onDetect!(frame);
    if (repeatFrame) scanner.onDetect!(frame);
    await tester.pumpAndSettle();
  }
});

BarcodeCapture _capture(String code, BarcodeFormat format) => BarcodeCapture(
  barcodes: [Barcode(rawValue: code, format: format)],
);

Future<MobileScanner> _openScanner(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
  return tester.widget<MobileScanner>(find.byType(MobileScanner));
}

Future<void> withTestCamera(
  WidgetTester tester,
  Future<void> Function() scan,
) async {
  const methods = MethodChannel(
    'dev.steenbakker.mobile_scanner/scanner/method',
  );
  const events = MethodChannel('dev.steenbakker.mobile_scanner/scanner/event');
  const orientation = MethodChannel(
    'dev.steenbakker.mobile_scanner/scanner/deviceOrientation',
  );
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    methods,
    (call) async => switch (call.method) {
      'state' => 0,
      'request' => false,
      _ => null,
    },
  );
  messenger.setMockMethodCallHandler(events, (_) async => null);
  messenger.setMockMethodCallHandler(orientation, (_) async => null);
  try {
    await scan();
  } finally {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockMethodCallHandler(events, null);
    messenger.setMockMethodCallHandler(orientation, null);
  }
}
