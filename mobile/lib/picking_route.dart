import 'dart:collection';
import 'dart:math';

import 'warehouse.dart';

typedef GridPoint = Point<int>;

class WarehouseLayout {
  WarehouseLayout(List<MapCell> cells) {
    final grouped = <String, List<MapCell>>{};
    for (final cell in cells) {
      (grouped[cell.zone] ??= []).add(cell);
    }

    var left = 1;
    var maxRows = 1;
    for (final zone in grouped.keys.toList()..sort()) {
      final zoneCells = grouped[zone]!;
      final rows = zoneCells.map((cell) => cell.row).toSet().toList()..sort();
      final columns = zoneCells.map((cell) => cell.column).toSet().toList()
        ..sort();
      final columnIndex = {for (final (i, col) in columns.indexed) col: i};
      maxRows = max(maxRows, rows.length);
      for (final (index, row) in rows.indexed) {
        final y = index * 2 + 1;
        racks.add((zone: zone, left: left, y: y, width: columns.length));
        for (var x = left; x < left + columns.length; x++) {
          _shelves.add(Point(x, y));
        }
        for (final cell in zoneCells.where((cell) => cell.row == row)) {
          tiles[cell.address] = (
            cell: cell,
            point: Point(left + columnIndex[cell.column]!, y),
          );
        }
      }
      left += columns.length + 1;
    }
    width = max(3, left);
    height = maxRows * 2 + 1;
    restArea = Point(0, height - 1);
  }

  final tiles = <String, ({MapCell cell, GridPoint point})>{};
  final racks = <({String zone, int left, int y, int width})>[];
  final _shelves = <GridPoint>{};
  late final int width;
  late final int height;
  late final GridPoint restArea;

  GridPoint? access(String address) {
    final point = tiles[address]?.point;
    return point == null ? null : Point(point.x, point.y + 1);
  }

  bool isAisle(GridPoint point) =>
      point.x >= 0 &&
      point.x < width &&
      point.y >= 0 &&
      point.y < height &&
      !_shelves.contains(point);

  Map<GridPoint, GridPoint> _walk(GridPoint start) {
    final queue = Queue<GridPoint>()..add(start);
    final previous = <GridPoint, GridPoint>{start: start};
    while (queue.isNotEmpty) {
      final point = queue.removeFirst();
      for (final delta in const [
        Point(1, 0),
        Point(0, -1),
        Point(-1, 0),
        Point(0, 1),
      ]) {
        final next = point + delta;
        if (isAisle(next) && !previous.containsKey(next)) {
          previous[next] = point;
          queue.add(next);
        }
      }
    }
    return previous;
  }

  List<GridPoint> _path(Map<GridPoint, GridPoint> previous, GridPoint to) {
    final reversed = [to];
    while (previous[reversed.last] != reversed.last) {
      reversed.add(previous[reversed.last]!);
    }
    return reversed.reversed.toList();
  }

  PickingRoute plan(Iterable<String> addresses, {String? fromAddress}) {
    final origin = fromAddress == null ? null : access(fromAddress);
    final start = origin ?? restArea;
    final startAddress = origin == null ? null : fromAddress;
    final stops = addresses.toSet().where(tiles.containsKey).toList()..sort();
    if (stops.isEmpty) return PickingRoute([], [start], 0);

    final points = [start, for (final address in stops) access(address)!];
    final walks = [for (final point in points) _walk(point)];
    final distances = [
      for (final walk in walks)
        [for (final point in points) _path(walk, point).length - 1],
    ];
    final order = stops.length <= 12
        ? _shortestOrder(distances)
        : _improvedGreedyOrder(distances);
    final path = [start];
    final orderedStops = <({String address, GridPoint point})>[];
    var previous = 0;
    for (final index in order) {
      path.addAll(_path(walks[previous], points[index]).skip(1));
      orderedStops.add((address: stops[index - 1], point: points[index]));
      previous = index;
    }
    return PickingRoute(
      orderedStops,
      path,
      path.length - 1,
      startAddress: startAddress,
    );
  }
}

class PickingRoute {
  const PickingRoute(this.stops, this.path, this.steps, {this.startAddress});
  final List<({String address, GridPoint point})> stops;
  final List<GridPoint> path;
  final int steps;
  final String? startAddress;
}

List<int> _shortestOrder(List<List<int>> distances) {
  final count = distances.length - 1;
  final width = count + 1;
  final all = (1 << count) - 1;
  final costs = List<int>.filled((all + 1) * width, -1);
  final choices = List<int>.filled(costs.length, 0);

  int cost(int current, int remaining) {
    if (remaining == 0) return 0;
    final state = remaining * width + current;
    if (costs[state] >= 0) return costs[state];
    var best = 1 << 30;
    for (var next = 1; next <= count; next++) {
      final bit = 1 << (next - 1);
      if (remaining & bit == 0) continue;
      final candidate = distances[current][next] + cost(next, remaining ^ bit);
      if (candidate < best) {
        best = candidate;
        choices[state] = next;
      }
    }
    return costs[state] = best;
  }

  cost(0, all);
  final order = <int>[];
  var current = 0;
  var remaining = all;
  while (remaining != 0) {
    current = choices[remaining * width + current];
    order.add(current);
    remaining ^= 1 << (current - 1);
  }
  return order;
}

List<int> _improvedGreedyOrder(List<List<int>> distances) {
  final remaining = {
    for (var index = 1; index < distances.length; index++) index,
  };
  final order = [0];
  while (remaining.isNotEmpty) {
    final row = distances[order.last];
    final next = remaining.reduce((a, b) => row[a] <= row[b] ? a : b);
    order.add(next);
    remaining.remove(next);
  }
  // Reverse a segment when its two boundary edges shorten the open route.
  var changed = true;
  while (changed) {
    changed = false;
    for (var left = 1; left < order.length - 1; left++) {
      for (var right = left + 1; right < order.length; right++) {
        final before = order[left - 1];
        final first = order[left];
        final last = order[right];
        var gain = distances[before][first] - distances[before][last];
        if (right + 1 < order.length) {
          final after = order[right + 1];
          gain += distances[last][after] - distances[first][after];
        }
        if (gain > 0) {
          order.setRange(
            left,
            right + 1,
            order.sublist(left, right + 1).reversed,
          );
          changed = true;
        }
      }
    }
  }
  return order.sublist(1);
}
