import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'warehouse.dart';

const mapBorder = Color(0xffdfe5ec);
const secondaryText = Color(0xff536478);
const accent = Color(0xff1859d1);
const occupiedColor = Color(0xffe6f4f1);
const matchColor = Color(0xfffff0c8);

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            _Legend('Свободна', Color(0xfff0f3f7)),
            _Legend('Занята', occupiedColor),
            _Legend('Найден товар', matchColor),
          ],
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 660 && keys.length > 1
                ? 2
                : 1;
            final zoneWidth =
                (constraints.maxWidth - 16 * (columns - 1)) / columns;
            return Wrap(
              spacing: 16,
              runSpacing: 16,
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
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: mapBorder),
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
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xfff8fafc),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: mapBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Зона $zone',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '${cells.length} ячеек',
                style: const TextStyle(color: secondaryText, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final cellWidth = math.max(
                70.0,
                (constraints.maxWidth - (columns.length - 1) * 6) /
                    columns.length,
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  children: [
                    for (final row in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            for (final column in columns)
                              Padding(
                                padding: EdgeInsets.only(
                                  right: column == columns.last ? 0 : 6,
                                ),
                                child: SizedBox(
                                  width: cellWidth,
                                  height: 57,
                                  child: _tile(locations[(row, column)]),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              );
            },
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
    final color = quantity != null
        ? matchColor
        : cell.occupied
        ? occupiedColor
        : const Color(0xfff0f3f7);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: BorderSide(
        color: selected ? accent : mapBorder,
        width: selected ? 2 : 1,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: color,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                cell.address,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : null,
                  fontSize: 12,
                ),
              ),
              Text(
                quantity != null
                    ? '$quantity шт.'
                    : cell.occupied
                    ? 'Занята'
                    : 'Свободна',
                style: const TextStyle(color: secondaryText, fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
