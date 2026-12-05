import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'warehouse.dart';
import 'warehouse_api.dart';

class TaskDetails extends StatelessWidget {
  const TaskDetails({
    super.key,
    required this.task,
    this.completedAt,
    required this.demo,
    required this.onDemoCompleted,
    required this.onOpenCell,
  });

  final WarehouseTask task;
  final DateTime? completedAt;
  final DemoWarehouseApi? demo;
  final ValueChanged<WarehouseTask> onDemoCompleted;
  final ValueChanged<String> onOpenCell;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Задание ${task.id}', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text('${task.type.label} · ${task.statusLabel}'),
      if (task.employee case final employee?) ...[
        Text('Исполнитель · ${employee.label}'),
        Text('ID исполнителя · ${employee.id}'),
      ],
      if (task.startedAt case final started?)
        Text(
          'Взято в работу · ${_completionLabel(context, started.toLocal())}',
        ),
      if (task.isDone && completedAt != null)
        Text(
          'Выполнено · ${_completionLabel(context, completedAt!.toLocal())}',
        ),
      if (task.isDone)
        Text('Выполнено за · ${_durationLabel(task.startedAt, completedAt)}'),
      const SizedBox(height: 12),
      Text(
        task.productName,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      Text('План: ${task.plannedQuantity} шт.'),
      if (task.actualQuantity case final quantity?) Text('Факт: $quantity шт.'),
      const SizedBox(height: 8),
      if (task.from case final address?)
        TextButton(
          onPressed: () => onOpenCell(address),
          child: Text('Откуда: $address'),
        ),
      if (task.to case final address?)
        TextButton(
          onPressed: () => onOpenCell(address),
          child: Text('Куда: $address'),
        ),
      if (demo case final api?) ...[
        const Divider(height: 24),
        if (task.isOpen)
          OutlinedButton(
            onPressed: () async {
              final completed = await showDialog<WarehouseTask>(
                context: context,
                builder: (_) => _DemoCompletionDialog(api: api, task: task),
              );
              if (completed != null) onDemoCompleted(completed);
            },
            child: const Text('Имитировать выполнение'),
          )
        else if (task.isDone)
          OutlinedButton(
            onPressed: () {
              try {
                api.completeDemoTask(
                  task.id,
                  task.actualQuantity ?? task.plannedQuantity,
                );
              } on WarehouseApiException catch (error) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(error.message)));
              }
            },
            child: const Text('Проверить повторное подтверждение'),
          ),
      ],
    ],
  );
}

String _completionLabel(BuildContext context, DateTime time) {
  final locale = MaterialLocalizations.of(context);
  final day = locale.formatCompactDate(time);
  final clock = locale.formatTimeOfDay(
    TimeOfDay.fromDateTime(time),
    alwaysUse24HourFormat: true,
  );
  return '$day $clock';
}

String _durationLabel(DateTime? startedAt, DateTime? completedAt) {
  if (startedAt == null) return 'Время начала не зафиксировано';
  if (completedAt == null || completedAt.isBefore(startedAt)) {
    return 'Время выполнения недоступно';
  }
  final duration = completedAt.difference(startedAt);
  return [
    if (duration.inHours > 0) '${duration.inHours} ч',
    if (duration.inMinutes % 60 > 0) '${duration.inMinutes % 60} мин',
    if (duration.inSeconds % 60 > 0 || duration.inMinutes == 0)
      '${duration.inSeconds % 60} с',
  ].join(' ');
}

class _DemoCompletionDialog extends StatefulWidget {
  const _DemoCompletionDialog({required this.api, required this.task});

  final DemoWarehouseApi api;
  final WarehouseTask task;

  @override
  State<_DemoCompletionDialog> createState() => _DemoCompletionDialogState();
}

class _DemoCompletionDialogState extends State<_DemoCompletionDialog> {
  late final _quantity = TextEditingController(
    text: widget.task.plannedQuantity.toString(),
  );
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    _code.dispose();
    super.dispose();
  }

  void _confirm() {
    try {
      final result = widget.api.completeDemoTask(
        widget.task.id,
        int.tryParse(_quantity.text) ?? 0,
        code: _code.text.trim(),
      );
      Navigator.pop(context, result);
    } on WarehouseApiException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Выполнение в деморежиме'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _quantity,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Фактическое количество',
              ),
            ),
            if (widget.task.type == OperationType.pick) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _code,
                decoration: InputDecoration(
                  labelText: 'Тестовый код товара',
                  helperText:
                      'Код для этого товара: ${widget.api.demoCode(widget.task.productId)}',
                ),
              ),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Закрыть'),
      ),
      FilledButton(
        onPressed: _confirm,
        child: const Text('Подтвердить в деморежиме'),
      ),
    ],
  );
}
