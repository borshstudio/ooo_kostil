import 'dart:math';

import 'package:flutter/material.dart';

import 'task_list.dart';
import 'warehouse.dart';
import 'warehouse_design.dart';

class WarehouseProfile extends StatelessWidget {
  const WarehouseProfile({
    super.key,
    required this.username,
    required this.shiftActive,
    required this.history,
    required this.historyAvailable,
    required this.loading,
    required this.error,
    required this.refresh,
    required this.openTask,
    required this.signOut,
  });

  final String username;
  final bool shiftActive;
  final List<WarehouseTask> history;
  final bool historyAvailable;
  final bool loading;
  final String? error;
  final Future<void> Function() refresh;
  final ValueChanged<WarehouseTask> openTask;
  final VoidCallback signOut;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView.builder(
            key: const PageStorageKey('warehouse-profile'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            itemCount: history.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) return _summary(context);
              final task = history[index - 1];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: WarehouseTaskCard(
                  task: task,
                  stage: OrderStage.done,
                  pending: false,
                  open: () => openTask(task),
                ),
              );
            },
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: signOut,
            icon: const Icon(Icons.logout),
            label: const Text('Выйти из аккаунта'),
          ),
        ),
      ),
    ],
  );

  Widget _summary(BuildContext context) {
    final title = Theme.of(context).textTheme.titleMedium;
    final name = username.trim().isEmpty ? 'Кладовщик' : username.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WarehouseSurface(
          child: Row(
            children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: const Color(0xFF38211B),
                foregroundColor: wmsAccent,
                child: Text(name.characters.first.toUpperCase(), style: title),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: title),
                    Text(
                      shiftActive ? 'Смена активна' : 'Смена не начата',
                      style: TextStyle(
                        color: shiftActive ? wmsGreen : wmsMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (historyAvailable) ...[
          const SizedBox(height: 12),
          WarehouseSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Статистика склада', style: title),
                const SizedBox(height: 12),
                _OperationsChart(
                  label: 'Количество заказов',
                  values: _totals((_) => 1),
                ),
                const SizedBox(height: 14),
                _OperationsChart(
                  label: 'Обработано единиц товара',
                  values: _totals((task) => task.actualQty ?? 0),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Text('Выполненные заказы', style: title)),
            IconButton(
              tooltip: 'Обновить историю',
              onPressed: loading ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'Общая история склада',
            style: TextStyle(color: wmsMuted),
          ),
        ),
        if (loading) const LinearProgressIndicator(),
        if (error case final message?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (historyAvailable && history.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Выполненных заказов пока нет',
              style: TextStyle(color: wmsMuted),
            ),
          ),
      ],
    );
  }

  Map<TaskType, int> _totals(int Function(WarehouseTask) value) {
    final totals = {for (final type in TaskType.values) type: 0};
    for (final task in history) {
      totals.update(task.type, (total) => total + value(task));
    }
    return totals;
  }
}

class _OperationsChart extends StatelessWidget {
  const _OperationsChart({required this.label, required this.values});

  final String label;
  final Map<TaskType, int> values;

  @override
  Widget build(BuildContext context) {
    final maximum = values.values.fold(1, max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        for (final item in values.entries)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(item.key.label)),
                    Text('${item.value}'),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: ColoredBox(
                    color: wmsBorder,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(
                        widthFactor: item.value / maximum,
                        child: SizedBox(
                          height: 6,
                          child: ColoredBox(
                            color: switch (item.key) {
                              TaskType.putaway => wmsAccent,
                              TaskType.move => const Color(0xFF86CAF0),
                              TaskType.pick => wmsGreen,
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
