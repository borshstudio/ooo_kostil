import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import 'picking_route.dart';
import 'warehouse_design.dart';
import 'warehouse_map_style.dart';

class WarehouseMap2d extends StatefulWidget {
  const WarehouseMap2d({
    super.key,
    required this.layout,
    required this.route,
    required this.nextAddress,
    required this.destinationLabel,
    required this.completedStops,
    required this.progress,
  });

  final WarehouseLayout layout;
  final PickingRoute route;
  final String? nextAddress;
  final String destinationLabel;
  final int completedStops;
  final String? progress;

  @override
  State<WarehouseMap2d> createState() => _WarehouseMap2dState();
}

class _WarehouseMap2dState extends State<WarehouseMap2d> {
  final _transform = TransformationController();
  final _rows = ScrollController();
  _PlanGeometry? _geometry;
  bool _focused = false;

  @override
  void didUpdateWidget(covariant WarehouseMap2d oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_focused &&
        (widget.nextAddress != oldWidget.nextAddress ||
            widget.layout != oldWidget.layout)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focused) _showCell();
      });
    }
  }

  @override
  void dispose() {
    _transform.dispose();
    _rows.dispose();
    super.dispose();
  }

  void _reset() {
    _focused = false;
    _transform.value = Matrix4.identity();
    if (_rows.hasClients) _rows.jumpTo(0);
  }

  void _move(Offset point, double zoom) {
    final size = _geometry!.size;
    final center = size.center(Offset.zero);
    _transform.value = Matrix4.diagonal3Values(zoom, zoom, 1)
      ..setTranslationRaw(
        (center.dx - point.dx * zoom).clamp(size.width * (1 - zoom), 0.0),
        (center.dy - point.dy * zoom).clamp(size.height * (1 - zoom), 0.0),
        0,
      );
  }

  void _showCell() {
    final tile = widget.layout.tiles[widget.nextAddress];
    final geometry = _geometry;
    if (tile == null || geometry == null) {
      _reset();
      return;
    }
    _focused = true;
    if (widget.layout.wide) {
      if (_rows.hasClients) {
        final position = _rows.position;
        final offset =
            geometry.center(tile.point).dx - position.viewportDimension / 2;
        _rows.jumpTo(offset.clamp(0, position.maxScrollExtent));
      }
      return;
    }
    _move(
      geometry.cell(tile.point).center,
      (100 / geometry.unitX).clamp(2.0, 5.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final targets = widget.route.stops.map((stop) => stop.address).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WarehouseMapViewport(
          controls: [WarehouseMapResetButton(onPressed: _reset)],
          builder: (size) {
            final content = Size(
              layout.wide
                  ? max(size.width, (layout.width - 1) * 64.0 + 34)
                  : size.width,
              size.height,
            );
            final geometry = _PlanGeometry(content, layout);
            _geometry = geometry;
            final plan = _plan(geometry, targets);
            if (!layout.wide) {
              return InteractiveViewer(
                transformationController: _transform,
                maxScale: 5,
                onInteractionStart: (_) => _focused = false,
                child: plan,
              );
            }

            return Stack(
              children: [
                Positioned.fill(
                  child: NotificationListener<UserScrollNotification>(
                    onNotification: (notification) {
                      if (notification.direction != ScrollDirection.idle) {
                        _focused = false;
                      }
                      return false;
                    },
                    child: Scrollbar(
                      controller: _rows,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: _rows,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox.fromSize(size: content, child: plan),
                      ),
                    ),
                  ),
                ),
                for (final rack in layout.zoneLabels.values)
                  Positioned(
                    top: geometry.rack(rack.left, rack.y, rack.width).top - 20,
                    left: 13,
                    right: 13,
                    child: IgnorePointer(child: _sectorHeader(rack.zone)),
                  ),
              ],
            );
          },
        ),
        WarehouseMapActions(
          progress: widget.progress,
          showCell: widget.nextAddress == null ? null : _showCell,
        ),
      ],
    );
  }

  Widget _plan(_PlanGeometry geometry, Set<String> targets) {
    final layout = geometry.layout;
    final size = geometry.size;
    final rest = geometry.center(layout.restArea);
    return Stack(
      children: [
        if (!layout.wide)
          for (final rack in layout.zoneLabels.values)
            Positioned(
              top: geometry.rack(rack.left, rack.y, rack.width).top - 20,
              left: geometry.left + rack.left * geometry.unitX,
              width: rack.width * geometry.unitX,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Зона ${rack.zone}',
                    style: const TextStyle(
                      color: wmsText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        for (final rack in layout.racks)
          Positioned.fromRect(
            rect: geometry
                .rack(rack.left, rack.y, rack.width)
                .inflate(layout.wide ? 2 : 0),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: mapRack,
                border: Border.all(color: mapRail),
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        for (final tile in layout.tiles.values)
          Positioned.fromRect(
            rect: geometry.cell(tile.point),
            child: _CellTile(
              address: tile.cell.address,
              occupied: tile.cell.occupied,
              target: targets.contains(tile.cell.address),
              active: tile.cell.address == widget.nextAddress,
              source:
                  tile.cell.address == widget.route.startAddress &&
                  !targets.contains(tile.cell.address),
              destinationLabel: widget.destinationLabel,
              separated: layout.wide,
            ),
          ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _PlanRoutePainter(
                route: widget.route,
                geometry: geometry,
                completedStops: widget.completedStops,
              ),
            ),
          ),
        ),
        Positioned(
          left: (rest.dx + 7).clamp(5.0, max(5.0, size.width - 85)),
          top: (rest.dy + 6).clamp(0.0, size.height - 44),
          child: Text(
            'Зона отдыха',
            style: TextStyle(
              color: widget.route.startAddress == null ? mapRoute : wmsMuted,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectorHeader(String zone) {
    final cells = widget.layout.tiles.values.where(
      (tile) => tile.cell.zone == zone,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          'Сектор $zone',
          style: const TextStyle(
            color: wmsText,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          '${cells.where((tile) => tile.cell.occupied).length} из ${cells.length} занято',
          style: const TextStyle(color: wmsMuted, fontSize: 11),
        ),
      ],
    );
  }
}

class _PlanGeometry {
  _PlanGeometry(this.size, this.layout)
    : unitX = layout.wide ? 64 : min((size.width - 18) / layout.width, 52.0),
      unitY = min((size.height - 98) / layout.height, 52.0);

  final Size size;
  final WarehouseLayout layout;
  final double unitX;
  final double unitY;
  double get left =>
      layout.wide ? -20 : (size.width - layout.width * unitX) / 2;
  double get top => (size.height - 28 - layout.height * unitY) / 2;
  double get rackHeight => unitY * 0.76;

  Offset center(GridPoint point) =>
      Offset(left + (point.x + 0.5) * unitX, top + (point.y + 0.5) * unitY);

  Rect rack(int x, int y, int width) => Rect.fromLTWH(
    left + x * unitX,
    center(Point(x, y)).dy - rackHeight / 2,
    width * unitX,
    rackHeight,
  );

  Rect cell(GridPoint point) => rack(
    point.x,
    point.y,
    1,
  ).deflate(min(layout.wide ? 3.2 : 1.1, min(unitX, rackHeight) / 5));

  Offset entry(GridPoint point, GridPoint approach) =>
      approach.y > point.y ? cell(point).bottomCenter : cell(point).topCenter;
}

class _CellTile extends StatelessWidget {
  const _CellTile({
    required this.address,
    required this.occupied,
    required this.target,
    required this.active,
    required this.source,
    required this.destinationLabel,
    required this.separated,
  });

  final String address;
  final bool occupied;
  final bool target;
  final bool active;
  final bool source;
  final String destinationLabel;
  final bool separated;

  @override
  Widget build(BuildContext context) {
    final fill = active
        ? mapTarget
        : target
        ? const Color(0xFF483329)
        : occupied
        ? mapOccupied
        : mapEmpty;
    final border = source
        ? mapRoute
        : target
        ? mapTarget
        : occupied
        ? const Color(0xFF64646C)
        : wmsBorder;
    return Semantics(
      label:
          '$address, ${source
              ? 'Начало маршрута, ${occupied ? 'Занято' : 'Пусто'}'
              : target
              ? destinationLabel
              : occupied
              ? 'Занято'
              : 'Пусто'}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: border),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    address,
                    style: TextStyle(
                      color: active ? wmsBackground : wmsText,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            if (separated && occupied && !active && !target && !source)
              Positioned(
                left: 3,
                right: 3,
                bottom: 1,
                child: Container(
                  height: 2,
                  decoration: BoxDecoration(
                    color: wmsOrange,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PlanRoutePainter extends CustomPainter {
  const _PlanRoutePainter({
    required this.route,
    required this.geometry,
    required this.completedStops,
  });

  final PickingRoute route;
  final _PlanGeometry geometry;
  final int completedStops;

  @override
  void paint(Canvas canvas, Size size) {
    final points = route.path.map(geometry.center).toList();
    if (route.stops.isNotEmpty) {
      final end = route.path.indexOf(route.stops.first.point);
      drawWarehouseRouteLine(
        canvas,
        points.sublist(end),
        mapLaterRoute,
        width: 2.5,
        outline: false,
      );
      drawWarehouseRouteLine(
        canvas,
        points.sublist(0, end + 1),
        mapRoute,
        width: 3,
        outline: false,
      );
    }
    final rest = geometry.center(geometry.layout.restArea);
    final start = points.first;
    canvas.drawCircle(
      rest,
      4,
      Paint()..color = route.startAddress == null ? mapRoute : wmsMuted,
    );
    if (route.startAddress case final address?) {
      final tile = geometry.layout.tiles[address]!;
      final edge = geometry.entry(tile.point, route.path.first);
      final paint = Paint()
        ..color = mapRoute
        ..strokeWidth = 1.4;
      canvas.drawLine(edge, start, paint);
      canvas.drawCircle(start, 4, paint);
    }
    final radius = min(9.0, min(geometry.unitY * 0.24, geometry.unitX * 0.33));
    for (final (index, stop) in route.stops.indexed) {
      final center = geometry.center(stop.point);
      final tile = geometry.layout.tiles[stop.address]!;
      final edge = geometry.entry(tile.point, stop.point);
      canvas.drawLine(
        edge,
        center,
        Paint()
          ..color = mapTarget
          ..strokeWidth = index == 0 ? 1.7 : 1,
      );
      drawWarehouseStop(
        canvas,
        center,
        completedStops + index + 1,
        radius: max(2, radius),
        active: index == 0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlanRoutePainter oldDelegate) =>
      oldDelegate.route != route ||
      oldDelegate.geometry != geometry ||
      oldDelegate.completedStops != completedStops;
}
