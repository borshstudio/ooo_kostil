import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:uuid/uuid.dart';

import 'demo_warehouse.dart';
import 'warehouse.dart';

class TaskPage extends StatefulWidget {
  const TaskPage({
    super.key,
    required this.task,
    required this.warehouse,
    required this.pending,
    required this.demo,
    this.onResolved,
    this.returnLabel = 'К заданиям',
  });

  final WarehouseTask task;
  final Warehouse warehouse;
  final Map<String, ConfirmationAttempt> pending;
  final bool demo;
  final ValueChanged<WarehouseTask?>? onResolved;
  final String returnLabel;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late WarehouseTask _task =
      widget.pending[widget.task.id]?.task ?? widget.task;
  ConfirmationAttempt? get _attempt => widget.pending[_task.id];

  late final _qty = TextEditingController(
    text: (_attempt?.request.quantity ?? _task.plannedQty).toString(),
  );
  late String? _verifiedCode = _attempt?.request.code;
  late String? _product = _verifiedCode == null ? null : _task.productName;
  bool _busy = false;
  bool _addressChecked = false;
  WarehouseTask? _completed;
  String? _unavailable;
  late String? _error = _attempt?.reconciliationError?.message;
  StockLocation? _alternative;

  Future<void> _scan(String code) async {
    if (_busy || _attempt != null) return;
    setState(() {
      _busy = true;
      _error = null;
      _verifiedCode = null;
      _product = null;
    });
    try {
      final result = await widget.warehouse.scan(_task.id, code);
      if (!mounted) return;
      if (result.id != _task.productId) {
        throw WarehouseError(
          'WRONG_PRODUCT',
          'На этикетке другой товар: ${result.name}.',
        );
      }
      setState(() {
        _product = result.name;
        _verifiedCode = code;
      });
    } on WarehouseError catch (error) {
      if (!mounted) return;
      if (error.code == 'TASK_NOT_FOUND') {
        _markUnavailable(error.message);
      } else if (error.code == 'TASK_ALREADY_COMPLETED') {
        await _readTaskAfterConflict(error);
      } else {
        setState(() => _error = error.message);
      }
    } on Object {
      if (mounted) {
        setState(() => _error = 'Не удалось прочитать ответ проверки.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCamera() async {
    setState(() {
      _error = null;
      _verifiedCode = null;
      _product = null;
    });
    final code = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const _ScanPage()));
    if (mounted && code != null) await _scan(code);
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final task = _task;
    var attempt = _attempt;
    if (attempt == null) {
      final quantity = int.tryParse(_qty.text, radix: 10);
      if (quantity == null || quantity <= 0) {
        setState(() => _error = 'Укажите положительное целое количество.');
        return;
      }
      if (quantity > task.plannedQty) {
        setState(
          () => _error = 'Фактическое количество не может превышать план.',
        );
        return;
      }
      final request = Confirmation(
        key: const Uuid().v4(),
        quantity: quantity,
        from: task.from,
        to: task.to,
        code: _verifiedCode,
      );
      attempt = ConfirmationAttempt(task, request);
      widget.pending[task.id] = attempt;
    }
    final request = attempt.request;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _alternative = null;
    });
    try {
      if (attempt.reconciliationError case final conflict?) {
        await _readTaskAfterConflict(conflict);
      } else {
        final taskDone = await widget.warehouse.confirm(task.id, request);
        if (mounted) _markDone(taskDone);
      }
    } on WarehouseError catch (error) {
      if (mounted) await _handleConfirmError(attempt, error);
    } on Object {
      attempt.outcomeUnknown = true;
      if (mounted) {
        setState(() => _error = 'Не удалось определить итог операции.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleConfirmError(
    ConfirmationAttempt attempt,
    WarehouseError error,
  ) async {
    switch (error.code) {
      case 'TASK_ALREADY_COMPLETED':
      case 'KEY_REUSED':
        attempt.reconciliationError = error;
        await _readTaskAfterConflict(error);
        return;
      case 'TASK_NOT_FOUND':
        _markUnavailable(error.message);
        return;
    }

    if (error.uncertain) attempt.outcomeUnknown = true;
    // An auth or gateway error on a replay cannot settle the earlier request.
    const definitiveRejections = {
      'INVALID_QUANTITY',
      'INVALID_ADDRESS',
      'INVALID_IDEMPOTENCY_KEY',
      'CELL_NOT_FOUND',
      'PRODUCT_NOT_FOUND',
      'UNKNOWN_CODE',
      'WRONG_PRODUCT',
      'INSUFFICIENT_STOCK',
    };
    if (!error.uncertain &&
        (!attempt.outcomeUnknown ||
            definitiveRejections.contains(error.code))) {
      widget.pending.remove(_task.id);
    }
    setState(() {
      _error = error.message;
      if (error.code == 'WRONG_PRODUCT' || error.code == 'UNKNOWN_CODE') {
        _verifiedCode = null;
        _product = null;
      }
    });
    if (error.code == 'INSUFFICIENT_STOCK' && _task.type == TaskType.pick) {
      await _findAlternative(_task, attempt.request.quantity);
    }
  }

  Future<void> _readTaskAfterConflict(WarehouseError conflict) async {
    setState(() => _error = conflict.message);
    try {
      final latest = await widget.warehouse.task(_task.id);
      if (!mounted) return;
      if (latest == null) {
        _markUnavailable(
          '${conflict.message} Задание больше не доступно в 1С.',
        );
      } else if (latest.done) {
        _markDone(latest);
      } else if (conflict.code == 'KEY_REUSED') {
        widget.pending.remove(_task.id);
        setState(() {
          _task = latest;
          _qty.text = latest.plannedQty.toString();
          _verifiedCode = null;
          _product = null;
          _addressChecked = false;
          _error =
              '${conflict.message} Задание открыто в 1С. Сверьте его данные заново.';
        });
      } else {
        setState(
          () => _error =
              '${conflict.message} Состояние задания пока не удалось подтвердить.',
        );
      }
    } on WarehouseError catch (error) {
      if (mounted) {
        setState(() => _error = '${conflict.message} ${error.message}');
      }
    } on Object {
      if (mounted) {
        setState(
          () => _error = '${conflict.message} Не удалось сверить задание с 1С.',
        );
      }
    }
  }

  void _markDone(WarehouseTask task) {
    widget.pending.remove(task.id);
    setState(() => _completed = task);
    widget.onResolved?.call(task);
  }

  void _markUnavailable(String message) {
    widget.pending.remove(_task.id);
    setState(() => _unavailable = message);
    widget.onResolved?.call(null);
  }

  Future<void> _findAlternative(WarehouseTask task, int quantity) async {
    try {
      final locations = await widget.warehouse.stock(task.productId);
      final alternative = locations
          .where(
            (item) => item.address != task.from && item.quantity >= quantity,
          )
          .firstOrNull;
      if (mounted) setState(() => _alternative = alternative);
    } on Object {
      // The confirmation error remains visible if the optional lookup fails.
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final task = _task;
    final pending = _attempt != null;
    final needsReconciliation = _attempt?.reconciliationError != null;
    final isPick = task.type == TaskType.pick;
    final locked = _busy || pending || _completed != null;
    final canConfirm =
        !_busy &&
        (pending || (_addressChecked && (!isPick || _verifiedCode != null)));
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text('Задание №${task.id}')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Text(task.type.label, style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text(task.productName, style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (task.from case final from?) Text('Откуда · $from'),
                    if (task.to case final to?) Text('Куда · $to'),
                    Text('План · ${task.plannedQty} шт.'),
                  ],
                ),
              ),
            ),
            if (_completed case final completed?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Выполнено · ${completed.actualQty} шт.',
                      style: theme.textTheme.titleLarge,
                    ),
                    if (_error case final message?) Text(message),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(widget.returnLabel),
                    ),
                  ],
                ),
              )
            else if (_unavailable case final message?) ...[
              const SizedBox(height: 12),
              Text(message, style: TextStyle(color: theme.colorScheme.error)),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(widget.returnLabel),
              ),
            ] else ...[
              const SizedBox(height: 12),
              if (isPick) ...[
                OutlinedButton.icon(
                  onPressed: locked ? null : _openCamera,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(
                    _product == null
                        ? 'Сканировать товар'
                        : 'Сканировать снова',
                  ),
                ),
                if (_product case final product?)
                  Text(
                    'Код проверен · $product',
                    style: TextStyle(color: theme.colorScheme.primary),
                  ),
                if (widget.demo && !pending)
                  ExpansionTile(
                    key: const ValueKey('demo-scan-codes'),
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Тестовые коды'),
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (label, code) in DemoWarehouse.testCodes(
                            task.productId,
                          ))
                            TextButton(
                              onPressed: locked ? null : () => _scan(code),
                              child: Text(label),
                            ),
                        ],
                      ),
                    ],
                  ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _qty,
                enabled: !locked,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Фактическое количество',
                  suffixText: 'шт.',
                ),
              ),
              if (!pending)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _addressChecked,
                  onChanged: locked
                      ? null
                      : (value) => setState(() => _addressChecked = value!),
                  title: Text(
                    task.type == TaskType.move
                        ? 'Адреса сверены'
                        : 'Адрес сверен',
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              if (_alternative case final location?)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Есть ${location.quantity} шт. в ${location.address}. '
                    'Для смены адреса обратитесь к оператору.',
                  ),
                ),
              if (pending && !_busy)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    needsReconciliation
                        ? 'Сначала проверьте состояние задания в 1С.'
                        : 'Итог пока неизвестен. Повторите отправку, чтобы получить результат.',
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: canConfirm ? _confirm : null,
                child: Text(
                  _busy
                      ? 'Выполняется…'
                      : needsReconciliation
                      ? 'Проверить состояние'
                      : pending
                      ? 'Повторить отправку'
                      : 'Подтвердить операцию',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScanPage extends StatefulWidget {
  const _ScanPage();

  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Камера')),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: MobileScanner(
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Разрешите доступ к камере в настройках Android.'
                      : 'Камера недоступна. Закройте экран и попробуйте снова.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final value = barcode.rawValue;
                if (value != null && value.isNotEmpty) {
                  _handled = true;
                  Navigator.pop(context, value);
                  break;
                }
              }
            },
          ),
        ),
        const SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'Наведите камеру на код товара',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    ),
  );
}
