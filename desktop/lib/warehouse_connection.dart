import 'dart:async';

import 'package:flutter/material.dart';

import 'operator_screen.dart';
import 'warehouse_api.dart';
import 'warehouse_simulation_screen.dart';
import 'ui_kit/warehouse_theme.dart';
import 'ui_kit/theme_toggle.dart';

class WarehouseConnection extends StatefulWidget {
  const WarehouseConnection({super.key, required this.initialUrl});

  final String initialUrl;

  @override
  State<WarehouseConnection> createState() => _WarehouseConnectionState();
}

class _WarehouseConnectionState extends State<WarehouseConnection> {
  late String _address = widget.initialUrl;
  HttpWarehouseApi? _connected;
  String _operator = '';
  bool _shiftStarted = false;

  void _signOut() {
    if (!_shiftStarted) _connected?.close();
    setState(() {
      _connected = null;
      _operator = '';
      _shiftStarted = false;
    });
  }

  @override
  void dispose() {
    if (!_shiftStarted) _connected?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final api = _connected;
    if (api != null) {
      if (!_shiftStarted) {
        return _ShiftStart(
          operatorName: _operator,
          onStart: () => setState(() => _shiftStarted = true),
          onCancel: _signOut,
        );
      }
      return OperatorScreen(api: api, isDemo: false, onDisconnect: _signOut);
    }
    return _ConnectForm(
      address: _address,
      onConnect: (api, operatorName) => setState(() {
        _address = api.baseUrl.toString();
        _connected = api;
        _operator = operatorName;
      }),
    );
  }
}

class _ShiftStart extends StatefulWidget {
  const _ShiftStart({
    required this.operatorName,
    required this.onStart,
    required this.onCancel,
  });

  final String operatorName;
  final VoidCallback onStart;
  final VoidCallback onCancel;

  @override
  State<_ShiftStart> createState() => _ShiftStartState();
}

class _ShiftStartState extends State<_ShiftStart> {
  DateTime _time = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _time = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _pad(int value) => value.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('УмныйСклад'),
      actions: const [ThemeToggle()],
    ),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border.all(color: context.colors.border),
              borderRadius: BorderRadius.circular(AppRadius.dialog),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.xxl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.schedule_rounded,
                    color: context.colors.primaryStrong,
                    size: 32,
                  ),
                  const SizedBox(height: AppSpace.l),
                  Text(
                    'Начало смены',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpace.s),
                  Text(widget.operatorName, textAlign: TextAlign.center),
                  const SizedBox(height: AppSpace.xl),
                  Text(
                    '${_pad(_time.hour)}:${_pad(_time.minute)}',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                  Text(
                    '${_pad(_time.day)}.${_pad(_time.month)}.${_time.year}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpace.xl),
                  FilledButton(
                    onPressed: widget.onStart,
                    child: const Text('Начать смену'),
                  ),
                  TextButton(
                    onPressed: widget.onCancel,
                    child: const Text('Отмена'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ConnectForm extends StatefulWidget {
  const _ConnectForm({required this.address, required this.onConnect});

  final String address;
  final void Function(HttpWarehouseApi, String) onConnect;

  @override
  State<_ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<_ConnectForm> {
  final _form = GlobalKey<FormState>();
  late final _url = TextEditingController(text: widget.address);
  final _username = TextEditingController();
  final _password = TextEditingController();
  HttpWarehouseApi? _pending;
  String? _error;

  @override
  void dispose() {
    _pending?.close();
    _url.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_pending != null || !_form.currentState!.validate()) return;
    final api = HttpWarehouseApi(
      HttpWarehouseApi.parseBaseUrl(_url.text)!,
      username: _username.text.trim(),
      password: _password.text,
    );
    setState(() {
      _pending = api;
      _error = null;
    });
    try {
      await api.cells();
      if (!mounted) return;
      _pending = null;
      widget.onConnect(api, _username.text.trim());
    } catch (error) {
      if (!mounted) return;
      api.close();
      setState(() {
        _pending = null;
        _error = error is WarehouseApiException
            ? error.message
            : 'На этом адресе не удалось прочитать карту склада.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 450),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: context.colors.surface,
              border: Border.all(color: context.colors.border),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Подключение к 1С',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      const ThemeToggle(),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Введите адрес стенда и учётные данные оператора.',
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _url,
                    enabled: _pending == null,
                    decoration: const InputDecoration(
                      labelText: 'Адрес HTTP-сервиса',
                      hintText: 'https://wms.example.test/demo/hs/wms',
                    ),
                    validator: (value) =>
                        HttpWarehouseApi.parseBaseUrl(value ?? '') == null
                        ? 'Укажите HTTPS-адрес, оканчивающийся на /hs/wms.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _username,
                    enabled: _pending == null,
                    decoration: const InputDecoration(labelText: 'Логин 1С'),
                    validator: (value) =>
                        value == null ||
                            value.trim().isEmpty ||
                            value.contains(':')
                        ? 'Укажите логин без двоеточия.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    enabled: _pending == null,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Пароль'),
                    validator: (value) => value == null || value.isEmpty
                        ? 'Введите пароль.'
                        : null,
                    onFieldSubmitted: (_) => _connect(),
                  ),
                  if (_error case final error?) ...[
                    const SizedBox(height: 12),
                    Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _pending == null ? _connect : null,
                    child: Text(
                      _pending == null ? 'Подключиться' : 'Подключаемся…',
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => WarehouseSimulationScreen.open(context),
                    icon: const Icon(Icons.science_outlined),
                    label: const Text('Виртуальный склад'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
