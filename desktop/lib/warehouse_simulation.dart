import 'dart:math';
import 'placement_planner.dart';

enum SimulationProduct {
  keyboard('Клавиатуры'),
  mouse('Мыши'),
  cable('Кабели');

  const SimulationProduct(this.label);
  final String label;
}

enum PlacementStrategy {
  addressOrder('По порядку адресов'),
  sameProductFirst('Сначала к тому же товару'),
  smart('Умное размещение');

  const PlacementStrategy(this.label);
  final String label;
}

class SimulationCell {
  const SimulationCell(
    this.address,
    this.capacity, {
    this.product,
    this.quantity = 0,
    this.high = false,
    this.pickFace = true,
  });

  final String address;
  final int capacity;
  final bool high, pickFace;
  final SimulationProduct? product;
  final int quantity;

  SimulationCell withStock(SimulationProduct product, int quantity) =>
      SimulationCell(
        address,
        capacity,
        product: quantity == 0 ? null : product,
        quantity: quantity,
        high: high,
        pickFace: pickFace,
      );
}

class SimulationEvent {
  const SimulationEvent.putaway(this.product, this.quantity) : isPutaway = true;
  const SimulationEvent.pick(this.product, this.quantity) : isPutaway = false;

  final SimulationProduct product;
  final int quantity;
  final bool isPutaway;

  String get label =>
      '${isPutaway ? 'Поставка' : 'Отбор'} · ${product.label} · $quantity шт.';
}

enum SimulationScenario {
  consolidation(
    'Объединение остатков',
    SimulationCell('A-1-1', 8),
    SimulationCell(
      'A-1-2',
      8,
      product: SimulationProduct.keyboard,
      quantity: 3,
    ),
  ),
  sameAddress(
    'Обе стратегии выбирают один адрес',
    SimulationCell(
      'A-1-1',
      8,
      product: SimulationProduct.keyboard,
      quantity: 3,
    ),
    SimulationCell('A-1-2', 8),
  ),
  tightCell(
    'Мало места рядом с тем же товаром',
    SimulationCell('A-1-1', 8),
    SimulationCell(
      'A-1-2',
      4,
      product: SimulationProduct.keyboard,
      quantity: 3,
    ),
  ),
  height(
    'Верхний резерв и зона отбора',
    SimulationCell(
      'A-1-1',
      24,
      product: SimulationProduct.keyboard,
      quantity: 3,
      high: true,
      pickFace: false,
    ),
    SimulationCell('A-1-2', 9),
  );

  const SimulationScenario(this.label, this.first, this.second);

  final String label;
  final SimulationCell first;
  final SimulationCell second;

  List<SimulationCell> get cells => [
    first,
    second,
    if (this == height)
      const SimulationCell(
        'A-1-3',
        4,
        product: SimulationProduct.mouse,
        quantity: 4,
      )
    else
      const SimulationCell('A-1-3', 4),
    const SimulationCell(
      'A-2-1',
      6,
      product: SimulationProduct.cable,
      quantity: 6,
    ),
    const SimulationCell(
      'A-2-2',
      5,
      product: SimulationProduct.cable,
      quantity: 5,
    ),
    const SimulationCell(
      'A-2-3',
      6,
      product: SimulationProduct.cable,
      quantity: 6,
    ),
  ];

  List<SimulationEvent> events(
    int firstQuantity, {
    bool singleUnits = false,
  }) => [
    SimulationEvent.putaway(SimulationProduct.keyboard, firstQuantity),
    if (this == height) ...[
      for (var i = 0; i < (singleUnits ? 12 : 1); i++)
        SimulationEvent.pick(SimulationProduct.keyboard, singleUnits ? 1 : 12),
    ] else ...[
      const SimulationEvent.putaway(SimulationProduct.mouse, 4),
      const SimulationEvent.pick(SimulationProduct.keyboard, 8),
    ],
  ];
}

typedef SimulationVisit = ({String address, int quantity});

class SimulationStep {
  SimulationStep(this.event, List<SimulationVisit> visits, this.shortage)
    : visits = List.unmodifiable(visits);

  final SimulationEvent event;
  final List<SimulationVisit> visits;
  final int shortage;
  bool get completed => shortage == 0;
}

class WarehouseSimulation {
  WarehouseSimulation(this.strategy, List<SimulationCell> cells)
    : _cells = List.of(cells)..sort((a, b) => a.address.compareTo(b.address));

  final PlacementStrategy strategy;
  final List<SimulationCell> _cells;
  final List<SimulationStep> _steps = [];

  List<SimulationCell> get cells => List.unmodifiable(_cells);
  SimulationStep? get lastStep => _steps.lastOrNull;
  int get visits => _steps.fold(0, (total, step) => total + step.visits.length);
  int get completed => _steps.where((step) => step.completed).length;
  int get splits => _steps
      .where((step) => step.event.isPutaway && step.visits.length > 1)
      .length;
  int get emptyCells => _cells.where((cell) => cell.quantity == 0).length;

  int highVisits = 0;
  PlacementAdvice? lastAdvice;
  void advance(
    SimulationEvent event, {
    List<PickDemand> orders = const [],
    bool equipment = true,
  }) {
    final slots = [
      for (final c in _cells)
        if (!c.high || equipment)
          PlacementSlot(
            c.address,
            stock: c.product == event.product ? c.quantity : 0,
            room: c.product == null || c.product == event.product
                ? c.capacity - c.quantity
                : 0,
            empty: c.quantity == 0,
            high: c.high,
            pickFace: c.pickFace,
          ),
    ];
    final candidates = _cells
        .where((c) => (!c.high || equipment) && _available(c, event) > 0)
        .toList();
    lastAdvice = null;
    List<Allocation>? plan;
    if (!event.isPutaway) {
      plan = planPick(
        slots,
        {for (final s in slots) s.address: s.stock},
        (quantity: event.quantity, address: null),
      );
    } else if (strategy == PlacementStrategy.smart) {
      lastAdvice = recommendPlacement(slots, event.quantity, orders);
      plan = lastAdvice?.moves;
    } else if (strategy == PlacementStrategy.sameProductFirst) {
      candidates.sort((a, b) {
        final byProduct = (a.product == null ? 1 : 0).compareTo(
          b.product == null ? 1 : 0,
        );
        return byProduct == 0 ? a.address.compareTo(b.address) : byProduct;
      });
    }

    final available = candidates.fold(
      0,
      (total, cell) => total + _available(cell, event),
    );
    if (available < event.quantity) {
      _steps.add(SimulationStep(event, [], event.quantity - available));
      return;
    }

    var remaining = event.quantity;
    final visits = <SimulationVisit>[];
    if (plan == null) {
      for (final cell in candidates) {
        final quantity = min(remaining, _available(cell, event));
        visits.add((address: cell.address, quantity: quantity));
        remaining -= quantity;
        if (remaining == 0) break;
      }
    } else {
      visits.addAll(plan);
    }
    for (final visit in visits) {
      final index = _cells.indexWhere((c) => c.address == visit.address);
      final cell = _cells[index];
      _cells[index] = cell.withStock(
        event.product,
        cell.quantity + (event.isPutaway ? visit.quantity : -visit.quantity),
      );
      if (cell.high) highVisits++;
    }
    _steps.add(SimulationStep(event, visits, 0));
  }

  int _available(SimulationCell cell, SimulationEvent event) {
    if (!event.isPutaway) {
      return cell.product == event.product ? cell.quantity : 0;
    }
    return cell.product == null || cell.product == event.product
        ? cell.capacity - cell.quantity
        : 0;
  }
}
