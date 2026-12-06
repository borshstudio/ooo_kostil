import 'package:flutter/material.dart';

import 'warehouse.dart';
import 'warehouse_design.dart';

class TaskList extends StatelessWidget {
  const TaskList({
    super.key,
    required this.stage,
    required this.tasks,
    required this.demo,
    required this.shiftActive,
    required this.loading,
    required this.error,
    required this.pending,
    required this.refresh,
    required this.open,
  });

  final OrderStage stage;
  final List<WarehouseTask> tasks;
  final bool demo;
  final bool shiftActive;
  final bool loading;
  final String? error;
  final Map<String, ConfirmationAttempt> pending;
  final Future<void> Function() refresh;
  final ValueChanged<WarehouseTask> open;

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: refresh,
    child: ListView.builder(
      key: PageStorageKey(stage),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      itemCount: tasks.length + 1,
      itemBuilder: (context, index) {
        if (index != 0) {
          final task = tasks[index - 1];
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: WarehouseTaskCard(
              task: task,
              stage: stage,
              pending: pending.containsKey(task.id),
              open: () => open(task),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                WarehouseBadge(stage, label: '${tasks.length}'),
                if (demo)
                  const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Text('Деморежим', style: TextStyle(color: wmsMuted)),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: 'Обновить',
                  onPressed: loading ? null : refresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (loading) const LinearProgressIndicator(),
            if (!shiftActive)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Нажмите «+», чтобы начать смену.',
                  style: TextStyle(color: wmsMuted),
                ),
              ),
            if (error case final message?)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (tasks.isEmpty && !loading && error == null)
              WarehouseSurface(
                padding: const EdgeInsets.all(24),
                child: Text(
                  switch (stage) {
                    OrderStage.active => 'Нет активных заказов',
                    OrderStage.fresh => 'Нет новых заказов',
                    OrderStage.done => 'Нет выполненных заказов',
                  },
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: wmsMuted),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class WarehouseTaskCard extends StatelessWidget {
  const WarehouseTaskCard({
    super.key,
    required this.task,
    required this.stage,
    required this.pending,
    required this.open,
  });

  final WarehouseTask task;
  final OrderStage stage;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = theme.textTheme.bodySmall?.copyWith(color: wmsMuted);
    final address = task.from ?? task.to;
    final zone = address?.split('-').first;
    return WarehouseSurface(
      onTap: open,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${task.type.label} · №${task.id}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: caption,
                ),
              ),
              const SizedBox(width: 8),
              WarehouseBadge(stage),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            task.productName,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text('${task.actualQty ?? task.plannedQty} шт.', style: caption),
              if (stage != OrderStage.done)
                Text(
                  'Приоритет: ${task.priorityLabel}',
                  style: task.urgent
                      ? caption?.copyWith(color: wmsAccent)
                      : caption,
                ),
            ],
          ),
          if (pending)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Ожидает проверки результата',
                style: TextStyle(color: wmsAccent),
              ),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 9),
            child: Divider(),
          ),
          Row(
            children: [
              Expanded(child: Text(task.route, style: caption)),
              if (zone != null) Text('Зона $zone', style: caption),
            ],
          ),
        ],
      ),
    );
  }
}
