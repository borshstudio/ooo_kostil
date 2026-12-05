import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/warehouse_snapshot.dart';
import 'task_details.dart';
import 'task_dialog.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';
import 'warehouse_map.dart';
import 'warehouse_simulation_screen.dart';
import 'ui_kit/warehouse_theme.dart';
import 'ui_kit/theme_toggle.dart';

class OperatorScreen extends StatefulWidget {
  const OperatorScreen({
    super.key,
    required this.api,
    required this.isDemo,
    this.onDisconnect,
  });

  final WarehouseApi api;
  final bool isDemo;
  final VoidCallback? onDisconnect;

  @override
  State<OperatorScreen> createState() => _OperatorScreenState();
}

class _OperatorScreenState extends State<OperatorScreen>
    with WidgetsBindingObserver {
  final _query = TextEditingController();
  final _searchFocus = FocusNode();
  final _taskSearch = TextEditingController();
  Timer? _poll;
  Timer? _debounce;
  List<WarehouseCell> _cells = [];
  List<WarehouseOperation> _operations = [];
  List<WarehouseTask> _tasks = [];
  List<CellItem>? _items;
  List<Product> _products = [];
  Map<String, int> _stock = {};
  String? _address;
  Product? _product;
  WarehouseTask? _lastTask;
  DateTime? _lastUpdate;
  DateTime? _journalUpdatedAt;
  DateTime? _tasksUpdatedAt;
  DateTime? _cellUpdatedAt;
  DateTime? _stockUpdatedAt;
  String? _overviewError;
  String? _journalError;
  String? _tasksError;
  String? _selectedTaskId;
  String? _cellError;
  String? _searchError;
  String? _stockError;
  bool _refreshing = false;
  bool _refreshAfterMutation = false;
  bool _searching = false;
  _Section _section = _Section.map;
  _TaskFilter _taskFilter = _TaskFilter.all;
  OperationType? _journalType;
  bool _taskOpen = false;
  int _cellRequest = 0;
  int _searchRequest = 0;
  int _stockRequest = 0;
  late final _reader = SnapshotReader(widget.api);
  WarehouseSnapshot? _snapshot;
  int _failures = 0;
  bool _paused = false;
  bool get _offline => _failures >= 2;
  Timer? _deltaTimer;
  Map<String, int> _deltas = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _debounce?.cancel();
    _deltaTimer?.cancel();
    _query.dispose();
    _searchFocus.dispose();
    _taskSearch.dispose();
    widget.api.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (_paused == paused) return;
    _paused = paused;
    _poll?.cancel();
    if (!_paused) {
      if (_refreshing) {
        _refreshAfterMutation = true;
      } else {
        unawaited(_refresh());
      }
    }
  }

  void _schedulePoll() {
    _poll?.cancel();
    if (_paused) return;
    final seconds = switch (_failures) {
      < 2 => 3,
      2 => 6,
      3 => 12,
      _ => 30,
    };
    _poll = Timer(Duration(seconds: seconds), _refresh);
  }

  Future<void> _refresh({bool full = false}) async {
    if (_refreshing || _paused) return;
    _poll?.cancel();
    final selectedProduct = _product;
    final stockRequest = _stockRequest;
    setState(() => _refreshing = true);
    try {
      final (snapshot, stock) = await (
        _reader.read(
          previous: _snapshot,
          full: full,
          onInitialLayout: (cells) {
            if (mounted && !_paused) setState(() => _cells = cells);
          },
        ),
        selectedProduct == null
            ? Future<List<StockPosition>>.value(const [])
            : widget.api.stock(selectedProduct.id),
      ).wait;
      if (!mounted || _paused) return;
      final now = DateTime.now();
      final previous = _snapshot;
      final deltas = <String, int>{};
      if (previous != null) {
        int sum(List<CellItem>? items) =>
            items?.fold<int>(0, (total, item) => total + item.quantity) ?? 0;
        for (final entry in snapshot.contents.entries) {
          final delta = sum(entry.value) - sum(previous.contents[entry.key]);
          if (delta != 0) deltas[entry.key] = delta;
        }
      }
      setState(() {
        _snapshot = snapshot;
        _cells = snapshot.cells;
        _operations = snapshot.operations;
        _tasks = snapshot.tasks;
        _lastUpdate = _journalUpdatedAt = _tasksUpdatedAt = now;
        _overviewError = _journalError = _tasksError = null;
        _failures = 0;
        if (deltas.isNotEmpty) _deltas = deltas;
        if (_address case final address?) {
          _cellRequest++;
          _items = snapshot.contents[address];
          _cellError = null;
          _cellUpdatedAt = _items == null ? null : now;
          if (_items == null) _address = null;
        }
        if (selectedProduct != null && stockRequest == _stockRequest) {
          _stock = {
            for (final entry in stock)
              if (entry.quantity > 0) entry.address: entry.quantity,
          };
          _stockUpdatedAt = now;
          _stockError = null;
        }
        if (_lastTask case final recent?) {
          _lastTask =
              _tasks.where((task) => task.id == recent.id).firstOrNull ??
              recent;
        }
      });
      if (deltas.isNotEmpty) {
        _deltaTimer?.cancel();
        _deltaTimer = Timer(const Duration(seconds: 5), () {
          if (mounted) setState(() => _deltas = {});
        });
      }
    } on ParallelWaitError<
      (WarehouseSnapshot?, List<StockPosition>?),
      (AsyncError?, AsyncError?)
    > catch (failure) {
      if (!mounted || _paused) return;
      final (read, stock) = failure.errors;
      final error = read?.error;
      setState(() {
        _failures++;
        if (stock != null && stockRequest == _stockRequest) {
          _stockError = _message(stock.error, 'Не удалось загрузить остатки.');
        }
        if (error
            is ParallelWaitError<
              (
                List<WarehouseCell>?,
                List<WarehouseTask>?,
                List<WarehouseOperation>?,
              ),
              (AsyncError?, AsyncError?, AsyncError?)
            >) {
          final (map, tasks, journal) = error.errors;
          _overviewError = map == null
              ? null
              : _message(map.error, 'Не удалось обновить карту.');
          _tasksError = tasks == null
              ? null
              : _message(tasks.error, 'Не удалось обновить задания.');
          _journalError = journal == null
              ? null
              : _message(journal.error, 'Не удалось обновить журнал.');
        } else if (error != null) {
          _overviewError = _message(
            error,
            'Не удалось обновить содержимое склада.',
          );
        }
      });
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
        if (_refreshAfterMutation && !_paused) {
          _refreshAfterMutation = false;
          unawaited(_refresh(full: true));
        } else {
          _schedulePoll();
        }
      }
    }
  }

  Future<void> _manualRefresh() => _refresh(full: true);

  void _recordTask(WarehouseTask task) {
    setState(() {
      _tasks = [task, ..._tasks.where((current) => current.id != task.id)];
      _selectedTaskId = task.id;
      if (!_taskFilter.includes(task)) _taskFilter = _TaskFilter.all;
      if (task.isDone && _lastTask?.id == task.id) _lastTask = null;
    });
  }

  Future<void> _refreshUpdatedWarehouse() async {
    if (_refreshing) {
      _refreshAfterMutation = true;
      return;
    }
    await _refresh(full: true);
  }

  void _navigate(_Section section) {
    if (_section == section) return;
    setState(() => _section = section);
    if (section == _Section.catalog && _query.text.trim().isEmpty) {
      _scheduleSearch('');
    }
  }

  void _openMapAt(String address) {
    _navigate(_Section.map);
    _selectCell(address);
  }

  String _message(Object error, String fallback) =>
      error is WarehouseApiException ? error.message : fallback;

  void _selectCell(String address) {
    setState(() {
      _address = address;
      _items = _snapshot?.contents[address];
      _cellUpdatedAt = _items == null ? null : _lastUpdate;
      _cellError = null;
    });
    if (_items == null) unawaited(_loadCell(address));
  }

  void _clearCell() {
    _cellRequest++;
    setState(() {
      _address = null;
      _items = null;
      _cellError = null;
    });
  }

  void _startFromCell(String address, OperationType type) {
    final items = _items ?? [];
    var product = _product;
    if (type.requiresFrom &&
        !items.any((item) => item.productId == product?.id)) {
      final item = items.length == 1 ? items.single : null;
      product = item == null ? null : Product(item.productId, item.productName);
    }
    unawaited(_newTask(address: address, type: type, product: product));
  }

  Future<void> _loadCell(String address) async {
    final request = ++_cellRequest;
    try {
      final items = await widget.api.cellItems(address);
      if (!mounted || request != _cellRequest) return;
      setState(() {
        _items = items;
        _cellError = null;
        _cellUpdatedAt = DateTime.now();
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
      _stockUpdatedAt = null;
      _products = [];
      _searchError = null;
      _stockError = null;
      _searching = query.isNotEmpty || _section == _Section.catalog;
    });
    if (!_searching) return;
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
        _searchError = null;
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
      _stockUpdatedAt = null;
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
        _stockUpdatedAt = DateTime.now();
      });
    } catch (error) {
      if (!mounted || request != _stockRequest) return;
      setState(
        () => _stockError = _message(error, 'Не удалось загрузить остатки.'),
      );
    }
  }

  Future<void> _newTask({
    String? address,
    OperationType type = OperationType.putaway,
    Product? product,
  }) async {
    if (_taskOpen || _cells.isEmpty || _offline) return;
    _taskOpen = true;
    try {
      final result = await Navigator.of(context).push<Object>(
        MaterialPageRoute(
          builder: (_) => TaskDialog(
            api: widget.api,
            cells: _cells,
            address: address,
            product: address == null ? product ?? _product : product,
            initialType: type,
            asPage: true,
          ),
        ),
      );
      if (!mounted || result == null) return;
      if (result == TaskDialogAction.reviewTasks) {
        _taskSearch.clear();
        setState(() => _taskFilter = _TaskFilter.all);
        _navigate(_Section.tasks);
        await _refreshUpdatedWarehouse();
        return;
      }
      final task = result as WarehouseTask;
      _recordTask(task);
      if (_section == _Section.tasks) _taskSearch.clear();
      setState(() => _lastTask = task);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Задание ${task.id} · ${task.statusLabel}')),
      );
      await _refreshUpdatedWarehouse();
    } finally {
      _taskOpen = false;
    }
  }

  void _focusSearch() {
    _navigate(_Section.map);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyK, control: true):
          _focusSearch,
      const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newTask,
      const SingleActivator(LogicalKeyboardKey.f5): _manualRefresh,
      if (_address != null && _section == _Section.map)
        const SingleActivator(LogicalKeyboardKey.escape): _clearCell,
      for (final (key, section) in [
        (LogicalKeyboardKey.digit1, _Section.overview),
        (LogicalKeyboardKey.digit2, _Section.map),
        (LogicalKeyboardKey.digit3, _Section.catalog),
        (LogicalKeyboardKey.digit4, _Section.tasks),
        (LogicalKeyboardKey.digit5, _Section.journal),
      ])
        SingleActivator(key, control: true): () => _navigate(section),
    },
    child: Focus(autofocus: true, skipTraversal: true, child: _workspace()),
  );

  Widget _workspace() => Scaffold(
    body: Row(
      children: [
        _Navigation(section: _section, onSelect: _navigate),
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
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_overviewError case final error?) ...[
                        _Notice(
                          icon: Icons.cloud_off_outlined,
                          text: _withLastUpdate(error, _lastUpdate),
                          action: TextButton(
                            onPressed: _manualRefresh,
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
                          action: Wrap(
                            children: [
                              TextButton(
                                onPressed: () {
                                  _taskSearch.clear();
                                  setState(() {
                                    _selectedTaskId = task.id;
                                    _taskFilter = _TaskFilter.all;
                                  });
                                  _navigate(_Section.tasks);
                                },
                                child: const Text('Открыть'),
                              ),
                              IconButton(
                                tooltip: 'Закрыть уведомление',
                                onPressed: () =>
                                    setState(() => _lastTask = null),
                                icon: Icon(Icons.close, size: 18),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (_section == _Section.journal) ...[
                        if (_journalError case final error?) ...[
                          _Notice(
                            icon: Icons.cloud_off_outlined,
                            text: _withLastUpdate(error, _journalUpdatedAt),
                            action: TextButton(
                              onPressed: _manualRefresh,
                              child: const Text('Повторить'),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (_journalError == null || _journalUpdatedAt != null)
                          _journalPanel(),
                      ] else
                        switch (_section) {
                          _Section.overview => _summaryPage(),
                          _Section.map => _warehousePage(),
                          _Section.catalog => _catalogPage(),
                          _Section.tasks => _tasksPage(),
                          _Section.journal => const SizedBox.shrink(),
                        },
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
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
    decoration: BoxDecoration(
      color: context.colors.surface,
      border: Border(bottom: BorderSide(color: context.colors.border)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            _section.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
        ),
        if (MediaQuery.sizeOf(context).width >= 630)
          _ConnectionBadge(
            label: _offline
                ? _withLastUpdate('Нет связи', _lastUpdate)
                : _failures > 0
                ? 'Связь нестабильна'
                : _lastUpdate == null
                ? 'Подключение'
                : 'Подключено',
            color: _offline
                ? context.colors.danger
                : _failures > 0
                ? context.colors.warning
                : context.colors.success,
          ),
        const SizedBox(width: 8),
        const ThemeToggle(),
        IconButton(
          tooltip: 'Найти товар · Ctrl+K',
          onPressed: _focusSearch,
          icon: const Icon(Icons.search_rounded),
        ),
        IconButton(
          tooltip: 'Виртуальный склад',
          onPressed: () => WarehouseSimulationScreen.open(context),
          icon: Icon(Icons.science_outlined),
        ),
        IconButton(
          tooltip: 'Обновить · F5',
          onPressed: _refreshing ? null : _manualRefresh,
          icon: Icon(Icons.refresh),
        ),
        if (widget.onDisconnect != null)
          IconButton(
            tooltip: 'Отключиться от 1С',
            onPressed: widget.onDisconnect,
            icon: Icon(Icons.logout),
          ),
        const SizedBox(width: 6),
        Tooltip(
          message: _offline ? 'Нет связи с сервером' : 'Новое задание · Ctrl+N',
          child: FilledButton.icon(
            onPressed: _cells.isEmpty || _offline ? null : () => _newTask(),
            icon: const Icon(Icons.add_rounded, size: 19),
            label: const Text('Новое задание'),
          ),
        ),
      ],
    ),
  );

  Widget _warehousePage() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _summaryPage(),
      const SizedBox(height: 14),
      _searchPanel(),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, constraints) {
          final address = _address;
          final details = address == null
              ? const _Panel(child: Text('Выберите ячейку на карте'))
              : _cellPanel(context, address);
          if (constraints.maxWidth < 850) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _mapPanel(),
                const SizedBox(height: AppSpace.l),
                details,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _mapPanel()),
              const SizedBox(width: AppSpace.l),
              SizedBox(width: 300, child: details),
            ],
          );
        },
      ),
    ],
  );

  Widget _summaryPage() {
    final occupied = _cells.where((cell) => cell.occupied).length;
    final metrics = [
      (
        'Занятые ячейки',
        _lastUpdate == null ? null : occupied,
        Icons.warehouse_outlined,
        context.colors.success,
        _Section.map,
      ),
      (
        'Свободные ячейки',
        _lastUpdate == null ? null : _cells.length - occupied,
        Icons.grid_view_rounded,
        context.colors.textSecondary,
        _Section.map,
      ),
      (
        'Открытые задания',
        _tasksUpdatedAt != null
            ? _tasks.where((task) => task.isOpen).length
            : null,
        Icons.pending_actions_outlined,
        context.colors.primaryStrong,
        _Section.tasks,
      ),
      (
        'Выполненные задания',
        _tasksUpdatedAt != null
            ? _tasks.where((task) => task.isDone).length
            : null,
        Icons.task_alt_rounded,
        context.colors.warning,
        _Section.tasks,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720
            ? 4
            : constraints.maxWidth >= 344
            ? 2
            : 1;
        const gap = 12.0;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (label, value, icon, color, target) in metrics)
              SizedBox(
                width: width,
                child: _MetricCard(
                  label: label,
                  value: value,
                  icon: icon,
                  color: color,
                  onTap: _section == target ? null : () => _navigate(target),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _catalogPage() {
    final product = _product;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _searchInput(),
              const SizedBox(height: 12),
              if (_searching)
                const Text('Загружаем товары…')
              else if (_searchError case final error?)
                Row(
                  children: [
                    Expanded(child: Text(error)),
                    TextButton(
                      onPressed: () => _scheduleSearch(_query.text),
                      child: const Text('Повторить'),
                    ),
                  ],
                )
              else if (_products.isEmpty)
                const Text('Товары не найдены.')
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final item in _products)
                      ChoiceChip(
                        label: Text(item.name),
                        selected: item.id == product?.id,
                        onSelected: (_) => _selectProduct(item),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (product != null) ...[
          const SizedBox(height: 16),
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name, style: _panelTitle),
                const SizedBox(height: 8),
                if (_stockError case final error?)
                  Text(_withLastUpdate(error, _stockUpdatedAt)),
                if (_stockUpdatedAt == null && _stockError == null)
                  const Text('Загружаем остатки…'),
                if (_stockUpdatedAt != null && _stock.isEmpty)
                  const Text('Товара сейчас нет в ячейках.'),
                if (_stock.isNotEmpty) ...[
                  Text(
                    'Всего: ${_stock.values.fold(0, (total, value) => total + value)} шт.',
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final position in _stock.entries)
                        ActionChip(
                          label: Text(
                            '${position.key} · ${position.value} шт.',
                          ),
                          onPressed: () {
                            _query.text = product.name;
                            _products = [product];
                            _openMapAt(position.key);
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _tasksPage() {
    final query = _taskSearch.text.trim().toLowerCase();
    final visible = _tasks
        .where(
          (task) =>
              _taskFilter.includes(task) &&
              (task.id.toLowerCase().contains(query) ||
                  task.productName.toLowerCase().contains(query)),
        )
        .toList();
    final selected = _tasks
        .where((task) => task.id == _selectedTaskId)
        .firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_tasksError case final error?) ...[
          _Notice(
            icon: Icons.cloud_off_outlined,
            text: _withLastUpdate(error, _tasksUpdatedAt),
            action: TextButton(
              onPressed: _manualRefresh,
              child: const Text('Повторить'),
            ),
          ),
          const SizedBox(height: 14),
        ],
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _taskSearch,
                decoration: const InputDecoration(
                  labelText: 'Номер задания или товар',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final filter in _TaskFilter.values)
                    ChoiceChip(
                      label: Text(filter.label),
                      selected: filter == _taskFilter,
                      onSelected: (_) => setState(() => _taskFilter = filter),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (visible.isEmpty)
                Text(
                  _tasksUpdatedAt != null
                      ? 'В этом списке пока нет заданий.'
                      : 'Ожидание данных заданий…',
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    showCheckboxColumn: false,
                    columns: const [
                      DataColumn(label: Text('Номер')),
                      DataColumn(label: Text('Операция')),
                      DataColumn(label: Text('Товар')),
                      DataColumn(label: Text('Статус')),
                      DataColumn(label: Text('План'), numeric: true),
                    ],
                    rows: [
                      for (final task in visible)
                        DataRow(
                          selected: task.id == _selectedTaskId,
                          onSelectChanged: (_) =>
                              setState(() => _selectedTaskId = task.id),
                          cells: [
                            DataCell(Text(task.id)),
                            DataCell(Text(task.type.label)),
                            DataCell(Text(task.productName)),
                            DataCell(Text(task.statusLabel)),
                            DataCell(Text('${task.plannedQuantity} шт.')),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (selected != null && visible.contains(selected)) ...[
          const SizedBox(height: 16),
          _Panel(
            child: TaskDetails(
              task: selected,
              demo: widget.isDemo && widget.api is DemoWarehouseApi
                  ? widget.api as DemoWarehouseApi
                  : null,
              onDemoCompleted: (task) {
                if (!mounted) return;
                _recordTask(task);
                unawaited(_refreshUpdatedWarehouse());
              },
              onOpenCell: _openMapAt,
            ),
          ),
        ],
      ],
    );
  }

  Widget _searchInput() => TextField(
    focusNode: _searchFocus,
    controller: _query,
    onChanged: _scheduleSearch,
    decoration: InputDecoration(
      labelText: 'Поиск товара по названию',
      prefixIcon: Icon(Icons.search),
      suffixIcon: _query.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Очистить поиск',
              icon: Icon(Icons.close),
              onPressed: () {
                _query.clear();
                _scheduleSearch('');
              },
            ),
    ),
  );

  Widget _searchPanel() => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _searchInput(),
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
            if (_product != null) ...[
              if (_stockError case final error?)
                Text(_withLastUpdate(error, _stockUpdatedAt)),
              if (_stock.isNotEmpty)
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
              else if (_stockUpdatedAt != null)
                const Text('Товара сейчас нет в ячейках.')
              else if (_stockError == null)
                const Text('Загружаем остатки…'),
            ],
          ],
        ],
      ],
    ),
  );

  Widget _mapPanel() {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Зоны склада', style: _panelTitle),
          const SizedBox(height: 12),
          if (_cells.isNotEmpty) ...[
            WarehouseMap(
              cells: _cells,
              selectedAddress: _address,
              matches: _stock,
              contents: _snapshot?.contents ?? const {},
              deltas: _deltas,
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

  Widget _cellPanel(BuildContext context, String address) {
    final cell = _cells.where((cell) => cell.address == address).firstOrNull;
    final items = _items;
    return KeyedSubtree(
      key: const ValueKey('selected-cell-panel'),
      child: _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text('Ячейка $address', style: _panelTitle)),
                IconButton(
                  onPressed: _clearCell,
                  tooltip: 'Закрыть',
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            if (cell == null)
              const Text('Ячейка отсутствует на карте склада.')
            else ...[
              Text(
                'Зона ${cell.zone} · Ряд ${cell.row} · Полка ${cell.column}',
                style: TextStyle(color: context.colors.textSecondary),
              ),
              const SizedBox(height: 14),
              if (_cellError case final error?) ...[
                Text(
                  _withLastUpdate(error, _cellUpdatedAt),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => _loadCell(address),
                    child: const Text('Повторить'),
                  ),
                ),
              ],
              if (items == null && _cellError == null)
                const Text('Загружаем содержимое…')
              else if (items != null && items.isEmpty)
                const Text('Ячейка свободна.')
              else if (items != null) ...[
                const Text('Товары в ячейке', style: _panelTitle),
                const SizedBox(height: 10),
                for (final item in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Expanded(child: Text(item.productName)),
                        const SizedBox(width: 8),
                        Text(
                          '${item.quantity} шт.',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
            const SizedBox(height: AppSpace.m),
            Wrap(
              spacing: AppSpace.s,
              runSpacing: AppSpace.s,
              children: [
                OutlinedButton(
                  onPressed: !_offline && items != null && items.isNotEmpty
                      ? () => _startFromCell(address, OperationType.move)
                      : null,
                  child: const Text('Переместить отсюда'),
                ),
                OutlinedButton(
                  onPressed: !_offline && items != null && items.isNotEmpty
                      ? () => _startFromCell(address, OperationType.pick)
                      : null,
                  child: const Text('Отобрать отсюда'),
                ),
                FilledButton(
                  onPressed: cell == null || _offline
                      ? null
                      : () => _startFromCell(address, OperationType.putaway),
                  child: const Text('Разместить сюда'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _journalPanel() {
    final operations = _operations.where(
      (item) => _journalType == null || item.type == _journalType,
    );
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Все операции'),
                selected: _journalType == null,
                onSelected: (_) => setState(() => _journalType = null),
              ),
              for (final type in OperationType.values)
                ChoiceChip(
                  label: Text(type.label),
                  selected: type == _journalType,
                  onSelected: (_) => setState(() => _journalType = type),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (operations.isEmpty)
            Text(
              _journalUpdatedAt == null
                  ? 'Ожидание данных склада…'
                  : 'В этом списке пока нет операций.',
            )
          else
            SingleChildScrollView(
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
                  for (final operation in operations)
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
        ],
      ),
    );
  }
}

const _panelTitle = TextStyle(fontSize: 19, fontWeight: FontWeight.w700);

enum _Section {
  overview('Сводка', 'Сводка склада', Icons.space_dashboard_outlined),
  map('Карта склада', 'Карта склада', Icons.grid_view_rounded),
  catalog('Товары и остатки', 'Товары и остатки', Icons.inventory_2_outlined),
  tasks('Задания', 'Складские задания', Icons.assignment_outlined),
  journal('Журнал', 'Журнал операций', Icons.receipt_long_outlined);

  const _Section(this.label, this.title, this.icon);
  final String label;
  final String title;
  final IconData icon;
}

enum _TaskFilter {
  all('Все задания'),
  open('Открытые'),
  done('Выполненные');

  const _TaskFilter(this.label);
  final String label;

  bool includes(WarehouseTask task) => switch (this) {
    all => true,
    open => task.isOpen,
    done => task.isDone,
  };
}

String _withLastUpdate(String message, DateTime? at) =>
    at == null ? message : '$message Последнее обновление: ${_time(at)}.';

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
      color: context.colors.surface,
      border: Border.all(color: context.colors.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final int? value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: context.colors.border),
    );
    return Material(
      color: context.colors.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      value?.toString() ?? '—',
                      style: const TextStyle(
                        fontSize: 29,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 35,
                height: 35,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: context.colors.surfaceAlt,
      border: Border.all(color: context.colors.border),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 6, color: color),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(color: context.colors.textSecondary, fontSize: 12),
        ),
      ],
    ),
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
        Icon(icon, size: 20, color: context.colors.primaryStrong),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
        action,
      ],
    ),
  );
}

class _Navigation extends StatelessWidget {
  const _Navigation({required this.section, required this.onSelect});
  final _Section section;
  final ValueChanged<_Section> onSelect;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1280;
    return Container(
      width: wide ? 220 : 64,
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(right: BorderSide(color: context.colors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: wide
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                margin: EdgeInsets.only(
                  left: wide ? 4 : 0,
                  right: wide ? 9 : 0,
                ),
                decoration: BoxDecoration(
                  color: context.colors.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.warehouse_outlined,
                  color: context.colors.onPrimary,
                  size: 21,
                ),
              ),
              if (wide)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'УмныйСклад',
                      style: TextStyle(
                        color: context.colors.text,
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Divider(height: 1, color: context.colors.border),
          const SizedBox(height: 10),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final target in _Section.values) ...[
                  _item(context, wide, target),
                  const SizedBox(height: 5),
                ],
              ],
            ),
          ),
          Divider(height: 20, color: context.colors.border),
          if (wide)
            Row(
              children: [
                SizedBox(width: 10),
                Icon(
                  Icons.badge_outlined,
                  size: 18,
                  color: context.colors.textSecondary,
                ),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Оператор склада',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            )
          else
            Tooltip(
              message: 'Оператор склада',
              child: Icon(
                Icons.badge_outlined,
                size: 18,
                color: context.colors.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _item(BuildContext context, bool wide, _Section target) {
    final selected = target == section;
    final label = target.label;
    return Tooltip(
      message: label,
      child: Semantics(
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            backgroundColor: selected ? context.colors.primaryContainer : null,
            foregroundColor: selected
                ? context.colors.primaryStrong
                : context.colors.textSecondary,
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 10 : 0,
              vertical: 10,
            ),
            minimumSize: Size(wide ? 170 : 45, 42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: () => onSelect(target),
          child: Row(
            mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Icon(target.icon, size: 19, semanticLabel: wide ? null : label),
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
