import 'package:flutter/material.dart';

import 'picking_route.dart';
import 'warehouse_design.dart';
import 'warehouse_map_style.dart';
import 'warehouse_scene.dart';

class WarehouseMap3d extends StatefulWidget {
  const WarehouseMap3d({
    super.key,
    required this.layout,
    required this.route,
    required this.nextAddress,
    required this.completedStops,
    required this.progress,
  });

  final WarehouseLayout layout;
  final PickingRoute route;
  final String? nextAddress;
  final int completedStops;
  final String? progress;

  @override
  State<WarehouseMap3d> createState() => _WarehouseMap3dState();
}

class _WarehouseMap3dState extends State<WarehouseMap3d>
    with AutomaticKeepAliveClientMixin<WarehouseMap3d> {
  static const _views = ['Спереди', 'Слева', 'Сзади', 'Справа'];

  int _view = 0;
  double _zoom = 1;
  double _gestureZoom = 1;
  Offset _pan = Offset.zero;
  bool _focus = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(covariant WarehouseMap3d oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.nextAddress != oldWidget.nextAddress) {
      if (widget.nextAddress == null) _focus = false;
      if (_focus) _pan = Offset.zero;
    }
  }

  void _rotate(int steps) => setState(() {
    _view = (_view + steps) % _views.length;
    _pan = Offset.zero;
  });

  void _reset() => setState(() {
    _view = 0;
    _zoom = 1;
    _pan = Offset.zero;
    _focus = false;
  });

  void _showCell() => setState(() {
    _view = 0;
    _zoom = 1;
    _pan = Offset.zero;
    _focus = true;
  });

  void _scale(double delta) => setState(() {
    _zoom = (_zoom * delta).clamp(0.7, 4.0);
    if (_zoom <= 1 && !_focus) _pan = Offset.zero;
  });

  void _onScaleUpdate(ScaleUpdateDetails details, Size size) {
    setState(() {
      if (details.pointerCount > 1) {
        _zoom = (_gestureZoom * details.scale).clamp(0.7, 4.0);
      }
      if (_zoom > 1 || _focus) {
        final next = _pan + details.focalPointDelta;
        _pan = Offset(
          next.dx.clamp(-size.width, size.width),
          next.dy.clamp(-size.height, size.height),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WarehouseMapViewport(
          caption: DecoratedBox(
            decoration: BoxDecoration(
              color: mapSurface.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: mapRail),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              child: Text(
                _views[_view],
                style: const TextStyle(color: wmsText),
              ),
            ),
          ),
          controls: [
            WarehouseMapControl('Приблизить', Icons.add, () => _scale(1.25)),
            WarehouseMapControl('Отдалить', Icons.remove, () => _scale(0.8)),
            WarehouseMapControl('Сбросить вид', Icons.fit_screen, _reset),
          ],
          builder: (size) => Semantics(
            label: 'Трёхмерная карта склада. Ракурс: ${_views[_view]}.',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (_) => _gestureZoom = _zoom,
              onScaleUpdate: (details) => _onScaleUpdate(details, size),
              child: CustomPaint(
                painter: WarehouseScenePainter(
                  layout: widget.layout,
                  route: widget.route,
                  nextAddress: widget.nextAddress,
                  completedStops: widget.completedStops,
                  quarterTurns: _view,
                  zoom: _zoom,
                  pan: _pan,
                  focused: _focus,
                ),
              ),
            ),
          ),
        ),
        WarehouseMapActions(
          progress: widget.progress,
          showCell: widget.nextAddress == null ? null : _showCell,
          viewControls: [
            IconButton(
              tooltip: 'Повернуть влево',
              icon: const Icon(Icons.rotate_left, size: 20),
              onPressed: () => _rotate(1),
            ),
            IconButton(
              tooltip: 'Повернуть вправо',
              icon: const Icon(Icons.rotate_right, size: 20),
              onPressed: () => _rotate(-1),
            ),
          ],
        ),
      ],
    );
  }
}
