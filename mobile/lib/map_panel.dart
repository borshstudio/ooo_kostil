import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'picking_route.dart';
import 'warehouse.dart';

const _background = Color(0xFF141619);
const _rack = Color(0xFF25282D);
const _occupied = Color(0xFF383C42);
const _empty = Color(0xFF1E3850);
const _blue = Color(0xFF5C9CD1);
const _pick = Color(0xFFFF9C42);
const _route = Color(0xFF49E2DA);

class MapPanel extends StatefulWidget {
  const MapPanel({
    super.key,
    required this.warehouse,
    required this.tasks,
    required this.active,
    required this.demoRoute,
    required this.stockRevision,
    required this.openTask,
    required this.reloadTasks,
  });

  final Warehouse warehouse;
  final List<WarehouseTask> tasks;
  final bool active;
  final bool demoRoute;
  final int stockRevision;
  final Future<WarehouseTask?> Function(WarehouseTask) openTask;
  final Future<void> Function() reloadTasks;

  @override
  State<MapPanel> createState() => _MapPanelState();
}

class _MapPanelState extends State<MapPanel> {
  WarehouseLayout? _layout;
  Set<String>? _selected;
  String? _lastAddress;
  bool _completedAny = false;
  Future<void>? _mapRefresh;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.active) unawaited(_loadMap());
  }

  @override
  void didUpdateWidget(covariant MapPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        (!oldWidget.active ||
            widget.stockRevision != oldWidget.stockRevision)) {
      unawaited(_loadMap());
    }
  }

  Future<void> _loadMap() {
    if (_mapRefresh case final current?) return current;
    final refresh = _readMap().whenComplete(() {
      if (mounted) setState(() => _mapRefresh = null);
    });
    setState(() {
      _mapRefresh = refresh;
    });
    return refresh;
  }

  Future<void> _readMap() async {
    while (mounted && widget.active) {
      final revision = widget.stockRevision;
      try {
        final cells = await widget.warehouse.mapCells();
        if (!mounted) return;
        if (revision != widget.stockRevision) continue;
        setState(() {
          _layout = WarehouseLayout(cells);
          _error = null;
        });
      } on WarehouseError catch (error) {
        if (!mounted) return;
        if (revision != widget.stockRevision) continue;
        setState(() => _error = error.message);
      } on Object {
        if (!mounted) return;
        if (revision != widget.stockRevision) continue;
        setState(() => _error = 'Не удалось прочитать карту склада.');
      }
      return;
    }
  }

  Future<void> _refresh() async {
    await Future.wait([_loadMap(), widget.reloadTasks()]);
  }

  Future<void> _choose(List<WarehouseTask> picks, Set<String> selected) async {
    final chosen = {...selected};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: min(520, MediaQuery.sizeOf(context).height * 0.75),
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Задания для маршрута'),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final task in picks)
                        CheckboxListTile(
                          title: Text(task.productName),
                          subtitle: Text(
                            '${task.from} · ${task.plannedQty} шт.',
                          ),
                          value: chosen.contains(task.id),
                          onChanged: (checked) => update(() {
                            if (checked == true) {
                              chosen.add(task.id);
                            } else {
                              chosen.remove(task.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, chosen),
                    child: const Text('Построить маршрут'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _selected = result;
      _lastAddress = null;
      _completedAny = false;
    });
  }

  Future<void> _take(WarehouseTask task, Set<String> selected) async {
    final completed = await widget.openTask(task);
    if (!mounted || completed == null) return;
    setState(() {
      _selected = {...selected}..remove(task.id);
      _lastAddress = completed.from;
      _completedAny = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loading = _mapRefresh != null;
    final layout = _layout;
    final picks = widget.tasks
        .where((task) => task.type == TaskType.pick && task.from != null)
        .toList();
    final selected =
        _selected ??
        (widget.demoRoute ? picks.map((task) => task.id).toSet() : <String>{});
    final selectedTasks = picks
        .where((task) => selected.contains(task.id))
        .toList();
    final addresses = selectedTasks.map((task) => task.from!).toSet();
    final plan = layout?.plan(addresses, fromAddress: _lastAddress);
    final nextAddress = plan?.stops.firstOrNull?.address;
    final nextTask = selectedTasks
        .where((task) => task.from == nextAddress)
        .firstOrNull;
    final nextEmpty =
        nextAddress != null &&
        layout?.tiles[nextAddress]?.cell.occupied == false;
    final missing =
        layout != null &&
        addresses.any((address) => !layout.tiles.containsKey(address));
    final routeFinished = _completedAny && selectedTasks.isEmpty;

    return ColoredBox(
      color: _background,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.demoRoute ? 'Заказ № 1042' : 'Маршрут отбора',
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(color: Colors.white),
                  ),
                ),
                TextButton(
                  onPressed: picks.isEmpty
                      ? null
                      : () => _choose(picks, selected),
                  style: TextButton.styleFrom(foregroundColor: _route),
                  child: const Text('Выбрать задания'),
                ),
                IconButton(
                  onPressed: loading ? null : _refresh,
                  tooltip: 'Обновить карту',
                  color: Colors.white,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (loading) const LinearProgressIndicator(),
            if (_error case final message?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(message, style: const TextStyle(color: _pick)),
              ),
            if (layout != null && layout.tiles.isEmpty)
              const Text(
                'Нет ячеек для отображения.',
                style: TextStyle(color: Colors.white),
              ),
            if (layout != null && layout.tiles.isNotEmpty && plan != null) ...[
              _FloorPlan(layout: layout, plan: plan, targets: addresses),
              const SizedBox(height: 12),
              const Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  _Legend(color: _occupied, label: 'Занято'),
                  _Legend(color: _empty, border: _blue, label: 'Пусто'),
                  _Legend(color: _pick, label: 'К отбору'),
                ],
              ),
            ],
            if (missing)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Часть адресов отсутствует на карте. Проверьте задания.',
                  style: TextStyle(color: _pick),
                ),
              ),
            if (nextTask != null)
              Container(
                margin: const EdgeInsets.only(top: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _rack,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Следующая ячейка',
                      style: TextStyle(color: Colors.white70),
                    ),
                    Text(
                      nextAddress!,
                      style: const TextStyle(color: Colors.white, fontSize: 24),
                    ),
                    Text(
                      '${nextTask.productName} · ${nextTask.plannedQty} шт.',
                      style: const TextStyle(color: Colors.white),
                    ),
                    if (nextEmpty)
                      const Text(
                        'По данным 1С ячейка пуста.',
                        style: TextStyle(color: _pick),
                      ),
                    const SizedBox(height: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _pick,
                        foregroundColor: _background,
                      ),
                      onPressed: () => _take(nextTask, selected),
                      child: const Text('Перейти к отбору'),
                    ),
                  ],
                ),
              )
            else if (!missing && layout != null && !routeFinished)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  picks.isEmpty
                      ? 'Открытых заданий на отбор нет.'
                      : 'Выберите задания, чтобы построить маршрут.',
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            if (routeFinished)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  'Маршрут завершён',
                  style: TextStyle(color: _route),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FloorPlan extends StatelessWidget {
  const _FloorPlan({
    required this.layout,
    required this.plan,
    required this.targets,
  });

  final WarehouseLayout layout;
  final PickingRoute plan;
  final Set<String> targets;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final unit = min(constraints.maxWidth / layout.width, 52.0);
      final width = unit * layout.width;
      final zones = <String, ({int left, int width})>{
        for (final rack in layout.racks)
          rack.zone: (left: rack.left, width: rack.width),
      };
      return Center(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          panEnabled: true,
          child: SizedBox(
            width: width,
            height: unit * layout.height + 50,
            child: Stack(
              children: [
                for (final zone in zones.entries)
                  Positioned(
                    top: 0,
                    left: zone.value.left * unit,
                    width: zone.value.width * unit,
                    child: Text(
                      'Зона ${zone.key}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                Positioned(
                  top: 26,
                  left: 0,
                  width: width,
                  height: unit * layout.height,
                  child: Stack(
                    children: [
                      for (final rack in layout.racks)
                        Positioned(
                          left: rack.left * unit,
                          top: rack.y * unit,
                          width: rack.width * unit,
                          height: unit,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: _rack,
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                        ),
                      for (final tile in layout.tiles.values)
                        Positioned(
                          left: tile.point.x * unit + 2,
                          top: tile.point.y * unit + 2,
                          width: max(1, unit - 4),
                          height: max(1, unit - 4),
                          child: _CellTile(
                            cell: tile.cell,
                            target: targets.contains(tile.cell.address),
                          ),
                        ),
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _RoutePainter(plan, layout.restArea, unit),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  child: Text(
                    'Зона отдыха',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: _route),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _CellTile extends StatelessWidget {
  const _CellTile({required this.cell, required this.target});

  final MapCell cell;
  final bool target;

  @override
  Widget build(BuildContext context) {
    final fill = target
        ? _pick
        : cell.occupied
        ? _occupied
        : _empty;
    final label = target
        ? 'К отбору'
        : cell.occupied
        ? 'Занято'
        : 'Пусто';
    return Semantics(
      label: '${cell.address}, $label',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: !cell.occupied && !target ? _blue : fill),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                cell.address,
                style: TextStyle(
                  color: target ? _background : Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label, this.border});
  final Color color;
  final Color? border;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: border ?? color),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(color: Colors.white)),
    ],
  );
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.plan, this.rest, this.unit);
  final PickingRoute plan;
  final GridPoint rest;
  final double unit;

  Offset _center(GridPoint point) =>
      Offset((point.x + 0.5) * unit, (point.y + 0.5) * unit);

  @override
  void paint(Canvas canvas, Size size) {
    final start = _center(plan.path.first);
    final path = Path()..moveTo(start.dx, start.dy);
    for (final point in plan.path.skip(1)) {
      final offset = _center(point);
      path.lineTo(offset.dx, offset.dy);
    }
    final ink = Paint()..color = _route;
    canvas.drawPath(
      path,
      Paint()
        ..color = _route
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
    canvas.drawCircle(_center(rest), 4, ink);
    if (plan.path.first != rest) canvas.drawCircle(start, 5, ink);
    for (final (index, stop) in plan.stops.indexed) {
      final center = _center(stop.point);
      final radius = min(10.0, unit * 0.32);
      canvas.drawCircle(center, radius, ink);
      final number = TextPainter(
        text: TextSpan(
          text: '${index + 1}',
          style: TextStyle(
            color: _background,
            fontSize: radius,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      number.paint(
        canvas,
        center - Offset(number.width / 2, number.height / 2),
      );
      number.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _RoutePainter oldDelegate) =>
      oldDelegate.plan != plan ||
      oldDelegate.rest != rest ||
      oldDelegate.unit != unit;
}
