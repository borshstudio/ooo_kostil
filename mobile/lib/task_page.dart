import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:uuid/uuid.dart';

import 'demo_warehouse.dart';
import 'map_panel.dart';
import 'warehouse.dart';
import 'warehouse_design.dart';

class TaskPage extends StatefulWidget {
  const TaskPage({
    super.key,
    required this.task,
    required this.warehouse,
    required this.pending,
    required this.demo,
    this.onResolved,
    this.onAccepted,
    this.showMap = false,
    this.returnLabel = 'К заданиям',
  });

  final WarehouseTask task;
  final Warehouse warehouse;
  final Map<String, ConfirmationAttempt> pending;
  final bool demo;
  final ValueChanged<WarehouseTask?>? onResolved;
  final VoidCallback? onAccepted;
  final bool showMap;
  final String returnLabel;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  late bool _accepted = widget.onAccepted == null;
  late WarehouseTask _task =
      widget.pending[widget.task.id]?.task ?? widget.task;
  ConfirmationAttempt? get _attempt => widget.pending[_task.id];

  late final _qty = TextEditingController(
    text: (_attempt?.request.quantity ?? _task.plannedQty).toString(),
  );
  late String? _verifiedCode = _attempt?.request.code;
  late String? _product = _verifiedCode == null ? null : _task.productName;
  bool _busy = false;
  bool _pickAddressChecked = false;
  bool _sourceScanned = false;
  bool _destinationScanned = false;
  bool _cameraOpen = false;
  WarehouseTask? _completed;
  String? _unavailable;
  late String? _error = _attempt?.reconciliationError?.message;
  StockLocation? _alternative;

  bool get _verifiedForConfirmation => switch (_task.type) {
    TaskType.pick => _pickAddressChecked && _verifiedCode != null,
    TaskType.putaway => _destinationScanned,
    TaskType.move =>
      _task.routeDestination != null && _sourceScanned && _destinationScanned,
  };

  void _clearVerifiedAddresses() {
    _pickAddressChecked = false;
    _sourceScanned = false;
    _destinationScanned = false;
  }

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
    if (_busy || _attempt != null || _cameraOpen) return;
    setState(() {
      _error = null;
      _verifiedCode = null;
      _product = null;
    });
    final code = await _readCamera();
    if (mounted && code != null) await _scan(code);
  }

  Future<String?> _readCamera({String? cellAddress}) async {
    if (_busy || _attempt != null || _cameraOpen) return null;
    _cameraOpen = true;
    try {
      return await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => _ScanPage(cellAddress: cellAddress)),
      );
    } finally {
      _cameraOpen = false;
    }
  }

  Future<void> _scanCell({required bool source}) async {
    final task = _task;
    if (task.type == TaskType.move && !source && !_sourceScanned) return;
    final expected = source ? task.from : task.to;
    if (expected == null || expected.isEmpty) return;
    final code = await _readCamera(cellAddress: expected);
    if (!mounted || code == null || task != _task) return;
    final matches = code.trim().toUpperCase() == expected.trim().toUpperCase();
    setState(() {
      if (source) {
        _sourceScanned = matches;
        _destinationScanned = false;
      } else {
        _destinationScanned = matches;
      }
      _error = matches ? null : 'QR-код не совпадает. Нужна ячейка $expected.';
    });
  }

  void _openMap() {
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
                openTask: (_) async {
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
      if (!_verifiedForConfirmation) return;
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
      if (error.code == 'INVALID_ADDRESS' || error.code == 'CELL_NOT_FOUND') {
        _clearVerifiedAddresses();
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
          _clearVerifiedAddresses();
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
    final stage = task.done
        ? OrderStage.done
        : _accepted
        ? OrderStage.active
        : OrderStage.fresh;
    final pending = _attempt != null;
    final needsReconciliation = _attempt?.reconciliationError != null;
    final isPick = task.type == TaskType.pick;
    final locked = _busy || pending || _completed != null;
    final canConfirm = !_busy && (pending || _verifiedForConfirmation);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 20),
      children: [
        WarehouseSurface(
          radius: 18,
          padding: const EdgeInsets.all(16),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF19191B), Color(0xFF111112)],
          ),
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
              const SizedBox(height: 6),
              Text(
                '${task.type.label} · ${task.productName}',
                style: const TextStyle(color: wmsMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        WarehouseSurface(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
          child: Column(
            children: [
              _DetailRow('План', '${task.plannedQty} шт.'),
              if (task.from case final from?) _DetailRow('Откуда', from),
              if (task.to case final to?) _DetailRow('Куда', to),
              _DetailRow(
                'Номер задания',
                task.id,
                last: task.actualQty == null,
              ),
              if (task.actualQty case final actual?)
                _DetailRow('Факт', '$actual шт.', last: true),
            ],
          ),
        ),
        if (task.done)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
              ],
            ),
          )
        else if (_unavailable case final message?) ...[
          const SizedBox(height: 12),
          Text(
            message,
            style: TextStyle(color: warehouseTheme.colorScheme.error),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(widget.returnLabel),
          ),
        ] else if (!_accepted) ...[
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              setState(() => _accepted = true);
              widget.onAccepted?.call();
            },
            child: const Text('Принять заказ'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ] else ...[
          const SizedBox(height: 12),
          if (widget.showMap && !pending && task.routeDestination != null) ...[
            OutlinedButton.icon(
              onPressed: _busy ? null : _openMap,
              icon: const Icon(Icons.route_outlined),
              label: const Text('Открыть карту'),
            ),
            const SizedBox(height: 8),
          ],
          if (isPick) ...[
            OutlinedButton.icon(
              onPressed: locked ? null : _openCamera,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(
                _product == null ? 'Сканировать товар' : 'Сканировать снова',
              ),
            ),
            if (_product case final product?)
              Text(
                'Код проверен · $product',
                style: const TextStyle(color: wmsGreen),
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
          if (!pending && !isPick) ...[
            if (task.type == TaskType.move)
              _cellScanButton(
                'Сканировать QR ячейки-источника',
                address: task.from,
                checked: _sourceScanned,
                enabled: !locked,
                source: true,
              ),
            _cellScanButton(
              'Сканировать QR ячейки назначения',
              address: task.to,
              checked: _destinationScanned,
              enabled:
                  !locked && (task.type == TaskType.putaway || _sourceScanned),
              source: false,
            ),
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
          if (!pending && isPick)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _pickAddressChecked,
              onChanged: locked
                  ? null
                  : (value) => setState(() => _pickAddressChecked = value!),
              title: const Text('Адрес сверен'),
              controlAffinity: ListTileControlAffinity.leading,
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error,
                style: TextStyle(color: warehouseTheme.colorScheme.error),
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
    );
  }

  Widget _cellScanButton(
    String label, {
    required String? address,
    required bool checked,
    required bool enabled,
    required bool source,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: enabled && address != null && address.isNotEmpty
              ? () => _scanCell(source: source)
              : null,
          icon: const Icon(Icons.qr_code_scanner),
          label: Text(label),
        ),
        if (checked)
          Text('Сверено · $address', style: const TextStyle(color: wmsGreen)),
      ],
    ),
  );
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
        padding: const EdgeInsets.symmetric(vertical: 11),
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

class _ScanPage extends StatefulWidget {
  const _ScanPage({this.cellAddress});

  final String? cellAddress;

  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) => Theme(
    data: warehouseTheme,
    child: Scaffold(
      appBar: warehouseAppBar('Сканер кодов'),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(13, 16, 13, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
                child: Text(
                  widget.cellAddress == null
                      ? 'Наведите камеру на QR-код или штрихкод товара'
                      : 'Наведите камеру на QR-код ячейки ${widget.cellAddress}',
                  style: const TextStyle(color: wmsMuted),
                ),
              ),
              Expanded(
                child: WarehouseSurface(
                  radius: 25,
                  padding: EdgeInsets.zero,
                  child: MobileScanner(
                    placeholderBuilder: (context) =>
                        const Center(child: CircularProgressIndicator()),
                    errorBuilder: (context, error) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          error.errorCode ==
                                  MobileScannerErrorCode.permissionDenied
                              ? 'Разрешите доступ к камере в настройках Android.'
                              : 'Камера недоступна. Закройте экран и попробуйте снова.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    overlayBuilder: (context, constraints) =>
                        const IgnorePointer(
                          child: CustomPaint(
                            painter: _ScanFrame(),
                            child: SizedBox.expand(),
                          ),
                        ),
                    onDetect: (capture) {
                      if (_handled ||
                          ModalRoute.of(context)?.isCurrent != true) {
                        return;
                      }
                      for (final barcode in capture.barcodes) {
                        if (widget.cellAddress != null &&
                            barcode.format != BarcodeFormat.qrCode) {
                          continue;
                        }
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
              ),
              const SizedBox(height: 12),
              const Text(
                'Код проверяется после считывания',
                textAlign: TextAlign.center,
                style: TextStyle(color: wmsMuted),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Отмена'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ScanFrame extends CustomPainter {
  const _ScanFrame();

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * 0.68;
    final height = (size.height * 0.49).clamp(0.0, width).toDouble();
    final frame = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: width,
      height: height,
    );
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(15)));
    canvas.drawPath(shade, Paint()..color = const Color(0x730B0B0C));

    final corner = (height / 3).clamp(0.0, 39.0).toDouble();
    final radius = corner / 3;
    final stroke = Paint()
      ..color = wmsOrange
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final mark = Path()
      ..moveTo(0, corner)
      ..lineTo(0, radius)
      ..quadraticBezierTo(0, 0, radius, 0)
      ..lineTo(corner, 0);
    for (final (point, dx, dy) in [
      (frame.topLeft, 1.0, 1.0),
      (frame.topRight, -1.0, 1.0),
      (frame.bottomLeft, 1.0, -1.0),
      (frame.bottomRight, -1.0, -1.0),
    ]) {
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.scale(dx, dy);
      canvas.drawPath(mark, stroke);
      canvas.restore();
    }

    final line = Rect.fromCenter(
      center: frame.center,
      width: width * .9,
      height: 2,
    );
    canvas.drawRect(
      line,
      Paint()
        ..shader = const LinearGradient(
          colors: [Colors.transparent, wmsAccent, Colors.transparent],
        ).createShader(line),
    );
  }

  @override
  bool shouldRepaint(covariant _ScanFrame oldDelegate) => false;
}
