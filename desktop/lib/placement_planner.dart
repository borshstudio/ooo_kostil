import 'dart:math';

/// Stock is for the requested SKU. Room accounts for all goods and inbound work.
class PlacementSlot {
  const PlacementSlot(
    this.address, {
    required this.stock,
    required this.room,
    this.high = false,
    this.pickFace = true,
    this.empty = false,
  });
  final String address;
  final int stock, room;
  final bool high, pickFace, empty;
}

typedef PickDemand = ({int quantity, String? address});
typedef Allocation = ({String address, int quantity});

class PlacementAdvice {
  PlacementAdvice(
    this.moves,
    this.missed,
    this.visits,
    this.highVisits,
    this.reservePicks,
    this.openedFaces,
    this.opened,
    this.newSkuLocations,
  );
  final List<Allocation> moves;
  final int missed,
      visits,
      highVisits,
      reservePicks,
      openedFaces,
      opened,
      newSkuLocations;
  PlacementAdvice? alternative;

  String get comparison {
    final other = alternative;
    if (other == null) return 'Нашёлся один допустимый вариант.';
    final addresses = other.moves.map((m) => m.address).join(' + ');
    if (missed < other.missed) {
      return 'По сравнению с $addresses удастся выполнить ещё ${other.missed - missed} заданий.';
    }
    if (effort < other.effort) {
      return 'Альтернатива $addresses: посещений ${other.visits}, наверху ${other.highVisits}, отборов из резерва ${other.reservePicks}.';
    }
    if (openedFaces < other.openedFaces) {
      return 'В зоне отбора сохранится больше пустых ячеек, чем при размещении в $addresses.';
    }
    if (newSkuLocations < other.newSkuLocations) {
      return 'Товар останется на меньшем числе адресов, чем при размещении в $addresses.';
    }
    if (opened < other.opened) {
      return 'Сохранится больше пустых ячеек, чем при размещении в $addresses.';
    }
    if (highVisits < other.highVisits) {
      return 'Обращений к верхним полкам меньше, чем при размещении в $addresses.';
    }
    return 'Вариант $addresses даёт такую же оценку.';
  }

  int get effort => visits + highVisits + reservePicks;

  int compareTo(PlacementAdvice other) {
    final left = [
      missed,
      effort,
      openedFaces,
      newSkuLocations,
      opened,
      highVisits,
    ];
    final right = [
      other.missed,
      other.effort,
      other.openedFaces,
      other.newSkuLocations,
      other.opened,
      other.highVisits,
    ];
    for (var i = 0; i < left.length; i++) {
      final result = left[i].compareTo(right[i]);
      if (result != 0) return result;
    }
    return 0;
  }
}

/// One picking rule for evaluating a placement and executing a simulated pick.
List<Allocation> planPick(
  List<PlacementSlot> slots,
  Map<String, int> stock,
  PickDemand demand,
) {
  final candidates = slots
      .where(
        (s) =>
            (stock[s.address] ?? 0) > 0 &&
            (demand.address == null || demand.address == s.address),
      )
      .toList();
  int priority(PlacementSlot slot) {
    final enough = stock[slot.address]! >= demand.quantity;
    return (enough ? 0 : 4) + (slot.high ? 2 : 0) + (slot.pickFace ? 0 : 1);
  }

  candidates.sort((a, b) {
    final rank = priority(a).compareTo(priority(b));
    if (rank != 0) return rank;
    final size = stock[b.address]!.compareTo(stock[a.address]!);
    return size == 0 ? a.address.compareTo(b.address) : size;
  });
  var left = demand.quantity;
  final moves = <Allocation>[];
  for (final slot in candidates) {
    final take = min(left, stock[slot.address]!);
    moves.add((address: slot.address, quantity: take));
    left -= take;
    if (left == 0) return moves;
  }
  return [];
}

PlacementAdvice? recommendPlacement(
  List<PlacementSlot> slots,
  int quantity,
  List<PickDemand> demand, {
  bool allowSplit = true,
  String? fromAddress,
}) {
  if (quantity <= 0) return null;
  final byAddress = {for (final slot in slots) slot.address: slot};
  final source = byAddress[fromAddress];
  if (fromAddress != null && (source == null || source.stock < quantity)) {
    return null;
  }
  final eligible = slots.where((s) => s.room > 0 && s != source).toList()
    ..sort((a, b) {
      final size = b.room.compareTo(a.room);
      return size == 0 ? a.address.compareTo(b.address) : size;
    });
  final accessibleStock = slots
      .where((s) => s.pickFace && !s.high)
      .fold(0, (total, s) => total + s.stock);
  final leavingPickFace = source != null && source.pickFace && !source.high
      ? quantity
      : 0;
  final needed =
      demand.fold(0, (total, d) => total + d.quantity) -
      (accessibleStock - leavingPickFace);
  PlacementAdvice? best;
  PlacementAdvice? second;
  final evaluated = <String>{};
  for (final first in eligible) {
    final maximum = min(first.room, quantity);
    final batches = {
      maximum,
      if (allowSplit && needed > 0 && needed < maximum && first.pickFace)
        needed,
    };
    for (final batch in batches) {
      final moves = <Allocation>[(address: first.address, quantity: batch)];
      var left = quantity - batch;
      if (left > 0 && !allowSplit) continue;
      for (final next in eligible) {
        if (left == 0) break;
        if (next == first) continue;
        final amount = min(left, next.room);
        moves.add((address: next.address, quantity: amount));
        left -= amount;
      }
      if (left != 0) continue;
      final parts = moves.map((m) => '${m.address}=${m.quantity}').toList()
        ..sort();
      if (!evaluated.add(parts.join('|'))) continue;
      final stock = {for (final slot in slots) slot.address: slot.stock};
      if (source != null) stock[source.address] = source.stock - quantity;
      var high = source?.high == true ? 1 : 0,
          reserve = 0,
          visits = moves.length + (source == null ? 0 : 1),
          missed = 0,
          opened = 0,
          faces = 0;
      for (final move in moves) {
        final slot = byAddress[move.address]!;
        stock[slot.address] = stock[slot.address]! + move.quantity;
        if (slot.high) high++;
        if (slot.empty) {
          opened++;
          if (slot.pickFace) faces++;
        }
      }
      for (final order in demand) {
        final picks = planPick(slots, stock, order);
        if (picks.isEmpty) missed++;
        visits += picks.length;
        for (final pick in picks) {
          stock[pick.address] = stock[pick.address]! - pick.quantity;
          final slot = byAddress[pick.address]!;
          if (slot.high) high++;
          if (!slot.pickFace) reserve++;
        }
      }
      final plan = PlacementAdvice(
        moves,
        missed,
        visits,
        high,
        reserve,
        faces,
        opened,
        moves.where((m) => byAddress[m.address]!.stock == 0).length,
      );
      if (best == null || plan.compareTo(best) < 0) {
        second = best;
        best = plan;
      } else if (second == null || plan.compareTo(second) < 0) {
        second = plan;
      }
    }
  }
  best?.alternative = second;
  return best;
}
