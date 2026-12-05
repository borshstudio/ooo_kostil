import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'warehouse.dart';
import 'ui_kit/warehouse_theme.dart';

const _cellGap = OperatorStyle.mapCellGap;
const _minCellWidth = 72.0;

class WarehouseMap extends StatelessWidget {
  const WarehouseMap({
    super.key,
    required this.cells,
    required this.selectedAddress,
    required this.matches,
    required this.onSelect,
    this.contents = const {},
    this.deltas = const {},
  });

  final List<WarehouseCell> cells;
  final String? selectedAddress;
  final Map<String, int> matches;
  final ValueChanged<String> onSelect;
  final Map<String, List<CellItem>> contents;
  final Map<String, int> deltas;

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
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            _Legend(
              'Свободна',
              context.colors.surfaceAlt,
              context.colors.surfaceAlt,
            ),
            _Legend(
              'Занята',
              context.colors.primaryContainer,
              context.colors.primaryContainer,
            ),
            _Legend(
              'Найден товар',
              context.colors.warningBg,
              context.colors.warning,
            ),
          ],
        ),
        const SizedBox(height: 14),
        DecoratedBox(
          decoration: BoxDecoration(
            color: OperatorStyle.sidebar(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.colors.border),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: CustomPaint(
              painter: _FloorGrid(context.colors.border),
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
                              contents: contents,
                              deltas: deltas,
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
      Text(
        label,
        style: TextStyle(color: context.colors.textSecondary, fontSize: 12),
      ),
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
    required this.contents,
    required this.deltas,
  });

  final String zone;
  final List<WarehouseCell> cells;
  final String? selectedAddress;
  final Map<String, int> matches;
  final ValueChanged<String> onSelect;
  final Map<String, List<CellItem>> contents;
  final Map<String, int> deltas;

  @override
  Widget build(BuildContext context) {
    final rows = List.generate(
      cells.map((cell) => cell.row).reduce(math.max),
      (i) => i + 1,
    );
    final columns = List.generate(
      cells.map((cell) => cell.column).reduce(math.max),
      (i) => i + 1,
    );
    final locations = {for (final cell in cells) (cell.row, cell.column): cell};
    final occupied = cells.where((cell) => cell.occupied).length;
    final fraction = occupied / cells.length;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OperatorStyle.sector(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.border),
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
                style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: fraction,
            minHeight: 4,
            color: context.colors.textSecondary,
            backgroundColor: context.colors.surfaceAlt,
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
                        context,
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
    BuildContext context,
    int row,
    List<int> columns,
    Map<(int, int), WarehouseCell> locations, {
    required bool segmented,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: context.colors.surfaceAlt,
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
                    height: OperatorStyle.mapCellHeight,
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
                style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 10,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget? _tile(WarehouseCell? cell) {
    if (cell == null) return null;
    return RepaintBoundary(
      child: _CellTile(
        cell: cell,
        selected: cell.address == selectedAddress,
        quantity: matches[cell.address],
        items: contents[cell.address],
        delta: deltas[cell.address],
        onTap: () => onSelect(cell.address),
      ),
    );
  }
}

class _CellTile extends StatelessWidget {
  const _CellTile({
    required this.cell,
    required this.selected,
    required this.quantity,
    required this.items,
    required this.delta,
    required this.onTap,
  });

  final WarehouseCell cell;
  final bool selected;
  final int? quantity;
  final List<CellItem>? items;
  final int? delta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = selected
        ? OperatorStyle.selectedCell(context)
        : quantity != null
        ? context.colors.warningBg
        : OperatorStyle.cell(context, occupied: cell.occupied);
    final foreground = selected
        ? OperatorStyle.selectedCellText(context)
        : context.colors.text;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(7),
      side: BorderSide(
        color: selected
            ? context.colors.text
            : quantity != null
            ? context.colors.warning
            : cell.occupied || delta != null
            ? context.colors.primaryStrong
            : context.colors.border,
        width: selected
            ? 3
            : quantity != null || delta != null
            ? 2
            : 1,
      ),
    );
    final total = items?.fold(0, (sum, item) => sum + item.quantity);
    final count = quantity ?? total;
    final positions = items?.length ?? 0;
    final status = cell.occupied ? 'занята' : 'пуста';
    final label =
        'Ячейка ${cell.address}, $status${count == null ? '' : ', $count шт.'}';
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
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
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (quantity != null)
                            Icon(
                              Icons.search_rounded,
                              size: 12,
                              color: selected
                                  ? foreground
                                  : context.colors.warning,
                            ),
                          Text(
                            switch (count) {
                              null => '…',
                              0 => '—',
                              _ when quantity != null => '$count шт.',
                              _ when positions > 1 =>
                                '$count · $positions тов.',
                              _ => '$count',
                            },
                            style: TextStyle(
                              color: foreground,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (delta case final value?)
                        Text(
                          value > 0 ? '+$value' : '−${-value}',
                          style: TextStyle(
                            color: selected
                                ? foreground
                                : value > 0
                                ? context.colors.success
                                : context.colors.danger,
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 2),
    child: CustomPaint(
      size: const Size(8, 34),
      painter: _RackHatch(context.colors.borderStrong),
    ),
  );
}

class _RackHatch extends CustomPainter {
  const _RackHatch(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final line = Paint()..color = color;
    for (var y = 0.0; y < size.height + size.width; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y - size.width), line);
    }
  }

  @override
  bool shouldRepaint(_RackHatch oldDelegate) => color != oldDelegate.color;
}

class _FloorGrid extends CustomPainter {
  const _FloorGrid(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = color;
    for (var x = 9.0; x < size.width; x += 16) {
      for (var y = 9.0; y < size.height; y += 16) {
        canvas.drawCircle(Offset(x, y), 0.8, dot);
      }
    }
  }

  @override
  bool shouldRepaint(_FloorGrid oldDelegate) => color != oldDelegate.color;
}
