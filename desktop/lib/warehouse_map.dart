import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'warehouse.dart';
import 'warehouse_theme.dart';

const _floor = Color(0xff141517);
const _zoneSurface = Color(0xff202225);
const _rackSurface = Color(0xff2b2e32);
const _occupied = Color(0xff45494f);
const _free = Color(0xffe47d4f);
const _cellGap = 6.0;
const _minCellWidth = 58.0;

class WarehouseMap extends StatelessWidget {
  const WarehouseMap({
    super.key,
    required this.cells,
    required this.selectedAddress,
    required this.matches,
    required this.onSelect,
  });

  final List<WarehouseCell> cells;
  final String? selectedAddress;
  final Map<String, int> matches;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final zones = <String, List<WarehouseCell>>{};
    for (final cell in cells) {
      (zones[cell.zone] ??= []).add(cell);
    }
    final keys = zones.keys.toList()..sort();
    final tracks = zones.values.map(
      (zone) => zone.map((cell) => cell.column).toSet().length,
    );
    final widestZone = tracks.isEmpty ? 0 : tracks.reduce(math.max);
    final minZoneWidth =
        math.min(widestZone, 5) * (_minCellWidth + _cellGap) + 58;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            _Legend('Свободна', _free, _free),
            _Legend('Занята', _occupied, _occupied),
            _Legend('Найден товар', _floor, teal),
          ],
        ),
        const SizedBox(height: 14),
        DecoratedBox(
          decoration: BoxDecoration(
            color: _floor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: panelBorder),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: CustomPaint(
              painter: const _FloorGrid(),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const aisle = 24.0;
                    final sideBySide =
                        keys.length > 1 &&
                        constraints.maxWidth >= minZoneWidth * 2 + aisle;
                    final zoneWidth = sideBySide
                        ? (constraints.maxWidth - aisle) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: aisle,
                      runSpacing: aisle,
                      children: [
                        for (final zone in keys)
                          SizedBox(
                            width: zoneWidth,
                            child: _Zone(
                              zone: zone,
                              cells: zones[zone]!,
                              selectedAddress: selectedAddress,
                              matches: matches,
                              onSelect: onSelect,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.color, this.stroke);

  final String label;
  final Color color;
  final Color stroke;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: stroke),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(color: secondaryText, fontSize: 12)),
    ],
  );
}

class _Zone extends StatelessWidget {
  const _Zone({
    required this.zone,
    required this.cells,
    required this.selectedAddress,
    required this.matches,
    required this.onSelect,
  });

  final String zone;
  final List<WarehouseCell> cells;
  final String? selectedAddress;
  final Map<String, int> matches;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final rows = cells.map((cell) => cell.row).toSet().toList()..sort();
    final columns = cells.map((cell) => cell.column).toSet().toList()..sort();
    final locations = {for (final cell in cells) (cell.row, cell.column): cell};
    final occupied = cells.where((cell) => cell.occupied).length;
    final fraction = occupied / cells.length;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _zoneSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: panelBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Зона $zone',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${(fraction * 100).round()}% · $occupied из ${cells.length} занято',
                style: const TextStyle(color: secondaryText, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: fraction,
            minHeight: 4,
            color: secondaryText,
            backgroundColor: _rackSurface,
            borderRadius: BorderRadius.circular(3),
            semanticsLabel: 'Заполненность зоны $zone',
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              const rackSides = 36.0;
              final fits = math.max(
                1,
                ((constraints.maxWidth - rackSides + _cellGap) /
                        (_minCellWidth + _cellGap))
                    .floor(),
              );
              final sections = (columns.length / fits).ceil();
              final columnsPerRack = (columns.length / sections).ceil();
              return Column(
                children: [
                  for (final row in rows)
                    for (
                      var start = 0;
                      start < columns.length;
                      start += columnsPerRack
                    )
                      _rack(
                        row,
                        columns.skip(start).take(columnsPerRack).toList(),
                        locations,
                        segmented: sections > 1,
                      ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _rack(
    int row,
    List<int> columns,
    Map<(int, int), WarehouseCell> locations, {
    required bool segmented,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: _rackSurface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _RackEnd(),
              for (final column in columns) ...[
                if (column != columns.first) const SizedBox(width: _cellGap),
                Expanded(
                  child: SizedBox(
                    height: 42,
                    child: _tile(locations[(row, column)]),
                  ),
                ),
              ],
              const _RackEnd(),
            ],
          ),
          if (segmented)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 1),
              child: Text(
                'Ряд $row · Полки ${columns.first}–${columns.last}',
                style: const TextStyle(color: secondaryText, fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }

  Widget? _tile(WarehouseCell? cell) {
    if (cell == null) return null;
    return _CellTile(
      cell: cell,
      selected: cell.address == selectedAddress,
      quantity: matches[cell.address],
      onTap: () => onSelect(cell.address),
    );
  }
}

class _CellTile extends StatelessWidget {
  const _CellTile({
    required this.cell,
    required this.selected,
    required this.quantity,
    required this.onTap,
  });

  final WarehouseCell cell;
  final bool selected;
  final int? quantity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = cell.occupied ? _occupied : _free;
    final foreground = cell.occupied ? primaryText : onAccent;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
      side: BorderSide(
        color: quantity != null
            ? teal
            : selected
            ? primaryText
            : fill,
        width: quantity != null || selected ? 2 : 1,
      ),
    );
    return Tooltip(
      message: '${cell.address} · ${cell.occupied ? 'Занята' : 'Свободна'}',
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: fill,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        cell.address,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (quantity case final count?)
                        Text(
                          '$count шт.',
                          style: TextStyle(
                            color: cell.occupied ? teal : onAccent,
                            fontSize: 10,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RackEnd extends StatelessWidget {
  const _RackEnd();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(horizontal: 2),
    child: CustomPaint(size: Size(8, 34), painter: _RackHatch()),
  );
}

class _RackHatch extends CustomPainter {
  const _RackHatch();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final line = Paint()..color = const Color(0xff50545a);
    for (var y = 0.0; y < size.height + size.width; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y - size.width), line);
    }
  }

  @override
  bool shouldRepaint(_RackHatch oldDelegate) => false;
}

class _FloorGrid extends CustomPainter {
  const _FloorGrid();

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = const Color(0xff2b2e32);
    for (var x = 9.0; x < size.width; x += 16) {
      for (var y = 9.0; y < size.height; y += 16) {
        canvas.drawCircle(Offset(x, y), 0.8, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_FloorGrid oldDelegate) => false;
}
