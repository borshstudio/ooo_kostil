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
}) async {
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
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
    final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
    if (checkBarcodeFormat) {
      scanner.onDetect!(
        BarcodeCapture(
          barcodes: [Barcode(rawValue: code, format: BarcodeFormat.code128)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MobileScanner), findsOneWidget);
    }
    scanner.onDetect!(
      BarcodeCapture(
        barcodes: [Barcode(rawValue: code, format: BarcodeFormat.qrCode)],
      ),
    );
    await tester.pumpAndSettle();
  } finally {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockMethodCallHandler(events, null);
    messenger.setMockMethodCallHandler(orientation, null);
  }
}
