import 'dart:async';

import 'package:flutter/material.dart';

import 'demo_warehouse.dart';
import 'map_panel.dart';
import 'task_page.dart';
import 'voice_panel.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';

void main() => runApp(const WarehouseApp());

class WarehouseApp extends StatelessWidget {
  const WarehouseApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'УмныйСклад',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF146756)),
      scaffoldBackgroundColor: const Color(0xFFF4F7F5),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      cardTheme: const CardThemeData(color: Colors.white, elevation: 0),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
      ),
    ),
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('УмныйСклад')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Подключение к складу',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _url,
          enabled: !_connecting,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'URL сервиса 1С'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _user,
          enabled: !_connecting,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Логин 1С'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _password,
          enabled: !_connecting,
          obscureText: true,
          onSubmitted: (_) => _connect(),
          decoration: const InputDecoration(labelText: 'Пароль 1С'),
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
          child: Text(_connecting ? 'Проверяем подключение…' : 'Подключиться'),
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
  List<WarehouseTask> _tasks = [];
  late int _tab = widget.demoRoute ? 2 : 0;
  Future<void>? _taskRefresh;
  int _taskRevision = 0;
  int _stockRevision = 0;
  String? _error;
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
      if (_tab != 1 && ModalRoute.of(context)?.isCurrent == true) {
        unawaited(_reload());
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

  Future<WarehouseTask?> _open(
    WarehouseTask task, {
    bool fromRoute = false,
  }) async {
    WarehouseTask? completed;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => TaskPage(
          task: task,
          warehouse: widget.warehouse,
          pending: _pending,
          demo: widget.demo,
          onResolved: (result) {
            completed = result;
            if (!mounted) return;
            setState(() {
              _resolved.add(task.id);
              _tasks = _tasks.where((item) => item.id != task.id).toList();
              _taskRevision++;
              if (result != null) _stockRevision++;
            });
            unawaited(_reload());
          },
          returnLabel: fromRoute ? 'Продолжить маршрут' : 'К заданиям',
        ),
      ),
    );
    if (!mounted) return completed;
    // Discard any task snapshot requested before returning from the detail page.
    setState(() => _taskRevision++);
    await _reload();
    return completed;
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
    final loading = _taskRefresh != null;
    final theme = Theme.of(context);
    return PopScope(
      canPop: _pending.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _pending.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Сначала получите результат отправленного задания.',
              ),
            ),
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.demo ? 'УмныйСклад · Демо' : 'УмныйСклад'),
          actions: [
            if (_tab == 0)
              IconButton(
                tooltip: 'Обновить',
                onPressed: loading ? null : _reload,
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        body: IndexedStack(
          index: _tab,
          children: [
            RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    'Открытые задания',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 16),
                  if (loading) const LinearProgressIndicator(),
                  if (_error case final error?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        error,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  if (tasks.isEmpty && !loading && _error == null)
                    const Text('Открытых заданий пока нет.'),
                  for (final task in tasks.values)
                    Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        leading: Icon(switch (task.type) {
                          TaskType.putaway => Icons.move_to_inbox_outlined,
                          TaskType.move => Icons.swap_horiz,
                          TaskType.pick => Icons.inventory_2_outlined,
                        }),
                        title: Text('${task.type.label} · №${task.id}'),
                        subtitle: Text(
                          '${task.productName}\n${task.route} · ${task.plannedQty} шт.'
                          '${_pending.containsKey(task.id) ? '\nОжидает проверки результата' : ''}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(task),
                      ),
                    ),
                ],
              ),
            ),
            VoicePanel(warehouse: widget.warehouse, active: _tab == 1),
            MapPanel(
              warehouse: widget.warehouse,
              tasks: tasks.values.toList(),
              active: _tab == 2,
              demoRoute: widget.demoRoute,
              stockRevision: _stockRevision,
              openTask: (task) => _open(task, fromRoute: true),
              reloadTasks: _reload,
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (index) {
            setState(() => _tab = index);
            if (index != 1) unawaited(_reload());
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.fact_check_outlined),
              label: 'Задания',
            ),
            NavigationDestination(icon: Icon(Icons.mic_none), label: 'Голос'),
            NavigationDestination(
              icon: Icon(Icons.route_outlined),
              label: 'Карта',
            ),
          ],
        ),
      ),
    );
  }
}
