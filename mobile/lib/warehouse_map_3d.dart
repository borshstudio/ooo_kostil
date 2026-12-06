import 'package:flutter/gestures.dart';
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
  Matrix4 _orientation = initialWarehouseOrientation();
  bool _rotationEnabled = false;
  late double _zoom = _initialZoom;
  double _gestureZoom = 1;
  double _gestureTwist = 0;
  Offset _pan = Offset.zero;
  bool _focus = false;

  double get _initialZoom => widget.layout.wide ? 2.8 : 1;

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(covariant WarehouseMap3d oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.layout.wide != oldWidget.layout.wide) {
      _zoom = _initialZoom;
      _pan = Offset.zero;
      _focus = false;
    }
    if (widget.nextAddress != oldWidget.nextAddress) {
      if (widget.nextAddress == null) _focus = false;
      if (_focus) _pan = Offset.zero;
    }
  }

  void _reset() => setState(() {
    _orientation = initialWarehouseOrientation();
    _rotationEnabled = false;
    _zoom = _initialZoom;
    _pan = Offset.zero;
    _focus = false;
  });

  void _showCell() => setState(() {
    _zoom = widget.layout.wide ? 5 : 1;
    _pan = Offset.zero;
    _focus = true;
  });

  void _onScaleStart(ScaleStartDetails _) {
    _gestureZoom = _zoom;
    _gestureTwist = 0;
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size size) {
    final multipleFingers = details.pointerCount > 1;
    final delta = details.focalPointDelta;
    if (!multipleFingers && !_rotationEnabled && _zoom <= 1 && !_focus) {
      return;
    }

    setState(() {
      if (_rotationEnabled && !multipleFingers) {
        _orientation = Matrix4.rotationY(delta.dx * 0.012)
          ..rotateX(-delta.dy * 0.012)
          ..multiply(_orientation);
        return;
      }

      final previousZoom = _zoom;
      if (multipleFingers) {
        _zoom = (_gestureZoom * details.scale).clamp(
          0.7,
          widget.layout.wide ? 7.0 : 4.0,
        );
        if (widget.layout.wide && _focus && _zoom <= 1) {
          _focus = false;
          _pan = Offset.zero;
        }
        // Twist around the current viewing axis, even after tilting the scene.
        final twist = details.rotation - _gestureTwist;
        if (_rotationEnabled && twist != 0) {
          _orientation = Matrix4.rotationZ(twist)..multiply(_orientation);
        }
        _gestureTwist = details.rotation;
      }
      if (_zoom > 1 || _focus) {
        final anchor = details.localFocalPoint - delta;
        final next =
            _pan +
            delta +
            (anchor - size.center(Offset.zero) - _pan) *
                (1 - _zoom / previousZoom);
        _pan = widget.layout.wide
            ? _scene(next).boundedPan(size)
            : Offset(
                next.dx.clamp(-size.width, size.width),
                next.dy.clamp(-size.height, size.height),
              );
      } else {
        _pan = Offset.zero;
      }
    });
  }

  WarehouseScenePainter _scene(Offset pan) => WarehouseScenePainter(
    layout: widget.layout,
    route: widget.route,
    nextAddress: widget.nextAddress,
    completedStops: widget.completedStops,
    orientation: _orientation,
    zoom: _zoom,
    pan: pan,
    focused: _focus,
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WarehouseMapViewport(
          controls: [
            IconButton.filled(
              tooltip: _rotationEnabled
                  ? 'Зафиксировать ракурс'
                  : 'Включить вращение',
              isSelected: _rotationEnabled,
              icon: const Icon(Icons.threed_rotation),
              selectedIcon: const Icon(Icons.lock_open),
              style: IconButton.styleFrom(
                backgroundColor: _rotationEnabled ? mapRoute : Colors.white,
                foregroundColor: wmsBackground,
                shape: const CircleBorder(),
              ),
              onPressed: () =>
                  setState(() => _rotationEnabled = !_rotationEnabled),
            ),
            const SizedBox(width: 4),
            WarehouseMapResetButton(onPressed: _reset),
          ],
          builder: (size) => Semantics(
            label: 'Трёхмерная карта склада',
            value: _rotationEnabled
                ? 'Вращение включено'
                : 'Ракурс зафиксирован',
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                _MapScaleRecognizer:
                    GestureRecognizerFactoryWithHandlers<_MapScaleRecognizer>(
                      _MapScaleRecognizer.new,
                      (recognizer) => recognizer
                        ..captureDrag = _rotationEnabled || _zoom > 1 || _focus
                        ..onStart = _onScaleStart
                        ..onUpdate = (details) => _onScaleUpdate(details, size),
                    ),
              },
              child: CustomPaint(painter: _scene(_pan)),
            ),
          ),
        ),
        WarehouseMapActions(
          progress: widget.progress,
          showCell: widget.nextAddress == null ? null : _showCell,
        ),
      ],
    );
  }
}

class _MapScaleRecognizer extends ScaleGestureRecognizer {
  bool captureDrag = false;

  @override
  void handleEvent(PointerEvent event) {
    super.handleEvent(event);
    // Give rotation and multi-touch priority over the surrounding list.
    if (event is PointerDownEvent && (captureDrag || pointerCount > 1)) {
      resolve(GestureDisposition.accepted);
    }
  }
}
