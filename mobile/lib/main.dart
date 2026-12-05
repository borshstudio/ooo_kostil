import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'demo_warehouse.dart';
import 'map_panel.dart';
import 'task_list.dart';
import 'task_page.dart';
import 'voice_panel.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';
import 'warehouse_design.dart';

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
      _enter(api, demo: false, initialTasks: tasks);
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
    bool demoRoute = false,
    List<WarehouseTask>? initialTasks,
  }) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Workbench(
          warehouse: warehouse,
          demo: demo,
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

enum _WorkbenchPage { orders, voice, map, completed }

class Workbench extends StatefulWidget {
  const Workbench({
    super.key,
    required this.warehouse,
    required this.demo,
    this.demoRoute = false,
    this.initialTasks,
  });

  final Warehouse warehouse;
  final bool demo;
  final bool demoRoute;
  final List<WarehouseTask>? initialTasks;

  @override
  State<Workbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<Workbench> {
  final _pending = <String, ConfirmationAttempt>{};
  final _resolved = <String>{};
  final _started = <String>{};
  final _justCompleted = <String, WarehouseTask>{};
  List<WarehouseTask> _tasks = [];
  List<WarehouseTask> _history = [];
  late _WorkbenchPage _page = widget.demoRoute
      ? _WorkbenchPage.map
      : _WorkbenchPage.orders;
  OrderStage _stage = OrderStage.fresh;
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
      if (_page != _WorkbenchPage.voice &&
          ModalRoute.of(context)?.isCurrent == true) {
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
      _page == _WorkbenchPage.completed ? _reloadHistory() : _reload();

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
  }) async {
    WarehouseTask? completed;
    final fresh =
        !task.done &&
        !fromRoute &&
        !_started.contains(task.id) &&
        !_pending.containsKey(task.id);
    if (fromRoute) setState(() => _started.add(task.id));
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskPage(
          task: task,
          warehouse: widget.warehouse,
          pending: _pending,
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
    setState(() {
      _taskRevision++;
      if (_pending.containsKey(task.id)) _stage = OrderStage.active;
    });
    await _reload();
    return completed;
  }

  void _showPage(_WorkbenchPage page) {
    setState(() => _page = page);
    if (page != _WorkbenchPage.voice) unawaited(_refreshVisible());
  }

  void _selectStage(OrderStage stage) {
    setState(() => _stage = stage);
    unawaited(_refreshVisible());
  }

  @override
  void dispose() {
    _poll.cancel();
    widget.warehouse.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tasks = {
      for (final task in _tasks) task.id: task,
      for (final entry in _pending.entries) entry.key: entry.value.task,
    };
    final onOrders = _page == _WorkbenchPage.orders;
    final finished = _page == _WorkbenchPage.completed;
    final stage = finished ? OrderStage.done : _stage;
    final visibleTasks = switch (stage) {
      OrderStage.fresh =>
        tasks.values.where((task) => !_started.contains(task.id)).toList(),
      OrderStage.active =>
        tasks.values.where((task) => _started.contains(task.id)).toList(),
      OrderStage.done => [
        ..._justCompleted.values.toList().reversed,
        ..._history,
      ],
    };
    final backToOrders = BackButton(
      onPressed: () => _showPage(_WorkbenchPage.orders),
    );
    return PopScope(
      canPop: onOrders && _pending.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (!onOrders) {
          _showPage(_WorkbenchPage.orders);
        } else if (_pending.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Сначала получите результат отправленного задания.',
              ),
            ),
          );
        }
      },
      child: Theme(
        data: warehouseTheme,
        child: Scaffold(
          appBar: switch (_page) {
            _WorkbenchPage.orders => warehouseAppBar(
              switch (_stage) {
                OrderStage.active => 'Активные заказы',
                OrderStage.fresh => 'Новые заказы',
                OrderStage.done => 'Выполненные',
              },
              actions: [
                IconButton(
                  tooltip: 'Голос',
                  onPressed: () => _showPage(_WorkbenchPage.voice),
                  icon: const Icon(Icons.mic_none),
                ),
                IconButton(
                  tooltip: 'Выполненные',
                  onPressed: () => _showPage(_WorkbenchPage.completed),
                  icon: const Icon(Icons.check),
                ),
              ],
            ),
            _WorkbenchPage.voice => warehouseAppBar(
              'Голосовой запрос',
              leading: backToOrders,
            ),
            _WorkbenchPage.map => warehouseAppBar(
              'Карта склада',
              leading: backToOrders,
            ),
            _WorkbenchPage.completed => warehouseAppBar(
              'Выполненные',
              leading: backToOrders,
            ),
          },
          body: SafeArea(
            top: false,
            bottom: !onOrders,
            child: IndexedStack(
              index: switch (_page) {
                _WorkbenchPage.orders || _WorkbenchPage.completed => 0,
                _WorkbenchPage.voice => 1,
                _WorkbenchPage.map => 2,
              },
              children: [
                TaskList(
                  stage: stage,
                  tasks: visibleTasks,
                  demo: widget.demo,
                  loading: finished
                      ? _historyRefresh != null
                      : _taskRefresh != null,
                  error: finished ? _historyError : _error,
                  pending: _pending,
                  refresh: _refreshVisible,
                  open: _open,
                ),
                VoicePanel(
                  warehouse: widget.warehouse,
                  active: _page == _WorkbenchPage.voice,
                ),
                MapPanel(
                  warehouse: widget.warehouse,
                  tasks: tasks.values.toList(),
                  active: _page == _WorkbenchPage.map,
                  demoRoute: widget.demoRoute,
                  stockRevision: _stockRevision,
                  openTask: (task) => _open(task, fromRoute: true),
                  reloadTasks: _reload,
                ),
              ],
            ),
          ),
          bottomNavigationBar: onOrders
              ? NavigationBar(
                  key: const ValueKey('order-navigation'),
                  selectedIndex: _stage == OrderStage.active ? 0 : 1,
                  onDestinationSelected: (index) {
                    if (index == 2) {
                      _showPage(_WorkbenchPage.map);
                    } else {
                      _selectStage(
                        index == 0 ? OrderStage.active : OrderStage.fresh,
                      );
                    }
                  },
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.list_alt_outlined),
                      label: 'Активные',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.add),
                      label: 'Новые',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.route_outlined),
                      label: 'Карта',
                    ),
                  ],
                )
              : null,
        ),
      ),
    );
  }
}
