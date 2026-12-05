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

  @override
  Widget build(BuildContext context) {
    final api = _connected;
    if (api != null) {
      return OperatorScreen(
        api: api,
        isDemo: false,
        onDisconnect: () => setState(() => _connected = null),
      );
    }
    return _ConnectForm(
      address: _address,
      onConnect: (api) => setState(() {
        _address = api.baseUrl.toString();
        _connected = api;
      }),
    );
  }
}

class _ConnectForm extends StatefulWidget {
  const _ConnectForm({required this.address, required this.onConnect});

  final String address;
  final ValueChanged<HttpWarehouseApi> onConnect;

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
      widget.onConnect(api);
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
