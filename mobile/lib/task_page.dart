import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:uuid/uuid.dart';

import 'demo_warehouse.dart';
import 'map_panel.dart';
import 'warehouse.dart';
import 'warehouse_design.dart';
import 'warehouse_scanner.dart';

class TaskExecutionProgress {
  TaskExecutionProgress(this.task);

  WarehouseTask task;
  int quantity = 0;
  String? productCode;
  bool sourceChecked = false;
  bool destinationChecked = false;

  void clearProducts() {
    quantity = 0;
    productCode = null;
    destinationChecked = false;
  }

  void reset(WarehouseTask current) {
    task = current;
    sourceChecked = false;
    clearProducts();
  }
}

enum _ScanStep {
  source('Ячейка-источник', 'Сканировать QR ячейки-источника'),
  products('Сканирование товаров', 'Сканировать товар'),
  destination('Ячейка назначения', 'Сканировать QR ячейки назначения');

  const _ScanStep(this.title, this.action);
  final String title;
  final String action;
}

class TaskPage extends StatefulWidget {
  const TaskPage({
    super.key,
    required this.task,
    required this.warehouse,
    required this.pending,
    required this.progress,
    required this.demo,
    required this.startTask,
    this.onResolved,
    this.showMap = false,
    this.returnLabel = 'К заданиям',
  });

  final WarehouseTask task;
  final Warehouse warehouse;
  final Map<String, ConfirmationAttempt> pending;
  final TaskExecutionProgress progress;
  final bool demo;
  final Future<WarehouseTask> Function(WarehouseTask task) startTask;
  final ValueChanged<WarehouseTask?>? onResolved;
  final bool showMap;
  final String returnLabel;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late WarehouseTask _task =
      widget.pending[widget.task.id]?.task ?? widget.task;
  ConfirmationAttempt? get _attempt => widget.pending[_task.id];
  bool get _accepted => _task.assigned || _attempt != null;

  TaskExecutionProgress get _progress => widget.progress;
  bool _busy = false;
  bool _cameraOpen = false;
  bool _armed = false;
  final _previewKey = GlobalKey();
  WarehouseTask? _completed;
  String? _unavailable;
  late String? _error = _attempt?.reconciliationError?.message;
  StockLocation? _alternative;

  List<_ScanStep> get _steps => switch (_task.type) {
    TaskType.putaway => const [_ScanStep.products, _ScanStep.destination],
    TaskType.move => const [
      _ScanStep.source,
      _ScanStep.products,
      _ScanStep.destination,
    ],
    TaskType.pick => const [_ScanStep.source, _ScanStep.products],
  };

  bool _stepDone(_ScanStep step) => switch (step) {
    _ScanStep.source => _progress.sourceChecked,
    _ScanStep.products =>
      _progress.quantity == _task.plannedQty && _progress.productCode != null,
    _ScanStep.destination => _progress.destinationChecked,
  };

  _ScanStep? get _currentStep =>
      _steps.where((step) => !_stepDone(step)).firstOrNull;

  String? _cellAddress(_ScanStep step) => switch (step) {
    _ScanStep.source => _task.from,
    _ScanStep.destination => _task.to,
    _ScanStep.products => null,
  };

  Future<void> _accept() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final started = await widget.startTask(_task);
      if (!mounted) return;
      setState(() {
        if (!_task.matchesExecution(started)) _progress.reset(started);
        _task = started;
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
      if (mounted) setState(() => _error = 'Не удалось принять задание.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _armCamera() {
    final opening = !_cameraOpen;
    setState(() {
      _cameraOpen = true;
      _armed = true;
      _error = null;
    });
    if (opening) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_previewKey.currentContext case final preview?) {
          Scrollable.ensureVisible(preview, alignment: .2);
        }
      });
    }
  }

  void _closeCamera() {
    _cameraOpen = false;
    _armed = false;
  }

  void _onCapture(BarcodeCapture capture) {
    if (!mounted ||
        !_cameraOpen ||
        !_armed ||
        _busy ||
        _attempt != null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final step = _currentStep;
    if (step == null) return;
    final codes = [
      for (final barcode in capture.barcodes)
        if (step == _ScanStep.products ||
            barcode.format == BarcodeFormat.qrCode)
          if (barcode.rawValue case final value? when value.isNotEmpty) value,
    ];
    if (codes.isEmpty) return;
    setState(() => _armed = false);
    if (codes.length > 1) {
      setState(
        () => _error = 'В кадре несколько этикеток. Наведите камеру на одну.',
      );
      return;
    }
    if (step == _ScanStep.products) {
      _scanProduct(codes.single);
    } else {
      _scanCell(step, codes.single);
    }
  }

  Future<void> _scanProduct(String code) async {
    if (_busy ||
        _attempt != null ||
        _currentStep != _ScanStep.products ||
        _progress.quantity >= _task.plannedQty) {
      return;
    }
    setState(() {
      _busy = true;
      _armed = false;
      _error = null;
    });
    try {
      final result = _task.type == TaskType.pick
          ? await widget.warehouse.scan(_task.id, code)
          : await widget.warehouse.productByBarcode(code);
      if (!mounted) return;
      if (result.id != _task.productId) {
        throw WarehouseError(
          'WRONG_PRODUCT',
          'На этикетке другой товар: ${result.name}.',
        );
      }
      setState(() {
        _progress.quantity++;
        _progress.productCode = code;
        if (_stepDone(_ScanStep.products)) _closeCamera();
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

  void _scanCell(_ScanStep step, String code) {
    final expected = _cellAddress(step);
    if (expected == null || expected.isEmpty) return;
    final matches = code.trim().toUpperCase() == expected.trim().toUpperCase();
    setState(() {
      if (!matches) {
        _error = 'QR-код не совпадает. Нужна ячейка $expected.';
        _closeCamera();
        return;
      }
      if (step == _ScanStep.source) {
        _progress.sourceChecked = true;
      } else {
        _progress.destinationChecked = true;
      }
      _error = null;
      _closeCamera();
    });
  }

  void _openMap() {
    if (_cameraOpen) setState(_closeCamera);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Theme(
          data: warehouseTheme,
          child: Scaffold(
            appBar: warehouseAppBar('Карта склада'),
            body: SafeArea(
              top: false,
              child: MapPanel.forTask(
                warehouse: widget.warehouse,
                task: _task,
                openTask: (_, _) async {
                  Navigator.of(context).pop();
                  return null;
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirm() async {
    if (_busy) return;
    final task = _task;
    var attempt = _attempt;
    if (attempt == null) {
      if (_currentStep != null || _task.routeDestination == null) return;
      final request = Confirmation(
        key: const Uuid().v4(),
        quantity: _progress.quantity,
        from: task.from,
        to: task.to,
        code: task.type == TaskType.pick ? _progress.productCode : null,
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
        _progress.clearProducts();
      }
      if (error.code == 'INVALID_ADDRESS' || error.code == 'CELL_NOT_FOUND') {
        _progress.reset(_task);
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
          _progress.reset(_task);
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
    setState(() {
      _closeCamera();
      _completed = task;
    });
    widget.onResolved?.call(task);
  }

  void _markUnavailable(String message) {
    widget.pending.remove(_task.id);
    setState(() {
      _closeCamera();
      _unavailable = message;
    });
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
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Theme(
      data: warehouseTheme,
      child: Scaffold(
        appBar: warehouseAppBar('Детали заказа'),
        body: SafeArea(top: false, child: _details()),
      ),
    ),
  );

  Widget _details() {
    final task = _completed ?? _task;
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: constraints.maxHeight * 0.53,
            ),
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: _header(task),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _actions(task),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(WarehouseTask task) {
    final stage = task.done
        ? OrderStage.done
        : _accepted
        ? OrderStage.active
        : OrderStage.fresh;
    final fact =
        task.actualQty ??
        (_accepted ? _attempt?.request.quantity ?? _progress.quantity : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WarehouseSurface(
          radius: 18,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Заказ №${task.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  WarehouseBadge(stage),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '${task.type.label} · ${task.productName}',
                style: const TextStyle(color: wmsMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        WarehouseSurface(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
          child: Column(
            children: [
              _DetailRow('План', '${task.plannedQty} шт.'),
              if (task.from case final from?) _DetailRow('Откуда', from),
              if (task.to case final to?) _DetailRow('Куда', to),
              _DetailRow('Номер задания', task.id, last: fact == null),
              if (fact != null) _DetailRow('Факт', '$fact шт.', last: true),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _actions(WarehouseTask task) {
    final pending = _attempt != null;
    final needsReconciliation = _attempt?.reconciliationError != null;
    final step = _currentStep;
    if (task.done) {
      return [
        if (_completed != null)
          Text(
            'Выполнено · ${task.actualQty} шт.',
            style: const TextStyle(color: wmsGreen, fontSize: 18),
          )
        else
          const Text(
            'Заказ доступен только для просмотра',
            style: TextStyle(color: wmsMuted),
          ),
        if (_error case final message?) Text(message),
        const SizedBox(height: 12),
        if (_completed == null)
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          )
        else
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(widget.returnLabel),
          ),
      ];
    }
    if (_unavailable case final message?) {
      return [
        _errorText(message),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.returnLabel),
        ),
      ];
    }
    if (!_accepted) {
      return [
        if (_error case final message?) _errorText(message),
        FilledButton(
          onPressed: _busy ? null : _accept,
          child: Text(_busy ? 'Принимаем заказ…' : 'Принять заказ'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ];
    }
    return [
      if (widget.showMap && !pending && task.routeDestination != null) ...[
        OutlinedButton.icon(
          onPressed: _busy ? null : _openMap,
          icon: const Icon(Icons.route_outlined),
          label: const Text('Открыть карту'),
        ),
        const SizedBox(height: 10),
      ],
      if (!pending)
        for (final (index, scanStep) in _steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _stepCard(scanStep, index + 1, active: scanStep == step),
          ),
      if ((pending || step == null) && _error != null) _errorText(_error!),
      if (_alternative case final location?)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            'Есть ${location.quantity} шт. в ${location.address}. Для смены адреса обратитесь к оператору.',
          ),
        ),
      if (pending && !_busy)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            needsReconciliation ? 'Сначала проверьте состояние задания в 1С.' : 'Итог пока неизвестен. Повторите отправку, чтобы получить результат.',
          ),
        ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed:
            !_busy &&
                (pending || (step == null && task.routeDestination != null))
            ? _confirm
            : null,
        child: Text(
          _busy && pending
              ? 'Выполняется…'
              : needsReconciliation
              ? 'Проверить состояние'
              : pending
              ? 'Повторить отправку'
              : 'Подтвердить операцию',
        ),
      ),
    ];
  }

  Widget _errorText(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Text(
      message,
      style: TextStyle(color: warehouseTheme.colorScheme.error),
    ),
  );

  Widget _stepCard(_ScanStep step, int number, {required bool active}) {
    final done = _stepDone(step);
    final address = _cellAddress(step);
    final isProduct = step == _ScanStep.products;
    final color = done
        ? wmsGreen
        : active
        ? wmsAccent
        : wmsMuted;
    return WarehouseSurface(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: color.withValues(alpha: .13),
                foregroundColor: color,
                child: done
                    ? Icon(Icons.check, color: color, size: 15)
                    : Text('$number'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  step.title,
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (isProduct)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                'Отсканировано ${_progress.quantity} из ${_task.plannedQty}',
                style: const TextStyle(color: wmsMuted),
              ),
            )
          else if (address != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                done ? 'Сверено · $address' : address,
                style: TextStyle(color: color),
              ),
            ),
          if (active) ...[
            if (_error case final message?) _errorText(message),
            const SizedBox(height: 8),
            if (_cameraOpen) ...[
              KeyedSubtree(
                key: _previewKey,
                child: WarehouseScanner(
                  cellQr: !isProduct,
                  onDetect: _onCapture,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _busy
                    ? 'Сверяем штрихкод…'
                    : _armed
                    ? isProduct
                          ? 'Наведите камеру на один штрихкод товара'
                          : 'Наведите камеру на QR-код ячейки $address'
                    : _error != null
                    ? 'Подготовьте этикетку к повторному сканированию'
                    : 'Уберите отсканированный товар и подготовьте следующий',
                style: const TextStyle(color: wmsMuted),
              ),
              if (!_armed && !_busy)
                OutlinedButton(
                  onPressed: _armCamera,
                  child: Text(
                    _error == null
                        ? 'Следующая единица'
                        : 'Повторить сканирование',
                  ),
                ),
              TextButton(
                onPressed: _busy ? null : () => setState(_closeCamera),
                child: const Text('Закрыть камеру'),
              ),
            ] else
              OutlinedButton.icon(
                onPressed:
                    !_busy &&
                        (isProduct || (address != null && address.isNotEmpty))
                    ? _armCamera
                    : null,
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(step.action),
              ),
            if (isProduct && widget.demo)
              ExpansionTile(
                key: const ValueKey('demo-scan-codes'),
                tilePadding: EdgeInsets.zero,
                title: const Text('Тестовые коды'),
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (label, code) in DemoWarehouse.testCodes(
                        _task.productId,
                      ))
                        TextButton(
                          onPressed: _busy ? null : () => _scanProduct(code),
                          child: Text(label),
                        ),
                    ],
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value, {this.last = false});

  final String label;
  final String value;
  final bool last;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(color: wmsMuted)),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
      if (!last) const Divider(),
    ],
  );
}
