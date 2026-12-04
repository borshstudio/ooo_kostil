import 'dart:async';

import 'package:flutter/material.dart';

import 'task_dialog.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';
import 'warehouse_map.dart';

class OperatorScreen extends StatefulWidget {
  const OperatorScreen({super.key, required this.api, required this.isDemo});

  final WarehouseApi api;
  final bool isDemo;

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen> {
  final _query = TextEditingController();
  Timer? _poll;
  Timer? _debounce;
  List<WarehouseCell> _cells = [];
  List<WarehouseOperation> _operations = [];
  List<CellItem>? _items;
  List<Product> _products = [];
  Map<String, int> _stock = {};
  String? _address;
  Product? _product;
  WarehouseTask? _lastTask;
  DateTime? _lastUpdate;
  String? _overviewError;
  String? _journalError;
  String? _cellError;
  String? _searchError;
  String? _stockError;
  bool _refreshing = false;
  bool _searching = false;
  bool _stockReady = false;
  bool _journal = false;
  bool _taskOpen = false;
  int _cellRequest = 0;
  int _searchRequest = 0;
  int _stockRequest = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _debounce?.cancel();
    _query.dispose();
    widget.api.close();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await Future.wait([
        _loadMap(),
        _loadJournal(),
        if (_address case final address?) _loadCell(address),
        if (_product case final product?) _loadStock(product),
      ]);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _loadMap() async {
    try {
      final cells = [...await widget.api.cells()];
      if (!mounted) return;
      cells.sort((a, b) {
        final zone = a.zone.compareTo(b.zone);
        if (zone != 0) return zone;
        final row = a.row.compareTo(b.row);
        return row == 0 ? a.column.compareTo(b.column) : row;
      });
      setState(() {
        _cells = cells;
        _overviewError = null;
        _lastUpdate = DateTime.now();
        if (_address != null &&
            !cells.any((cell) => cell.address == _address)) {
          _address = null;
          _items = null;
          _cellRequest++;
        }
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _overviewError = _message(
            error,
            'Не удалось обновить данные склада.',
          ),
        );
      }
    }
  }

  Future<void> _loadJournal() async {
    try {
      final operations = await widget.api.operations();
      if (!mounted) return;
      setState(() {
        _operations = operations;
        _journalError = null;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _journalError = _message(error, 'Не удалось обновить журнал.'),
        );
      }
    }
  }

  String _message(Object error, String fallback) =>
      error is WarehouseApiException ? error.message : fallback;

  void _selectCell(String address) {
    setState(() {
      _address = address;
      _items = null;
      _cellError = null;
    });
    _loadCell(address);
  }

  Future<void> _loadCell(String address) async {
    final request = ++_cellRequest;
    try {
      final items = await widget.api.cellItems(address);
      if (!mounted || request != _cellRequest) return;
      setState(() {
        _items = items;
        _cellError = null;
      });
    } catch (error) {
      if (!mounted || request != _cellRequest) return;
      setState(
        () => _cellError = _message(error, 'Не удалось загрузить содержимое.'),
      );
    }
  }

  void _scheduleSearch(String value) {
    _debounce?.cancel();
    final request = ++_searchRequest;
    _stockRequest++;
    final query = value.trim();
    setState(() {
      _product = null;
      _stock = {};
      _stockReady = false;
      _products = [];
      _searchError = null;
      _stockError = null;
      _searching = query.isNotEmpty;
    });
    if (query.isEmpty) return;
    _debounce = Timer(
      const Duration(milliseconds: 275),
      () => _search(query, request),
    );
  }

  Future<void> _search(String query, int request) async {
    try {
      final products = await widget.api.products(query);
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _products = products;
        _searching = false;
      });
      if (products.length == 1) _selectProduct(products.single);
    } catch (error) {
      if (!mounted || request != _searchRequest) return;
      setState(() {
        _searchError = _message(error, 'Поиск недоступен.');
        _searching = false;
      });
    }
  }

  void _selectProduct(Product product) {
    setState(() {
      _product = product;
      _stock = {};
      _stockReady = false;
      _stockError = null;
    });
    _loadStock(product);
  }

  Future<void> _loadStock(Product product) async {
    final request = ++_stockRequest;
    try {
      final stock = await widget.api.stock(product.id);
      if (!mounted || request != _stockRequest) return;
      setState(() {
        _stock = {
          for (final position in stock)
            if (position.quantity > 0) position.address: position.quantity,
        };
        _stockError = null;
        _stockReady = true;
      });
    } catch (error) {
      if (!mounted || request != _stockRequest) return;
      setState(
        () => _stockError = _message(error, 'Не удалось загрузить остатки.'),
      );
    }
  }

  Future<void> _newTask({String? address}) async {
    if (_taskOpen || _cells.isEmpty) return;
    _taskOpen = true;
    try {
      final task = await showDialog<WarehouseTask>(
        context: context,
        barrierDismissible: false,
        builder: (_) => TaskDialog(
          api: widget.api,
          cells: _cells,
          address: address,
          product: _product,
        ),
      );
      if (!mounted || task == null) return;
      setState(() => _lastTask = task);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Задание ${task.id} · ${task.statusLabel}')),
      );
      await _refresh();
    } finally {
      _taskOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Row(
      children: [
        _Navigation(
          journal: _journal,
          onSelect: (journal) => setState(() => _journal = journal),
        ),
        Expanded(
          child: Column(
            children: [
              _header(),
              if (_refreshing)
                const LinearProgressIndicator(minHeight: 2)
              else
                const SizedBox(height: 2),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 30),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_overviewError case final error?) ...[
                        _Notice(
                          icon: Icons.cloud_off_outlined,
                          text: _lastUpdate == null
                              ? error
                              : '$error Последнее обновление: ${_time(_lastUpdate!)}.',
                          action: TextButton(
                            onPressed: _refresh,
                            child: const Text('Повторить'),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (_lastTask case final task?) ...[
                        _Notice(
                          icon: Icons.check_circle_outline,
                          text:
                              'Задание ${task.id} создано · ${task.statusLabel}',
                          action: IconButton(
                            tooltip: 'Закрыть уведомление',
                            onPressed: () => setState(() => _lastTask = null),
                            icon: const Icon(Icons.close, size: 18),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (_journal) ...[
                        if (_journalError case final error?) ...[
                          _Notice(
                            icon: Icons.cloud_off_outlined,
                            text: error,
                            action: TextButton(
                              onPressed: _refresh,
                              child: const Text('Повторить'),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (_journalError == null || _operations.isNotEmpty)
                          _journalPanel(),
                      ] else
                        _warehousePage(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _header() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: mapBorder)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            _journal ? 'Журнал операций' : 'Карта склада',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
        ),
        if (widget.isDemo)
          const Text(
            'Деморежим',
            style: TextStyle(color: secondaryText, fontSize: 12),
          ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Обновить данные',
          onPressed: _refreshing ? null : _refresh,
          icon: const Icon(Icons.refresh),
        ),
        const SizedBox(width: 6),
        FilledButton.icon(
          onPressed: _cells.isEmpty ? null : () => _newTask(),
          icon: const Icon(Icons.add, size: 19),
          label: const Text('Новое задание'),
        ),
      ],
    ),
  );

  Widget _warehousePage() => LayoutBuilder(
    builder: (context, constraints) {
      final map = _mapPanel();
      final details = _detailsPanel();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _searchPanel(),
          const SizedBox(height: 16),
          if (constraints.maxWidth >= 810)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: map),
                const SizedBox(width: 16),
                SizedBox(width: 275, child: details),
              ],
            )
          else ...[
            map,
            const SizedBox(height: 16),
            details,
          ],
        ],
      );
    },
  );

  Widget _searchPanel() => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _query,
          onChanged: _scheduleSearch,
          decoration: InputDecoration(
            labelText: 'Поиск товара по названию',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Очистить поиск',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _query.clear();
                      _scheduleSearch('');
                    },
                  ),
          ),
        ),
        if (_query.text.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          if (_searching)
            const Text('Поиск товаров…')
          else if (_searchError case final error?)
            Text(error)
          else if (_products.isEmpty)
            const Text('Товары не найдены.')
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final product in _products)
                  ChoiceChip(
                    label: Text(product.name),
                    selected: _product?.id == product.id,
                    onSelected: (_) => _selectProduct(product),
                  ),
              ],
            ),
            if (_product != null)
              if (_stockError case final error?)
                Text(error)
              else if (_stock.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final position in _stock.entries)
                      ActionChip(
                        label: Text('${position.key} · ${position.value} шт.'),
                        onPressed: () => _selectCell(position.key),
                      ),
                  ],
                )
              else if (_stockReady)
                const Text('Товара сейчас нет в ячейках.')
              else
                const Text('Загружаем остатки…'),
          ],
        ],
      ],
    ),
  );

  Widget _mapPanel() {
    final occupied = _cells.where((cell) => cell.occupied).length;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Схема ячеек', style: _panelTitle),
          const SizedBox(height: 4),
          if (_cells.isNotEmpty) ...[
            Text(
              'Всего ${_cells.length} · занято $occupied · свободно ${_cells.length - occupied}',
              style: const TextStyle(color: secondaryText),
            ),
            const SizedBox(height: 14),
            WarehouseMap(
              cells: _cells,
              selectedAddress: _address,
              matches: _stock,
              onSelect: _selectCell,
            ),
          ] else
            Text(
              _lastUpdate == null
                  ? 'Ожидание данных склада…'
                  : 'В схеме склада пока нет ячеек.',
            ),
        ],
      ),
    );
  }

  Widget _detailsPanel() => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _address == null ? 'Ячейка' : 'Ячейка $_address',
          style: _panelTitle,
        ),
        const SizedBox(height: 12),
        if (_address == null)
          const Text(
            'Выберите ячейку на карте.',
            style: TextStyle(color: secondaryText),
          )
        else ...[
          if (_cellError case final error?) ...[
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (_items != null)
              const Text('Показаны последние полученные данные.'),
          ],
          if (_items case final items?)
            if (items.isEmpty)
              const Text('Ячейка свободна.')
            else
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(child: Text(item.productName)),
                      const SizedBox(width: 6),
                      Text(
                        '${item.quantity} шт.',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                )
          else if (_cellError == null)
            const Text('Загружаем содержимое…'),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _cells.isEmpty
                ? null
                : () => _newTask(address: _address),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Выдать задание'),
          ),
        ],
      ],
    ),
  );

  Widget _journalPanel() => _Panel(
    child: _operations.isEmpty
        ? Text(
            _lastUpdate == null
                ? 'Ожидание данных склада…'
                : 'Выполненных операций пока нет.',
          )
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Время')),
                DataColumn(label: Text('Операция')),
                DataColumn(label: Text('Товар')),
                DataColumn(label: Text('Откуда')),
                DataColumn(label: Text('Куда')),
                DataColumn(label: Text('Факт'), numeric: true),
              ],
              rows: [
                for (final operation in _operations)
                  DataRow(
                    cells: [
                      DataCell(
                        Text(_dateTime(operation.completedAt.toLocal())),
                      ),
                      DataCell(Text(operation.type.label)),
                      DataCell(Text(operation.productName)),
                      DataCell(Text(operation.from ?? '—')),
                      DataCell(Text(operation.to ?? '—')),
                      DataCell(Text('${operation.quantity} шт.')),
                    ],
                  ),
              ],
            ),
          ),
  );
}

const _panelTitle = TextStyle(fontSize: 19, fontWeight: FontWeight.w700);

String _time(DateTime date) =>
    '${_twoDigits(date.hour)}:${_twoDigits(date.minute)}:${_twoDigits(date.second)}';

String _dateTime(DateTime date) =>
    '${_twoDigits(date.day)}.${_twoDigits(date.month)}  ${_time(date)}';

String _twoDigits(int value) => value.toString().padLeft(2, '0');

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: mapBorder),
      borderRadius: BorderRadius.circular(15),
    ),
    child: child,
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text, required this.action});
  final IconData icon;
  final String text;
  final Widget action;

  @override
  Widget build(BuildContext context) => _Panel(
    child: Row(
      children: [
        Icon(icon, size: 20, color: accent),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
        action,
      ],
    ),
  );
}

class _Navigation extends StatelessWidget {
  const _Navigation({required this.journal, required this.onSelect});
  final bool journal;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1050;
    return Container(
      width: wide ? 188 : 64,
      color: const Color(0xff14253d),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 18),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: wide
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.warehouse_outlined,
                  color: Color(0xffa4c7ff),
                  size: 27,
                ),
              ),
              if (wide)
                const Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'УмныйСклад',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          _item(wide, Icons.grid_view_rounded, 'Карта склада', false),
          const SizedBox(height: 6),
          _item(wide, Icons.receipt_long_outlined, 'Журнал', true),
        ],
      ),
    );
  }

  Widget _item(bool wide, IconData icon, String label, bool target) {
    final selected = target == journal;
    return Tooltip(
      message: label,
      child: Semantics(
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            backgroundColor: selected ? const Color(0xff294568) : null,
            foregroundColor: selected ? Colors.white : const Color(0xffccdaeb),
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 12 : 0,
              vertical: 13,
            ),
            minimumSize: Size(wide ? 170 : 48, 46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () => onSelect(target),
          child: Row(
            mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Icon(icon, size: 19, semanticLabel: wide ? null : label),
              if (wide) ...[
                const SizedBox(width: 9),
                Flexible(
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
