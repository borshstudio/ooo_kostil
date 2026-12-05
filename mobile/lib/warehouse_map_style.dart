import 'package:flutter/material.dart';

import 'warehouse_design.dart';

const mapSurface = Color(0xFF171719);
const mapRack = Color(0xFF232326);
const mapRail = Color(0xFF45454C);
const mapOccupied = Color(0xFF3C3D42);
const mapEmpty = Color(0xFF1D1D20);
const mapTarget = Color(0xFFFFAE59);
const mapRoute = Color(0xFF4EDBD1);
const mapLaterRoute = Color(0xFF519D98);
const mapStock = Color(0xFFBE9A76);

class WarehouseMapViewport extends StatelessWidget {
  const WarehouseMapViewport({
    super.key,
    required this.builder,
    required this.controls,
    this.caption,
  });

  final Widget Function(Size size) builder;
  final List<Widget> controls;
  final Widget? caption;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final heightLimit = (MediaQuery.sizeOf(context).height * 0.48).clamp(
        210.0,
        420.0,
      );
      final size = Size(width, width.clamp(210.0, heightLimit));
      return SizedBox.fromSize(
        size: size,
        child: Material(
          shape: RoundedRectangleBorder(
            side: const BorderSide(color: wmsBorder),
            borderRadius: BorderRadius.circular(16),
          ),
          color: mapSurface,
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(child: RepaintBoundary(child: builder(size))),
              if (caption case final label?)
                Positioned(left: 12, top: 10, child: label),
              Positioned(
                right: 8,
                bottom: 8,
                child: RepaintBoundary(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: controls,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class WarehouseMapControl extends StatelessWidget {
  const WarehouseMapControl(this.label, this.icon, this.onPressed, {super.key});

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    iconSize: 20,
    icon: CustomPaint(
      size: const Size.square(20),
      painter: _ControlGlyph(icon),
    ),
    style: IconButton.styleFrom(
      foregroundColor: wmsText,
      backgroundColor: mapRack,
      side: const BorderSide(color: wmsBorder),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    onPressed: onPressed,
  );
}

class _ControlGlyph extends CustomPainter {
  const _ControlGlyph(this.icon);

  final IconData icon;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = wmsText
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (icon == Icons.fit_screen) {
      for (final dx in [-1.0, 1.0]) {
        for (final dy in [-1.0, 1.0]) {
          final corner = size.center(Offset(7 * dx, 7 * dy));
          canvas.drawLine(corner, corner - Offset(4 * dx, 0), paint);
          canvas.drawLine(corner, corner - Offset(0, 4 * dy), paint);
        }
      }
    } else {
      canvas.drawLine(
        size.center(const Offset(-6, 0)),
        size.center(const Offset(6, 0)),
        paint,
      );
      if (icon == Icons.add) {
        canvas.drawLine(
          size.center(const Offset(0, -6)),
          size.center(const Offset(0, 6)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ControlGlyph oldDelegate) =>
      icon != oldDelegate.icon;
}

class WarehouseMapActions extends StatelessWidget {
  const WarehouseMapActions({
    super.key,
    required this.progress,
    required this.showCell,
    this.viewControls = const [],
  });

  final String? progress;
  final VoidCallback? showCell;
  final List<Widget> viewControls;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 6,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (progress case final label?)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(label, style: const TextStyle(color: wmsMuted)),
            ),
          ...viewControls,
        ],
      ),
      TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: wmsText),
        onPressed: showCell,
        icon: const Icon(Icons.my_location, size: 19),
        label: const Text('Показать ячейку'),
      ),
    ],
  );
}

void drawWarehouseRouteLine(
  Canvas canvas,
  List<Offset> points,
  Color color, {
  required double width,
  required bool outline,
}) {
  if (points.length < 2) return;
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (final point in points.skip(1)) {
    path.lineTo(point.dx, point.dy);
  }
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  if (outline) {
    canvas.drawPath(
      path,
      paint
        ..strokeWidth = width + 2.5
        ..color = wmsBackground.withValues(alpha: 0.75),
    );
  }
  canvas.drawPath(
    path,
    paint
      ..strokeWidth = width
      ..color = color,
  );

  final edges = {
    for (var index = 1; index < points.length; index++)
      (points[index - 1], points[index]),
  };
  var distance = 17.0;
  for (final (start, end) in edges) {
    final delta = end - start;
    final length = delta.distance;
    if (length == 0) continue;
    final direction = delta / length;
    final retraced = edges.contains((end, start));
    while (distance < length) {
      final tip = start + direction * distance;
      final back = tip - direction * 4;
      final side = Offset(-direction.dy, direction.dx) * 3;
      if (!retraced) {
        canvas.drawPath(
          Path()
            ..moveTo(back.dx + side.dx, back.dy + side.dy)
            ..lineTo(tip.dx, tip.dy)
            ..lineTo(back.dx - side.dx, back.dy - side.dy),
          paint..strokeWidth = 1.7,
        );
      }
      distance += 36;
    }
    distance -= length;
  }
}

void drawWarehouseStop(
  Canvas canvas,
  Offset center,
  int number, {
  required double radius,
  required bool active,
}) {
  final paint = Paint();
  canvas.drawCircle(center, radius + 1.5, paint..color = wmsBackground);
  canvas.drawCircle(center, radius, paint..color = mapRoute);
  if (!active) {
    canvas.drawCircle(
      center,
      radius - 1.2,
      paint..color = const Color(0xFF17332F),
    );
  }
  final text = TextPainter(
    text: TextSpan(
      text: '$number',
      style: TextStyle(
        color: active ? wmsBackground : wmsText,
        fontSize: radius * (number < 10 ? 1.18 : 0.88),
        fontWeight: FontWeight.w800,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
  text.dispose();
}
