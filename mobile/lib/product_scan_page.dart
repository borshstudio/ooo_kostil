import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'warehouse.dart';
import 'warehouse_design.dart';
import 'warehouse_scanner.dart';

typedef ScannedPlacement = ({WarehouseTask task, String? code});

class ProductScanPage extends StatefulWidget {
  const ProductScanPage({
    super.key,
    required this.findPlacements,
    required this.checkPlacement,
  });

  final Future<List<WarehouseTask>> Function(String code) findPlacements;
  final Future<WarehouseTask?> Function(WarehouseTask task, String code)
  checkPlacement;

  @override
  State<ProductScanPage> createState() => _ProductScanPageState();
}

class _ProductScanPageState extends State<ProductScanPage> {
  bool _scanning = true;
  bool _busy = false;
  String? _code;
  String? _message;
  List<WarehouseTask> _matches = const [];

  Future<void> _onCapture(BarcodeCapture capture) async {
    if (!_scanning || !mounted || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final codes = [
      for (final barcode in capture.barcodes)
        if (barcode.rawValue case final value? when value.isNotEmpty) value,
    ];
    if (codes.isEmpty) return;
    final code = codes.singleOrNull;
    setState(() {
      _scanning = false;
      _busy = code != null;
      _code = code;
      _message = code == null ? 'Наведите камеру на один штрихкод.' : null;
    });
    if (code == null) return;
    try {
      final matches = await widget.findPlacements(code);
      if (!mounted) return;
      setState(() {
        _matches = matches;
        if (matches.isEmpty) {
          _message = 'Для этого товара нет новых заданий на размещение.';
        }
      });
    } on WarehouseError catch (error) {
      if (mounted) setState(() => _message = error.message);
    } on Object {
      if (mounted) setState(() => _message = 'Не удалось найти задания.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start(WarehouseTask selected, String code) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final current = await widget.checkPlacement(selected, code);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (current != null) {
        Navigator.pop(context, (
          task: current,
          code: selected.matchesExecution(current) ? code : null,
        ));
      } else {
        setState(() {
          _matches = _matches.where((task) => task.id != selected.id).toList();
          _message = 'Задание изменилось или уже недоступно.';
        });
      }
    } on WarehouseError catch (error) {
      if (mounted) setState(() => _message = error.message);
    } on Object {
      if (mounted) setState(() => _message = 'Не удалось сверить задание.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _rescan() => setState(() {
    _scanning = true;
    _code = null;
    _message = null;
    _matches = const [];
  });

  @override
  Widget build(BuildContext context) => Theme(
    data: warehouseTheme,
    child: PopScope(
      canPop: !_busy || _matches.isEmpty,
      child: Scaffold(
        appBar: warehouseAppBar('Отсканировать товар'),
        body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_scanning) ...[
                const Text('Наведите камеру на штрихкод товара.'),
                const SizedBox(height: 12),
                WarehouseScanner(cellQr: false, onDetect: _onCapture),
              ],
              if (_busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
              ],
              if (_message case final message?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(message, style: const TextStyle(color: wmsText)),
                ),
              if (_matches.length > 1)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text('Выберите задание на размещение.'),
                ),
              if (_code case final code?)
                for (final task in _matches)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: WarehouseSurface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Размещение · №${task.id}',
                            style: const TextStyle(color: wmsMuted),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            task.productName,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text('${task.plannedQty} шт. · Ячейка ${task.to}'),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _busy ? null : () => _start(task, code),
                            child: const Text('Приступить'),
                          ),
                        ],
                      ),
                    ),
                  ),
              if (!_scanning && !_busy)
                OutlinedButton.icon(
                  onPressed: _rescan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Сканировать другой товар'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
