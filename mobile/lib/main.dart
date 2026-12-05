import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'demo_warehouse.dart';
import 'map_panel.dart';
import 'product_scan_page.dart';
import 'quick_actions.dart';
import 'task_list.dart';
import 'task_page.dart';
import 'voice_panel.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';
import 'warehouse_design.dart';
import 'warehouse_profile.dart';

void main() => runApp(const WarehouseApp());

class WarehouseApp extends StatelessWidget {
  const WarehouseApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'WMS Склад',
    debugShowCheckedModeBanner: false,
    theme: warehouseTheme,
    home: const ConnectionPage(),
  );
}

class ConnectionPage extends StatefulWidget {
  const ConnectionPage({super.key});

  @override
  State<ConnectionPage> createState() => _ConnectionPageState();
}

class _ConnectionPageState extends State<ConnectionPage> {
  final _url = TextEditingController(
    text: const String.fromEnvironment('WMS_BASE_URL'),
  );
  final _user = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _connecting = false;

  Future<void> _connect() async {
    if (_connecting) return;
    final url = parseBaseUrl(_url.text);
    if (url == null) {
      setState(
        () => _error =
            'Введите HTTPS-адрес публикации, заканчивающийся на /hs/wms. '
            'Для локальной проверки можно указать http://127.0.0.1.',
      );
      return;
    }
    final username = _user.text.trim();
    if (username.isEmpty || username.contains(':')) {
      setState(
        () =>
            _error = 'Введите логин пользователя 1С с ролью «КладовщикСклада».',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _connecting = true;
      _error = null;
    });
    final api = WarehouseApi(url, username: username, password: _password.text);
    try {
      final tasks = await api.openTasks();
      if (!mounted) {
        api.close();
        return;
      }
      _password.clear();
      _enter(api, demo: false, username: username, initialTasks: tasks);
    } on WarehouseError catch (error) {
      api.close();
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _enter(
    Warehouse warehouse, {
    required bool demo,
    String username = 'demo',
    bool demoRoute = false,
    List<WarehouseTask>? initialTasks,
  }) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Workbench(
          warehouse: warehouse,
          demo: demo,
          username: username,
          demoRoute: demoRoute,
          initialTasks: initialTasks,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, 1.15),
            radius: 0.9,
            colors: [Color(0xFF31150F), wmsBackground],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 22),
                      child: WarehouseSurface(
                        radius: 26,
                        padding: const EdgeInsets.fromLTRB(22, 28, 22, 14),
                        child: _signInForm(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _signInForm(BuildContext context) => AutofillGroup(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          child: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(19),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFF06B46), Color(0xFFBF391F)],
              ),
              boxShadow: const [
                BoxShadow(color: Color(0x40E75A38), blurRadius: 24),
              ],
            ),
            child: const Text(
              'W',
              style: TextStyle(fontSize: 31, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'WMS Склад',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        const Text(
          'Вход для сотрудников склада',
          textAlign: TextAlign.center,
          style: TextStyle(color: wmsMuted),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _user,
          enabled: !_connecting,
          autocorrect: false,
          autofillHints: const [AutofillHints.username],
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Логин'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          enabled: !_connecting,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _connect(),
          decoration: const InputDecoration(labelText: 'Пароль'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _url,
          enabled: !_connecting,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'URL сервиса 1С'),
        ),
        if (_error case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _connecting ? null : _connect,
          child: Text(_connecting ? 'Проверяем подключение…' : 'Войти'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _connecting
              ? null
              : () => _enter(DemoWarehouse(), demo: true),
          child: const Text('Открыть деморежим'),
        ),
        TextButton(
          onPressed: _connecting
              ? null
              : () => _enter(
                  DemoWarehouse(routeDemo: true),
                  demo: true,
                  demoRoute: true,
                ),
          child: const Text('Демо маршрута'),
        ),
      ],
    ),
  );
}

enum _WorkbenchTab {
  active(0),
  fresh(1),
  map(3),
  profile(4);

  const _WorkbenchTab(this.navigationIndex);

  final int navigationIndex;
  bool get isOrders => this == active || this == fresh;
}

class Workbench extends StatefulWidget {
  const Workbench({
    super.key,
    required this.warehouse,
    required this.demo,
    this.username = '',
    this.demoRoute = false,
    this.initialTasks,
  });

  final Warehouse warehouse;
  final bool demo;
  final String username;
  final bool demoRoute;
  final List<WarehouseTask>? initialTasks;

  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> {
  static const _operatorChannel = MethodChannel('sklad_mobile/operator');
  final _pending = <String, ConfirmationAttempt>{};
  final _taskProgress = <String, TaskExecutionProgress>{};
  final _resolved = <String>{};
  final _started = <String>{};
  final _justCompleted = <String, WarehouseTask>{};
  List<WarehouseTask> _tasks = [];
  List<WarehouseTask>? _history;
  late _WorkbenchTab _tab = widget.demoRoute
      ? _WorkbenchTab.map
      : _WorkbenchTab.fresh;
  late final _pages = PageController(initialPage: _tab.index);
  _WorkbenchTab _ordersTab = _WorkbenchTab.fresh;
  bool _voiceOpen = false;
  bool _shiftActive = false;
  bool _quickActionsOpen = false;
  String _operatorPhone = const String.fromEnvironment('WMS_OPERATOR_PHONE');
  Future<void>? _taskRefresh;
  Future<void>? _historyRefresh;
  int _taskRevision = 0;
  int _stockRevision = 0;
  String? _error;
  String? _historyError;
  late final Timer _poll;

  @override
  void initState() {
    super.initState();
    if (widget.initialTasks case final initial?) {
      _tasks = initial;
    } else {
      unawaited(_reload());
    }
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!_voiceOpen && ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_refreshVisible());
      }
    });
  }

  Future<void> _reload() {
    // The request is shared by pull-to-refresh, task navigation and polling.
    if (_taskRefresh case final current?) return current;
    final refresh = _readTasks().whenComplete(() {
      if (mounted) setState(() => _taskRefresh = null);
    });
    setState(() {
      _taskRefresh = refresh;
    });
    return refresh;
  }

  Future<void> _readTasks() async {
    while (mounted) {
      final revision = _taskRevision;
      try {
        final result = await widget.warehouse.openTasks();
        if (!mounted) return;
        if (revision != _taskRevision) continue;
        setState(() {
          _tasks = result
              .where((task) => !_resolved.contains(task.id))
              .toList();
          _error = null;
        });
      } on WarehouseError catch (error) {
        if (!mounted) return;
        if (revision != _taskRevision) continue;
        setState(() => _error = error.message);
      } on Object {
        if (!mounted) return;
        if (revision != _taskRevision) continue;
        setState(() => _error = 'Не удалось прочитать задания.');
      }
      return;
    }
  }

  Future<void> _refreshVisible() =>
      _tab == _WorkbenchTab.profile ? _reloadHistory() : _reload();

  Future<void> _reloadHistory() {
    if (_historyRefresh case final current?) return current;
    final refresh = _readHistory().whenComplete(() {
      if (mounted) setState(() => _historyRefresh = null);
    });
    setState(() {
      _historyRefresh = refresh;
    });
    return refresh;
  }

  Future<void> _readHistory() async {
    try {
      final result = await widget.warehouse.completedTasks();
      if (!mounted) return;
      setState(() {
        _history = result;
        _historyError = null;
        for (final task in result) {
          _justCompleted.remove(task.id);
        }
      });
    } on WarehouseError catch (error) {
      if (mounted) setState(() => _historyError = error.message);
    } on Object {
      if (mounted) {
        setState(() => _historyError = 'Не удалось прочитать историю заданий.');
      }
    }
  }

  Future<WarehouseTask?> _open(
    WarehouseTask task, {
    bool fromRoute = false,
    bool sourceScanned = false,
  }) async {
    if (!task.done && !_shiftActive) {
      await _showQuickActions();
      return null;
    }
    WarehouseTask? completed;
    final fresh =
        !task.done &&
        !fromRoute &&
        !_started.contains(task.id) &&
        !_pending.containsKey(task.id);
    final savedProgress = _taskProgress[task.id];
    final progress =
        savedProgress != null && savedProgress.task.matchesExecution(task)
        ? savedProgress
        : TaskExecutionProgress(task);
    if (!task.done) _taskProgress[task.id] = progress;
    if (sourceScanned && task.type == TaskType.pick) {
      progress.sourceChecked = true;
    }
    if (fromRoute) setState(() => _started.add(task.id));
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskPage(
          task: task,
          warehouse: widget.warehouse,
          pending: _pending,
          progress: progress,
          demo: widget.demo,
          onAccepted: fresh
              ? () => setState(() => _started.add(task.id))
              : null,
          showMap: !fromRoute,
          onResolved: (result) {
            completed = result;
            if (!mounted) return;
            setState(() {
              _resolved.add(task.id);
              _taskProgress.remove(task.id);
              _started.remove(task.id);
              _tasks = _tasks.where((item) => item.id != task.id).toList();
              _taskRevision++;
              if (result != null) {
                _stockRevision++;
                _justCompleted[result.id] = result;
              }
            });
            unawaited(_reload());
          },
          returnLabel: fromRoute ? 'Продолжить маршрут' : 'К заданиям',
        ),
      ),
    );
    if (!mounted) return completed;
    if (task.done) {
      await _reloadHistory();
      return null;
    }
    // Discard any task snapshot requested before returning from the detail page.
    setState(() => _taskRevision++);
    if (_pending.containsKey(task.id)) {
      _ordersTab = _WorkbenchTab.active;
      if (_tab.isOrders) _goToTab(_ordersTab);
    }
    await _reload();
    return completed;
  }

  void _changeTab(_WorkbenchTab tab) {
    if (_tab == tab && !_voiceOpen) return;
    setState(() {
      _tab = tab;
      if (tab.isOrders) _ordersTab = tab;
      _voiceOpen = false;
    });
    unawaited(_refreshVisible());
  }

  void _goToTab(_WorkbenchTab tab) {
    _changeTab(tab);
    _pages.jumpToPage(tab.index);
  }

  void _selectDestination(int index) {
    if (index == 2) {
      unawaited(_showQuickActions());
    } else {
      _goToTab(
        _WorkbenchTab.values.firstWhere((tab) => tab.navigationIndex == index),
      );
    }
  }

  Future<void> _showQuickActions() async {
    if (_quickActionsOpen) return;
    _quickActionsOpen = true;
    final QuickAction? action;
    try {
      action = await showModalBottomSheet<QuickAction>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        backgroundColor: wmsPanel,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => SafeArea(
            top: false,
            child: WarehouseQuickActions(
              shiftActive: _shiftActive,
              hasPendingOutcome: _pending.isNotEmpty,
              changeShift: () async {
                if (_shiftActive) {
                  final confirmed = await _confirm(
                    context,
                    question: 'Точно хотите закончить смену?',
                    action: 'Закончить смену',
                  );
                  if (!confirmed || !mounted || !context.mounted) return;
                }
                setState(() => _shiftActive = !_shiftActive);
                update(() {});
              },
            ),
          ),
        ),
      );
    } finally {
      _quickActionsOpen = false;
    }
    if (!mounted) return;
    switch (action) {
      case QuickAction.operator:
        await _contactOperator();
      case QuickAction.voice:
        setState(() => _voiceOpen = true);
      case QuickAction.scan:
        await _scanPlacement();
      case null:
        break;
    }
  }

  bool _isNewPlacement(WarehouseTask task) =>
      task.type == TaskType.putaway &&
      !task.done &&
      task.plannedQty > 0 &&
      (task.to?.isNotEmpty ?? false) &&
      !_started.contains(task.id) &&
      !_resolved.contains(task.id) &&
      !_pending.containsKey(task.id);

  Future<List<WarehouseTask>> _newPlacements() async {
    await _reload();
    if (!mounted) return const [];
    if (_error case final message?) {
      throw WarehouseError('TASK_LIST_FAILED', message);
    }
    return _tasks.where(_isNewPlacement).toList();
  }

  Future<List<WarehouseTask>> _findPlacements(String code) async {
    final tasks = await _newPlacements();
    for (final (index, task) in tasks.indexed) {
      String productId;
      try {
        productId = (await widget.warehouse.scan(task.id, code)).id;
      } on WarehouseError catch (error) {
        switch (error.code) {
          case 'WRONG_PRODUCT' when error.productId != null:
            // The scan response identifies the catalog item even on a mismatch.
            productId = error.productId!;
          case 'TASK_NOT_FOUND' || 'TASK_ALREADY_COMPLETED':
            continue;
          case 'UNKNOWN_CODE':
            return const [];
          case 'INVALID_TYPE':
            throw const WarehouseError(
              'INVALID_TYPE',
              'Для поиска по штрихкоду обновите публикацию 1С.',
            );
          default:
            rethrow;
        }
      }
      return tasks
          .skip(index)
          .where((task) => task.productId == productId)
          .toList();
    }
    return const [];
  }

  Future<WarehouseTask?> _checkPlacement(
    WarehouseTask selected,
    String code,
  ) async {
    final current = (await _newPlacements())
        .where(selected.matchesExecution)
        .firstOrNull;
    if (current == null) return null;
    try {
      final product = await widget.warehouse.scan(current.id, code);
      return product.id == current.productId ? current : null;
    } on WarehouseError catch (error) {
      if (const {
        'TASK_NOT_FOUND',
        'TASK_ALREADY_COMPLETED',
        'UNKNOWN_CODE',
        'WRONG_PRODUCT',
      }.contains(error.code)) {
        return null;
      }
      rethrow;
    }
  }

  Future<void> _scanPlacement() async {
    if (!_shiftActive) return;
    final scanned = await Navigator.of(context).push<ScannedPlacement>(
      MaterialPageRoute(
        builder: (_) => ProductScanPage(
          findPlacements: _findPlacements,
          checkPlacement: _checkPlacement,
        ),
      ),
    );
    if (!mounted || scanned == null || !_shiftActive) return;
    final (:task, :code) = scanned;
    if (!_isNewPlacement(task)) {
      _notice('Задание уже недоступно. Отсканируйте товар снова.');
      return;
    }
    setState(() {
      _taskProgress[task.id] = TaskExecutionProgress(task)
        ..quantity = 1
        ..productCode = code;
      _started.add(task.id);
    });
    _goToTab(_WorkbenchTab.active);
    await _open(task);
  }

  Future<void> _contactOperator() async {
    final phone = await askOperatorNumber(context, _operatorPhone);
    if (!mounted || phone == null) return;
    _operatorPhone = phone;
    try {
      await _operatorChannel.invokeMethod<void>('dial', phone);
    } on PlatformException {
      if (mounted) _notice('Не удалось открыть приложение телефона.');
    } on MissingPluginException {
      if (mounted) _notice('Не удалось открыть приложение телефона.');
    }
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String question,
    required String action,
    String? message,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(question),
          content: message == null ? null : Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _signOut() async {
    if (_pending.isNotEmpty) {
      _notice('Сначала получите результат отправленного задания.');
      return;
    }
    if (_shiftActive) {
      final confirmed = await _confirm(
        context,
        question: 'Выйти из аккаунта?',
        action: 'Выйти',
        message: 'Активная смена будет завершена.',
      );
      if (!mounted || !confirmed) return;
    }
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _poll.cancel();
    _pages.dispose();
    widget.warehouse.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tasks = {
      for (final task in _tasks) task.id: task,
      for (final entry in _pending.entries) entry.key: entry.value.task,
    };
    final onOrders = _tab.isOrders && !_voiceOpen;
    final backToOrders = BackButton(onPressed: () => _goToTab(_ordersTab));
    return PopScope(
      canPop: onOrders && !_shiftActive && _pending.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!onOrders) {
          _goToTab(_ordersTab);
        } else {
          unawaited(_signOut());
        }
      },
      child: Theme(
        data: warehouseTheme,
        child: Scaffold(
          appBar: _voiceOpen
              ? warehouseAppBar('Голосовой запрос', leading: backToOrders)
              : switch (_tab) {
                  _WorkbenchTab.active => warehouseAppBar('Активные заказы'),
                  _WorkbenchTab.fresh => warehouseAppBar('Новые заказы'),
                  _WorkbenchTab.map => warehouseAppBar(
                    'Карта склада',
                    leading: backToOrders,
                  ),
                  _WorkbenchTab.profile => warehouseAppBar(
                    'Профиль',
                    leading: backToOrders,
                  ),
                },
          body: SafeArea(
            top: false,
            bottom: _voiceOpen,
            child: IndexedStack(
              index: _voiceOpen ? 1 : 0,
              children: [
                PageView(
                  controller: _pages,
                  onPageChanged: (index) =>
                      _changeTab(_WorkbenchTab.values[index]),
                  children: [
                    for (final stage in [OrderStage.active, OrderStage.fresh])
                      TaskList(
                        stage: stage,
                        tasks: tasks.values
                            .where(
                              (task) =>
                                  _started.contains(task.id) ==
                                  (stage == OrderStage.active),
                            )
                            .toList(),
                        demo: widget.demo,
                        shiftActive: _shiftActive,
                        loading: _taskRefresh != null,
                        error: _error,
                        pending: _pending,
                        refresh: _reload,
                        open: _open,
                      ),
                    MapPanel(
                      warehouse: widget.warehouse,
                      tasks: tasks.values.toList(),
                      active: _tab == _WorkbenchTab.map && !_voiceOpen,
                      demoRoute: widget.demoRoute,
                      stockRevision: _stockRevision,
                      openTask: (task, sourceScanned) => _open(
                        task,
                        fromRoute: true,
                        sourceScanned: sourceScanned,
                      ),
                      reloadTasks: _reload,
                    ),
                    WarehouseProfile(
                      username: widget.username,
                      shiftActive: _shiftActive,
                      history: [
                        ..._justCompleted.values.toList().reversed,
                        ...?_history,
                      ],
                      historyAvailable: _history != null,
                      loading: _historyRefresh != null,
                      error: _historyError,
                      refresh: _reloadHistory,
                      openTask: _open,
                      signOut: _signOut,
                    ),
                  ],
                ),
                VoicePanel(
                  warehouse: widget.warehouse,
                  active: _voiceOpen && _shiftActive,
                ),
              ],
            ),
          ),
          bottomNavigationBar: _voiceOpen
              ? null
              : NavigationBar(
                  key: const ValueKey('order-navigation'),
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                  selectedIndex: _tab.navigationIndex,
                  onDestinationSelected: _selectDestination,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.list_alt_outlined),
                      label: 'Активные',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.inbox_outlined),
                      label: 'Новые',
                    ),
                    NavigationDestination(
                      icon: CircleAvatar(
                        radius: 20,
                        backgroundColor: wmsOrange,
                        child: Icon(Icons.add, color: wmsBackground, size: 25),
                      ),
                      label: '',
                      tooltip: 'Быстрые действия',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.route_outlined),
                      label: 'Карта',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.person_outline),
                      label: 'Профиль',
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
