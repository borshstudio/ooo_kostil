import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'warehouse_design.dart';

class WarehouseScanner extends StatelessWidget {
  const WarehouseScanner({
    super.key,
    required this.cellQr,
    required this.onDetect,
    this.buildError,
  });

  final bool cellQr;
  final ValueChanged<BarcodeCapture> onDetect;
  final Widget Function(String message)? buildError;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 190,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final squareSide = size.shortestSide * .8;
          final frame = Rect.fromCenter(
            center: size.center(Offset.zero),
            width: cellQr ? squareSide : size.width * .8,
            height: cellQr ? squareSide : size.height * .58,
          );
          return MobileScanner(
            scanWindow: frame,
            placeholderBuilder: (context) =>
                const Center(child: CircularProgressIndicator()),
            errorBuilder: (context, error) {
              final message =
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                  ? 'Разрешите доступ к камере в настройках Android.'
                  : 'Камера недоступна. Закройте её и попробуйте снова.';
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child:
                      buildError?.call(message) ??
                      Text(message, textAlign: TextAlign.center),
                ),
              );
            },
            overlayBuilder: (context, constraints) => IgnorePointer(
              child: CustomPaint(
                painter: _ScanFrame(frame, showScanLine: !cellQr),
                child: const SizedBox.expand(),
              ),
            ),
            onDetect: onDetect,
          );
        },
      ),
    ),
  );
}

class _ScanFrame extends CustomPainter {
  const _ScanFrame(this.frame, {required this.showScanLine});

  final Rect frame;
  final bool showScanLine;

  @override
  void paint(Canvas canvas, Size size) {
    final height = frame.height;
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(15)));
    canvas.drawPath(shade, Paint()..color = const Color(0x730B0B0C));

    final corner = (height / 3).clamp(0.0, 39.0).toDouble();
    final radius = corner / 3;
    final stroke = Paint()
      ..color = wmsOrange
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final mark = Path()
      ..moveTo(0, corner)
      ..lineTo(0, radius)
      ..quadraticBezierTo(0, 0, radius, 0)
      ..lineTo(corner, 0);
    for (final (point, dx, dy) in [
      (frame.topLeft, 1.0, 1.0),
      (frame.topRight, -1.0, 1.0),
      (frame.bottomLeft, 1.0, -1.0),
      (frame.bottomRight, -1.0, -1.0),
    ]) {
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.scale(dx, dy);
      canvas.drawPath(mark, stroke);
      canvas.restore();
    }

    if (!showScanLine) return;
    final line = Rect.fromCenter(
      center: frame.center,
      width: frame.width * .9,
      height: 2,
    );
    canvas.drawRect(
      line,
      Paint()
        ..shader = const LinearGradient(
          colors: [Colors.transparent, wmsAccent, Colors.transparent],
        ).createShader(line),
    );
  }

  @override
  bool shouldRepaint(covariant _ScanFrame oldDelegate) =>
      frame != oldDelegate.frame || showScanLine != oldDelegate.showScanLine;
}
