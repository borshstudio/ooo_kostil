import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'picking_route.dart';
import 'warehouse.dart';
import 'warehouse_design.dart';
import 'warehouse_map_2d.dart';
import 'warehouse_map_3d.dart';
import 'warehouse_map_style.dart';

enum _MapView { plan, scene }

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
  }) : routeTask = null;

  const MapPanel.forTask({
    super.key,
    required this.warehouse,
    required WarehouseTask task,
    required this.openTask,
  }) : routeTask = task,
       tasks = const [],
       active = true,
       demoRoute = false,
       stockRevision = 0,
       reloadTasks = null;

  final Warehouse warehouse;
  final WarehouseTask? routeTask;
  final List<WarehouseTask> tasks;
  final bool active;
  final bool demoRoute;
  final int stockRevision;
  final Future<WarehouseTask?> Function(WarehouseTask, bool sourceScanned)
  openTask;
  final Future<void> Function()? reloadTasks;

  @override
  State<MapPanel> createState() => _MapPanelState();
}

class _MapPanelState extends State<MapPanel>
    with AutomaticKeepAliveClientMixin<MapPanel> {
  _MapView _view = _MapView.plan;
  WarehouseLayout? _layout;
  Set<String>? _selected;
  String? _lastAddress;
  final _visitedAddresses = <String>{};
  Future<void>? _mapRefresh;
  String? _error;

  @override
  bool get wantKeepAlive => widget.routeTask == null;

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
    await Future.wait([
      _loadMap(),
      if (widget.reloadTasks case final reload?) reload(),
    ]);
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
      _visitedAddresses.clear();
    });
  }

  Future<void> _take(WarehouseTask task, Set<String> selected) async {
    final completed = await widget.openTask(
      task,
      _lastAddress != null && task.from == _lastAddress,
    );
    if (!mounted || completed == null) return;
    setState(() {
      _selected = {...selected}..remove(task.id);
      _lastAddress = completed.from;
      if (_lastAddress case final address?) _visitedAddresses.add(address);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final loading = _mapRefresh != null;
    final layout = _layout;
    final routeTask = widget.routeTask;
    final destination = routeTask?.routeDestination;
    final origin = routeTask?.type == TaskType.move ? routeTask!.from : null;
    final destinationLabel =
        routeTask == null || routeTask.type == TaskType.pick
        ? 'К отбору'
        : 'Ячейка назначения';
    final picks = widget.tasks
        .where((task) => task.type == TaskType.pick && task.from != null)
        .toList();
    final selected =
        _selected ??
        (widget.demoRoute ? picks.map((task) => task.id).toSet() : <String>{});
    final selectedTasks = picks
        .where((task) => selected.contains(task.id))
        .toList();
    final addresses = routeTask == null
        ? selectedTasks.map((task) => task.from!).toSet()
        : {?destination};
    final missing =
        layout != null &&
        (addresses.any((address) => !layout.tiles.containsKey(address)) ||
            (origin != null && !layout.tiles.containsKey(origin)));
    final plan = routeTask != null && missing
        ? layout.plan(const [])
        : layout?.plan(addresses, fromAddress: origin ?? _lastAddress);
    final nextAddress = plan?.stops.firstOrNull?.address;
    final nextTask = nextAddress == null
        ? null
        : routeTask ??
              selectedTasks
                  .where((task) => task.from == nextAddress)
                  .firstOrNull;
    final nextEmpty =
        nextTask?.type == TaskType.pick &&
        layout?.tiles[nextAddress]?.cell.occupied == false;
    final remainingStops = plan?.stops.map((stop) => stop.address).toSet();
    final completedStops = remainingStops == null
        ? 0
        : _visitedAddresses.difference(remainingStops).length;
    final progress =
        routeTask != null || remainingStops == null || remainingStops.isEmpty
        ? null
        : '${completedStops + 1} из ${completedStops + remainingStops.length}';
    final routeFinished = _visitedAddresses.isNotEmpty && selectedTasks.isEmpty;
    final canShowMap =
        layout != null && layout.tiles.isNotEmpty && plan != null;

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  routeTask != null
                      ? 'Заказ №${routeTask.id}'
                      : widget.demoRoute
                      ? 'Заказ № 1042'
                      : 'Маршрут отбора',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (canShowMap) _modeSwitch(),
            ],
          ),
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (routeTask != null)
                Expanded(child: Text(routeTask.type.label))
              else
                Flexible(
                  child: TextButton(
                    onPressed: picks.isEmpty
                        ? null
                        : () => _choose(picks, selected),
                    style: TextButton.styleFrom(foregroundColor: wmsAccent),
                    child: const Text('Выбрать задания'),
                  ),
                ),
              IconButton(
                onPressed: loading ? null : _refresh,
                tooltip: 'Обновить карту',
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (loading) const LinearProgressIndicator(),
          if (_error case final message?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(message, style: const TextStyle(color: mapTarget)),
            ),
          if (layout != null && layout.tiles.isEmpty)
            const Text('Нет ячеек для отображения.'),
          if (canShowMap) ...[
            if (layout.wide)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  'Ориентировочная схема',
                  style: TextStyle(color: wmsMuted, fontSize: 12),
                ),
              ),
            switch (_view) {
              _MapView.plan => WarehouseMap2d(
                key: const ValueKey('warehouse-map-2d'),
                layout: layout,
                route: plan,
                nextAddress: nextAddress,
                destinationLabel: destinationLabel,
                completedStops: completedStops,
                progress: progress,
              ),
              _MapView.scene => WarehouseMap3d(
                key: const ValueKey('warehouse-map-3d'),
                layout: layout,
                route: plan,
                nextAddress: nextAddress,
                completedStops: completedStops,
                progress: progress,
              ),
            },
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _Legend(
                  color: _view == _MapView.scene ? mapStock : mapOccupied,
                  label: 'Занято',
                ),
                const _Legend(color: mapEmpty, border: mapRail, label: 'Пусто'),
                _Legend(color: mapTarget, label: destinationLabel),
              ],
            ),
          ],
          if (missing)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Часть адресов отсутствует на карте. Проверьте задания.',
                style: TextStyle(color: mapTarget),
              ),
            ),
          if (nextTask != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: WarehouseSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (origin != null)
                      Text(
                        'Откуда · $origin',
                        style: const TextStyle(color: mapRoute),
                      ),
                    Text(
                      origin != null
                          ? 'Куда'
                          : nextTask.type == TaskType.putaway
                          ? 'Ячейка размещения'
                          : 'Следующая ячейка',
                      style: const TextStyle(color: wmsMuted),
                    ),
                    Text(
                      nextAddress!,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${nextTask.productName} · ${nextTask.plannedQty} шт.',
                      style: const TextStyle(color: wmsMuted),
                    ),
                    if (nextEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 4),
                        child: Text(
                          'По данным 1С ячейка пуста.',
                          style: TextStyle(color: mapTarget),
                        ),
                      ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: routeTask == null
                          ? () => _take(nextTask, selected)
                          : () => widget.openTask(nextTask, false),
                      child: Text(switch (nextTask.type) {
                        TaskType.pick => 'Перейти к отбору',
                        TaskType.putaway => 'Перейти к размещению',
                        TaskType.move => 'Перейти к перемещению',
                      }),
                    ),
                  ],
                ),
              ),
            )
          else if (routeTask == null &&
              !missing &&
              layout != null &&
              !routeFinished)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                picks.isEmpty
                    ? 'Открытых заданий на отбор нет.'
                    : 'Выберите задания, чтобы построить маршрут.',
                style: const TextStyle(color: wmsMuted),
              ),
            ),
          if (routeFinished)
            const Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text(
                'Маршрут завершён',
                style: TextStyle(color: mapRoute),
              ),
            ),
        ],
      ),
    );
  }

  Widget _modeSwitch() => SegmentedButton<_MapView>(
    segments: const [
      ButtonSegment(
        value: _MapView.plan,
        label: Text('2D'),
        tooltip: 'Вид сверху',
      ),
      ButtonSegment(
        value: _MapView.scene,
        label: Text('3D'),
        tooltip: 'Объёмный вид',
      ),
    ],
    selected: {_view},
    showSelectedIcon: false,
    onSelectionChanged: (selected) => setState(() => _view = selected.single),
    style: ButtonStyle(
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14),
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? wmsText : wmsMuted,
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? const Color(0xFF333337)
            : wmsBackground,
      ),
      side: const WidgetStatePropertyAll(BorderSide(color: wmsBorder)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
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
      Text(label, style: const TextStyle(color: wmsMuted, fontSize: 12)),
    ],
  );
}
