import 'package:flutter/material.dart';

import 'warehouse_simulation.dart';
import 'placement_planner.dart';
import 'ui_kit/warehouse_theme.dart';

class WarehouseSimulationScreen extends StatefulWidget {
  const WarehouseSimulationScreen({super.key});

  static void open(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const WarehouseSimulationScreen(),
      ),
    );
  }

  @override
  State<WarehouseSimulationScreen> createState() =>
      _WarehouseSimulationScreenState();
}

class _WarehouseSimulationScreenState extends State<WarehouseSimulationScreen> {
  var _scenario = SimulationScenario.consolidation;
  var _firstQuantity = 5;
  var _step = 0;
  bool _singleUnits = false;
  bool _equipment = true;
  late var _runs = _makeRuns();

  List<WarehouseSimulation> _makeRuns() => [
    for (final strategy in PlacementStrategy.values)
      WarehouseSimulation(strategy, _scenario.cells),
  ];

  void _restart() {
    _step = 0;
    _runs = _makeRuns();
  }

  @override
  Widget build(BuildContext context) {
    final events = _scenario.events(_firstQuantity, singleUnits: _singleUnits);
    final elevated = _scenario == SimulationScenario.height;
    final orders = <PickDemand>[
      if (elevated)
        for (var i = 0; i < (_singleUnits ? 12 : 1); i++)
          (quantity: _singleUnits ? 1 : 12, address: null),
    ];
    final finished = _step == events.length;
    void advance({bool finish = false}) {
      setState(() {
        do {
          for (final run in _runs) {
            run.advance(
              events[_step],
              orders: orders,
              equipment: !elevated || _equipment,
            );
          }
          _step++;
        } while (finish && _step < events.length);
      });
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Виртуальный склад')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Симуляция на тестовых данных. Одна ячейка хранит один товар.'),
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              DropdownMenu<SimulationScenario>(
                label: const Text('Сценарий'),
                initialSelection: _scenario,
                requestFocusOnTap: false,
                dropdownMenuEntries: [
                  for (final scenario in SimulationScenario.values)
                    DropdownMenuEntry(value: scenario, label: scenario.label),
                ],
                onSelected: (scenario) {
                  if (scenario == null || scenario == _scenario) return;
                  setState(() {
                    _scenario = scenario;
                    _firstQuantity = scenario == SimulationScenario.height
                        ? 12
                        : 5;
                    _restart();
                  });
                },
              ),
              DropdownMenu<int>(
                key: ValueKey(_scenario),
                label: const Text('Клавиатур в поставке'),
                initialSelection: _firstQuantity,
                requestFocusOnTap: false,
                dropdownMenuEntries: [
                  for (var quantity = 1; quantity <= 20; quantity++)
                    DropdownMenuEntry(value: quantity, label: '$quantity шт.'),
                ],
                onSelected: (quantity) {
                  if (quantity == null || quantity == _firstQuantity) return;
                  setState(() {
                    _firstQuantity = quantity;
                    _restart();
                  });
                },
              ),
            ],
          ),
          if (elevated) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('1 заказ × 12 шт.'),
                  selected: !_singleUnits,
                  onSelected: (_) => setState(() {
                    _singleUnits = false;
                    _restart();
                  }),
                ),
                ChoiceChip(
                  label: const Text('12 заказов × 1 шт.'),
                  selected: _singleUnits,
                  onSelected: (_) => setState(() {
                    _singleUnits = true;
                    _restart();
                  }),
                ),
                FilterChip(
                  label: const Text('Техника доступна'),
                  selected: _equipment,
                  onSelected: (value) => setState(() {
                    _equipment = value;
                    _restart();
                  }),
                ),
              ],
            ),
            Text(
              'Эти заказы уже открыты при поступлении партии. Верхняя полка доступна только с техникой.',
            ),
          ],
          const SizedBox(height: 20),
          Text(
            finished ? 'Смена завершена' : events[_step].label,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: finished ? null : () => advance(),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Следующее событие'),
              ),
              TextButton(
                onPressed: finished ? null : () => advance(finish: true),
                child: const Text('До конца смены'),
              ),
              OutlinedButton.icon(
                onPressed: _step == 0 ? null : () => setState(_restart),
                icon: const Icon(Icons.replay),
                label: const Text('С начала'),
              ),
              Text('События · $_step из ${events.length}'),
            ],
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final boards = [
                for (final run in _runs)
                  _SimulationBoard(run: run, step: _step),
              ];
              final columns = constraints.maxWidth >= 1000
                  ? 3
                  : constraints.maxWidth >= 690
                  ? 2
                  : 1;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final board in boards)
                    SizedBox(
                      width:
                          (constraints.maxWidth - 12 * (columns - 1)) / columns,
                      child: board,
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            'Посещение — один адрес за одно выполненное событие. '
            'Правило отбора общее для всех стратегий. '
            'При нехватке товара или места событие пропускается целиком.',
            style: TextStyle(color: context.colors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _SimulationBoard extends StatelessWidget {
  const _SimulationBoard({required this.run, required this.step});

  final WarehouseSimulation run;
  final int step;

  @override
  Widget build(BuildContext context) {
    final last = run.lastStep;
    final cells = run.cells;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border.all(color: context.colors.border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            run.strategy.label,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              Text('Посещения · ${run.visits}'),
              Text('Выполнено · ${run.completed}/$step'),
              Text('Обращения к верхним полкам · ${run.highVisits}'),
              Text('Поставок разделено · ${run.splits}'),
              Text('Пустых ячеек · ${run.emptyCells}'),
            ],
          ),
          const SizedBox(height: 14),
          for (var start = 0; start < cells.length; start += 3)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  for (final cell in cells.skip(start).take(3))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _CellTile(
                          cell: cell,
                          visit: last?.visits
                              .where((visit) => visit.address == cell.address)
                              .firstOrNull,
                          isPutaway: last?.event.isPutaway ?? false,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          if (run.lastAdvice case final advice?)
            Text(
              'План на открытые заказы: посещений ${advice.visits}, из них наверху ${advice.highVisits}, отборов из резерва ${advice.reservePicks}. Невыполнимых заказов: ${advice.missed}. ${advice.comparison}',
            ),
          if (last == null)
            Text(
              'Начальные остатки',
              style: TextStyle(color: context.colors.textSecondary),
            )
          else ...[
            Text(
              last.event.label,
              style: TextStyle(color: context.colors.textSecondary),
            ),
            Text(
              last.completed
                  ? last.visits
                        .map(
                          (visit) => '${visit.address} · ${visit.quantity} шт.',
                        )
                        .join('   /   ')
                  : 'Пропущено · ${last.event.isPutaway ? 'места не хватает на' : 'не хватает'} ${last.shortage} шт.',
              style: TextStyle(
                color: last.completed
                    ? context.colors.success
                    : context.colors.warning,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CellTile extends StatelessWidget {
  const _CellTile({
    required this.cell,
    required this.visit,
    required this.isPutaway,
  });

  final SimulationCell cell;
  final SimulationVisit? visit;
  final bool isPutaway;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: visit == null
          ? context.colors.surfaceAlt
          : context.colors.primaryContainer,
      border: Border.all(
        color: visit == null
            ? context.colors.border
            : context.colors.primaryStrong,
      ),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (cell.high)
          Text(
            'Верх · резерв',
            style: TextStyle(color: context.colors.warning, fontSize: 11),
          ),
        Text(cell.address, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(
          cell.product?.label ?? 'Пусто',
          style: TextStyle(color: context.colors.textSecondary),
        ),
        Text('${cell.quantity}/${cell.capacity} шт.'),
        Text(
          visit == null
              ? '—'
              : '${isPutaway ? '+' : '−'}${visit!.quantity} шт.',
          style: TextStyle(
            color: visit == null
                ? context.colors.textSecondary
                : context.colors.primaryStrong,
          ),
        ),
      ],
    ),
  );
}
