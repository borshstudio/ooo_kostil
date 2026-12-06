import 'dart:math';
import 'dart:ui' show BlurStyle, MaskFilter, PointMode;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import 'picking_route.dart';
import 'warehouse_design.dart';
import 'warehouse_map_style.dart';

const _rackMetal = Color(0xFF999B9A);
const _rackHeight = 1.03;

typedef _Vertex = ({double x, double y, double z});
typedef _Face = ({List<_Vertex> vertices, Color color, double depth});

_Vertex _point(num x, num y, [num z = 0]) =>
    (x: x.toDouble(), y: y.toDouble(), z: z.toDouble());

_Vertex _center(GridPoint tile, [double height = 0]) =>
    _point(tile.x + 0.5, tile.y + 0.5, height);

Matrix4 initialWarehouseOrientation() =>
    Matrix4.rotationX(atan2(0.64, 0.77))..rotateZ(-pi / 14);

/// Orthographic view of the same layout and path as the 2D plan.
class WarehouseScenePainter extends CustomPainter {
  const WarehouseScenePainter({
    required this.layout,
    required this.route,
    required this.nextAddress,
    required this.completedStops,
    required this.orientation,
    required this.zoom,
    required this.pan,
    required this.focused,
  });

  final WarehouseLayout layout;
  final PickingRoute route;
  final String? nextAddress;
  final int completedStops;
  final Matrix4 orientation;
  final double zoom;
  final Offset pan;
  final bool focused;

  static final _overview = _Projection(initialWarehouseOrientation());

  _Projection _baseCamera(Size size) {
    final camera = _Projection(orientation);
    final target = focused ? layout.tiles[nextAddress]?.point : null;
    final right = layout.width - 0.25;
    final center = target == null
        ? _point((0.2 + right) / 2, layout.height / 2, _rackHeight / 2)
        : _point(
            target.x + 0.5,
            target.y + (layout.access(nextAddress!)!.y > target.y ? 0.9 : 0.1),
            0.45,
          );
    final double scale;
    if (target == null || layout.wide) {
      // Keep the overview scale stable as the scene rotates.
      final bounds = _bounds([
        for (final x in [0.2, right])
          for (final y in [0, layout.height])
            for (final z in [0.0, _rackHeight]) _overview.raw(_point(x, y, z)),
      ]);
      scale = min(
        (size.width - 18) / bounds.width,
        (size.height - 88) / bounds.height,
      );
    } else {
      scale = min((size.width - 72) / 3.4, (size.height - 84) / 3.0);
    }
    camera
      ..scale = max(scale, 1) * zoom
      ..offset = size.center(Offset.zero) - camera.raw(center) * camera.scale;
    return camera;
  }

  Offset boundedPan(Size size) => _boundPan(_baseCamera(size), size);

  Offset _boundPan(_Projection camera, Size size) {
    final bounds = _bounds([
      for (final x in [0.0, layout.width.toDouble()])
        for (final y in [0.0, layout.height.toDouble()])
          for (final z in [0.0, _rackHeight]) camera.project(_point(x, y, z)),
    ]);
    double axis(double value, double start, double end, double extent) {
      if (end - start <= extent - 24) return extent / 2 - (start + end) / 2;
      return value.clamp(min(0.0, extent - 12 - end), max(0.0, 12 - start));
    }

    return Offset(
      axis(pan.dx, bounds.left, bounds.right, size.width),
      axis(pan.dy, bounds.top, bounds.bottom, size.height),
    );
  }

  _Projection _camera(Size size) {
    final camera = _baseCamera(size);
    camera.offset += layout.wide ? _boundPan(camera, size) : pan;
    return camera;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final camera = _camera(size);
    final tiles = layout.tiles.values.toList()
      ..sort(
        (a, b) => camera
            .depth(_center(a.point))
            .compareTo(camera.depth(_center(b.point))),
      );
    final target = focused ? layout.tiles[nextAddress]?.point : null;
    final targetBounds = target == null
        ? null
        : _bayBounds(camera, target).inflate(4);
    final targetDepth = target == null ? null : camera.depth(_center(target));
    final stops = route.stops.map((stop) => stop.address).toSet();
    final positions = tiles.map((tile) => tile.point).toSet();
    final viewport = (Offset.zero & size).inflate(8);

    _drawFloor(canvas, camera, size);
    _drawRoute(canvas, camera);
    for (final tile in tiles) {
      final bayBounds = _bayBounds(camera, tile.point);
      if (!viewport.overlaps(bayBounds)) continue;
      final active = tile.cell.address == nextAddress;
      final foreground =
          targetDepth != null &&
          camera.depth(_center(tile.point)) > targetDepth &&
          bayBounds.overlaps(targetBounds!);
      _drawBay(
        canvas,
        camera,
        tile.point,
        occupied: tile.cell.occupied,
        endOfRack: !positions.contains(tile.point + const Point(1, 0)),
        highlight: stops.contains(tile.cell.address)
            ? mapTarget.withValues(alpha: active ? 1 : 0.66)
            : tile.cell.address == route.startAddress
            ? mapRoute
            : null,
        active: active || tile.cell.address == route.startAddress,
        opacity: foreground ? 0.20 : 1,
      );
    }
    _drawLabels(canvas, camera, size);
  }

  void _drawFloor(Canvas canvas, _Projection camera, Size size) {
    final viewport = Offset.zero & size;
    canvas.drawRect(
      viewport,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF4F4D4A), Color(0xFF353533), Color(0xFF292A29)],
          stops: [0, 0.53, 1],
        ).createShader(viewport),
    );
    // Use fixed world coordinates so the floor texture moves with the scene.
    final grain = Random(21);
    final pale = <Offset>[];
    final dark = <Offset>[];
    for (var index = 0; index < 1300; index++) {
      final x = grain.nextDouble() * (layout.width + 2) - 1;
      final y = grain.nextDouble() * (layout.height + 2) - 1;
      final position = camera.project(_point(x, y));
      if (viewport.contains(position)) {
        (index.isEven ? pale : dark).add(position);
      }
    }
    final speck = Paint()..strokeWidth = 0.8;
    canvas.drawPoints(
      PointMode.points,
      pale,
      speck..color = const Color(0x187E7B72),
    );
    canvas.drawPoints(
      PointMode.points,
      dark,
      speck..color = const Color(0x18191815),
    );

    final shadows = Path();
    for (final rack in layout.racks) {
      shadows.addPolygon([
        camera.project(_point(rack.left + 0.05, rack.y + 0.18)),
        camera.project(_point(rack.left + rack.width + 0.12, rack.y + 0.24)),
        camera.project(_point(rack.left + rack.width + 0.04, rack.y + 0.88)),
        camera.project(_point(rack.left, rack.y + 0.81)),
      ], true);
    }
    canvas.drawPath(
      shadows,
      Paint()
        ..color = const Color(0x880D0D0C)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          (camera.scale * 0.09).clamp(1.0, 5.0),
        ),
    );
  }

  void _drawRoute(Canvas canvas, _Projection camera) {
    final firstStop = route.stops.firstOrNull?.point;
    final firstEnd = firstStop == null ? -1 : route.path.indexOf(firstStop);
    final points = route.path
        .map((point) => camera.project(_center(point)))
        .toList();
    if (firstEnd >= 0) {
      drawWarehouseRouteLine(
        canvas,
        points.sublist(firstEnd),
        mapLaterRoute,
        width: 2.5,
        outline: true,
      );
      drawWarehouseRouteLine(
        canvas,
        points.sublist(0, firstEnd + 1),
        mapRoute,
        width: 3.5,
        outline: true,
      );
    }
    final rest = camera.project(_center(layout.restArea));
    canvas.drawCircle(
      rest,
      4,
      Paint()..color = route.startAddress == null ? mapRoute : wmsMuted,
    );
    if (route.startAddress != null) {
      canvas.drawCircle(points.first, 4, Paint()..color = mapRoute);
    }
  }

  void _drawBay(
    Canvas canvas,
    _Projection camera,
    GridPoint point, {
    required bool occupied,
    required bool endOfRack,
    required Color? highlight,
    required bool active,
    required double opacity,
  }) {
    final faces = <_Face>[];
    final x = point.x.toDouble();
    final y = point.y.toDouble();
    void add(num l, num t, num bottom, num r, num b, num top, Color color) {
      _box(
        faces,
        camera,
        _point(x + l, y + t, bottom),
        _point(x + r, y + b, top),
        color,
      );
    }

    add(.03, .205, .116, .99, .795, .153, const Color(0xFF888A87));
    for (final railY in [.175, .785]) {
      add(.02, railY, .102, .995, railY + .04, .151, _rackMetal);
      add(.02, railY, .984, .995, railY + .04, _rackHeight, _rackMetal);
    }
    // Adjacent bays share an upright frame. Only the end bay adds the last pair.
    for (final postX in [.015, if (endOfRack) .965]) {
      for (final postY in [.175, .785]) {
        add(
          postX - .023,
          postY - .025,
          0,
          postX + .054,
          postY + .062,
          .024,
          const Color(0xFF838582),
        );
        add(
          postX,
          postY,
          0,
          postX + .035,
          postY + .036,
          _rackHeight,
          _rackMetal,
        );
      }
      add(postX, .212, .987, postX + .035, .785, _rackHeight, _rackMetal);
    }
    if (occupied) {
      final tall = (point.x + point.y).isEven;
      final left = tall ? .23 : .28;
      final right = tall ? .76 : .82;
      final top = tall ? .62 : .51;
      final middle = (left + right) / 2;
      add(left, .29, .153, right, .72, top, const Color(0xFFBC9A75));
      add(
        middle - .047,
        .289,
        top - .015,
        middle + .047,
        .721,
        top + .006,
        const Color(0xFFE0C49F),
      );
      final side = camera.frontY ? .723 : .287;
      add(
        middle - .047,
        side - .001,
        top - .105,
        middle + .047,
        side + .001,
        top,
        const Color(0xFFD6B58B),
      );
    }
    _paintFaces(canvas, camera, faces, opacity: opacity);
    if (highlight != null) {
      final stroke = Paint()
        ..color = highlight
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = active ? 2 : 1.2;
      final front = camera.frontY ? y + .832 : y + .162;
      _polygon(canvas, camera, [
        _point(x + .05, front, .106),
        _point(x + .975, front, .106),
        _point(x + .975, front, _rackHeight),
        _point(x + .05, front, _rackHeight),
      ], stroke);
    }
  }

  void _drawLabels(Canvas canvas, _Projection camera, Size size) {
    final viewport = Offset.zero & size;
    final placed = <Rect>[];
    for (final rack in layout.zoneLabels.values) {
      final anchor = camera.project(
        _point(rack.left + rack.width / 2, rack.y - 0.38),
      );
      if (viewport.contains(anchor)) {
        placed.add(
          _badge(
            canvas,
            'Зона ${rack.zone}',
            anchor,
            fill: const Color(0xE6252526),
            text: wmsText,
          ),
        );
      }
    }
    final rest = camera.project(_center(layout.restArea));
    if (viewport.contains(rest)) {
      placed.add(
        _badge(
          canvas,
          'Зона отдыха',
          _labelPosition(
            rest + const Offset(0, 17),
            'Зона отдыха',
            placed,
            size,
          ),
          fill: wmsPanel,
          text: route.startAddress == null ? mapRoute : wmsMuted,
        ),
      );
    }
    if (route.startAddress case final address? when address != nextAddress) {
      final tile = layout.tiles[address]!;
      final start = camera.project(_center(route.path.first));
      final edge = camera.project(_entry(tile.point, route.path.first, .16));
      if (viewport.contains(start)) {
        canvas.drawLine(
          edge,
          start,
          Paint()
            ..color = mapRoute
            ..strokeWidth = 1.4,
        );
        final label = 'Старт · $address';
        placed.add(
          _badge(
            canvas,
            label,
            _labelPosition(start + const Offset(0, 15), label, placed, size),
            fill: wmsPanel,
            text: mapRoute,
          ),
        );
      }
    }
    for (final (index, stop) in route.stops.indexed) {
      final tile = layout.tiles[stop.address]!;
      final active = stop.address == nextAddress;
      final approach = camera.project(_center(stop.point));
      final front = camera.project(_entry(tile.point, stop.point, .48));
      if (!viewport.contains(approach) && !viewport.contains(front)) continue;
      final lead = front - approach;
      if (lead.distance > 1) {
        final tip = front - lead / lead.distance * 2;
        final start =
            approach + lead / lead.distance * min(10, lead.distance / 2);
        canvas.drawLine(
          start,
          tip,
          Paint()
            ..color = mapTarget
            ..strokeWidth = active ? 2.2 : 1.4,
        );
        _arrow(canvas, tip, lead / lead.distance, mapTarget);
      }
      drawWarehouseStop(
        canvas,
        approach,
        completedStops + index + 1,
        radius: active ? 9 : 8,
        active: active,
      );

      final top = camera.project(_center(tile.point, _rackHeight));
      final anchor = _labelPosition(
        top - const Offset(0, 10),
        stop.address,
        placed,
        size,
      );
      canvas.drawLine(
        top,
        anchor,
        Paint()
          ..color = mapTarget
          ..strokeWidth = 1.1,
      );
      placed.add(
        _badge(
          canvas,
          stop.address,
          anchor,
          fill: active ? mapTarget : wmsPanel,
          text: active ? wmsBackground : mapTarget,
          fontSize: active ? 13 : 11,
        ),
      );
    }
    if (camera.scale < 28 || (!focused && zoom < 1.45)) return;
    for (final tile in layout.tiles.values) {
      if (route.startAddress == tile.cell.address ||
          route.stops.any((stop) => stop.address == tile.cell.address)) {
        continue;
      }
      final anchor = camera.project(
        _point(tile.point.x + .5, tile.point.y + .86, .15),
      );
      if (viewport.contains(anchor) &&
          !placed.any((rect) => rect.inflate(6).contains(anchor))) {
        _drawText(canvas, tile.cell.address, anchor, wmsText, 8);
      }
    }
  }

  Offset _labelPosition(
    Offset anchor,
    String value,
    List<Rect> placed,
    Size size,
  ) {
    final width = value.length * 8 + 14.0;
    final x = anchor.dx
        .clamp(width / 2, max(width / 2, size.width - width / 2))
        .toDouble();
    final y = anchor.dy.clamp(14.0, size.height - 14).toDouble();
    for (final dy in const [0, -22, 23, -44, 44]) {
      final candidate = Offset(
        x,
        (y + dy).clamp(14.0, size.height - 14).toDouble(),
      );
      final bounds = Rect.fromCenter(
        center: candidate,
        width: width,
        height: 22,
      );
      if (!placed.any(bounds.overlaps)) return candidate;
    }
    return Offset(x, y);
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final camera = _camera(size);
    final viewport = Offset.zero & size;
    final start = camera.project(_center(route.path.first));
    return [
      if (route.startAddress case final address? when viewport.contains(start))
        CustomPainterSemantics(
          rect: Rect.fromCircle(center: start, radius: 11),
          properties: SemanticsProperties(
            label: 'Начало маршрута: $address',
            textDirection: TextDirection.ltr,
          ),
        ),
      for (final (index, stop) in route.stops.indexed)
        if (viewport.contains(camera.project(_center(stop.point))))
          CustomPainterSemantics(
            rect: Rect.fromCircle(
              center: camera.project(_center(stop.point)),
              radius: 11,
            ),
            properties: SemanticsProperties(
              label: 'Остановка ${completedStops + index + 1}: ${stop.address}',
              textDirection: TextDirection.ltr,
            ),
          ),
    ];
  };

  @override
  bool shouldRepaint(covariant WarehouseScenePainter old) =>
      layout != old.layout ||
      route != old.route ||
      nextAddress != old.nextAddress ||
      completedStops != old.completedStops ||
      orientation != old.orientation ||
      zoom != old.zoom ||
      pan != old.pan ||
      focused != old.focused;
}

_Vertex _entry(GridPoint point, GridPoint approach, double height) =>
    _point(point.x + .5, point.y + (approach.y > point.y ? .84 : .16), height);

class _Projection {
  _Projection(this.orientation);
  final Matrix4 orientation;
  double scale = 1;
  Offset offset = Offset.zero;

  bool get frontX => orientation.entry(2, 0) >= 0;
  bool get frontY => orientation.entry(2, 1) >= 0;
  bool get frontZ => orientation.entry(2, 2) >= 0;

  double _component(_Vertex point, int row) =>
      point.x * orientation.entry(row, 0) +
      point.y * orientation.entry(row, 1) +
      point.z * orientation.entry(row, 2);

  Offset raw(_Vertex point) =>
      Offset(_component(point, 0), _component(point, 1));
  Offset project(_Vertex point) => raw(point) * scale + offset;
  double depth(_Vertex point) => _component(point, 2);
}

Rect _bounds(Iterable<Offset> positions) {
  final first = positions.first;
  var left = first.dx;
  var top = first.dy;
  var right = left;
  var bottom = top;
  for (final offset in positions.skip(1)) {
    left = min(left, offset.dx);
    right = max(right, offset.dx);
    top = min(top, offset.dy);
    bottom = max(bottom, offset.dy);
  }
  return Rect.fromLTRB(left, top, right, bottom);
}

Rect _bayBounds(_Projection camera, GridPoint tile) => _bounds([
  for (final x in [tile.x, tile.x + 1])
    for (final y in [tile.y + .16, tile.y + .84])
      for (final z in [0, _rackHeight]) camera.project(_point(x, y, z)),
]);

void _box(
  List<_Face> faces,
  _Projection camera,
  _Vertex a,
  _Vertex b,
  Color color,
) {
  final sideX = camera.frontX ? b.x : a.x;
  final sideY = camera.frontY ? b.y : a.y;
  final sideZ = camera.frontZ ? b.z : a.z;
  void add(Color shade, List<_Vertex> vertices) {
    final depth = vertices.map(camera.depth).reduce((a, b) => a + b) / 4;
    faces.add((vertices: vertices, color: shade, depth: depth));
  }

  add(Color.lerp(color, Colors.black, .20)!, [
    _point(sideX, a.y, a.z),
    _point(sideX, b.y, a.z),
    _point(sideX, b.y, b.z),
    _point(sideX, a.y, b.z),
  ]);
  add(Color.lerp(color, Colors.black, .10)!, [
    _point(a.x, sideY, a.z),
    _point(b.x, sideY, a.z),
    _point(b.x, sideY, b.z),
    _point(a.x, sideY, b.z),
  ]);
  add(Color.lerp(color, camera.frontZ ? Colors.white : Colors.black, .13)!, [
    _point(a.x, a.y, sideZ),
    _point(b.x, a.y, sideZ),
    _point(b.x, b.y, sideZ),
    _point(a.x, b.y, sideZ),
  ]);
}

void _paintFaces(
  Canvas canvas,
  _Projection camera,
  List<_Face> faces, {
  double opacity = 1,
}) {
  faces.sort((a, b) => a.depth.compareTo(b.depth));
  final paint = Paint();
  for (final face in faces) {
    final points = face.vertices.map(camera.project).toList();
    final bounds = _bounds(points);
    final shade = face.color;
    canvas.drawPath(
      Path()..addPolygon(points, true),
      paint
        ..color = shade.withValues(alpha: opacity)
        ..shader = bounds.shortestSide < 2
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.lerp(shade, Colors.white, 0.09)!,
                  shade,
                  Color.lerp(shade, Colors.black, 0.15)!,
                ],
                stops: const [0, 0.42, 1],
              ).createShader(bounds),
    );
  }
}

void _polygon(
  Canvas canvas,
  _Projection camera,
  List<_Vertex> vertices,
  Paint paint,
) {
  canvas.drawPath(
    Path()..addPolygon(vertices.map(camera.project).toList(), true),
    paint,
  );
}

void _arrow(Canvas canvas, Offset tip, Offset direction, Color color) {
  final stem = tip - direction * 7;
  final perpendicular = Offset(-direction.dy, direction.dx) * 3.6;
  canvas.drawPath(
    Path()..addPolygon([tip, stem + perpendicular, stem - perpendicular], true),
    Paint()..color = color,
  );
}

TextPainter _text(String label, Color color, double size) => TextPainter(
  text: TextSpan(
    text: label,
    style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700),
  ),
  textDirection: TextDirection.ltr,
)..layout();

void _drawText(
  Canvas canvas,
  String label,
  Offset anchor,
  Color color,
  double size,
) {
  final painter = _text(label, color, size);
  painter.paint(canvas, anchor - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}

Rect _badge(
  Canvas canvas,
  String label,
  Offset anchor, {
  required Color fill,
  required Color text,
  double fontSize = 11,
}) {
  final painter = _text(label, text, fontSize);
  final rect = Rect.fromCenter(
    center: anchor,
    width: painter.width + 12,
    height: painter.height + 6,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(rect, const Radius.circular(5)),
    Paint()..color = fill,
  );
  painter.paint(canvas, anchor - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
  return rect;
}
