import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'operator_placement.dart';
import 'placement_planner.dart';
import 'voice_task.dart';
import 'voice_task_dialog.dart';
import 'warehouse.dart';
import 'warehouse_api.dart';

enum TaskDialogAction { reviewTasks }

class TaskDialog extends StatefulWidget {
  const TaskDialog({
    super.key,
    required this.api,
    required this.cells,
    this.address,
    this.product,
  });

  final WarehouseApi api;
  final List<WarehouseCell> cells;
  final String? address;
  final Product? product;

  @override
  State<TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<TaskDialog> {
  var _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  var _sourceField = GlobalKey<FormFieldState<String>>();
  var _destinationField = GlobalKey<FormFieldState<String>>();
  OperationType _type = OperationType.putaway;
  String? _productId;
  String? _from;
  String? _to;
  late Future<List<Product>> _products;
  Future<List<StockPosition>?>? _stock;
  bool _sending = false;
  bool _submissionUncertain = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _to = widget.address;
    _productId = widget.product?.id;
    _products = widget.api.products('');
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending || !_form.currentState!.validate()) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await widget.api.createTask(
        TaskDraft(
          type: _type,
          productId: _productId!,
          quantity: int.parse(_quantity.text),
          from: _type.requiresFrom ? _from : null,
          to: _type.requiresTo ? _to : null,
        ),
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _submissionUncertain = error is TaskSubmissionUncertain;
        _error = error is WarehouseApiException
            ? error.message
            : 'Не удалось получить подтверждение от сервера.';
      });
    }
  }

  Future<void> _fillByVoice(List<Product> products) async {
    final voice = await showDialog<VoiceTask>(
      context: context,
      builder: (_) => VoiceTaskDialog(
        products: products,
        cells: widget.cells,
        api: widget.api,
        defaultSource: _from ?? widget.address,
      ),
    );
    if (!mounted || voice == null) return;
    setState(() {
      _type = voice.type;
      _productId = voice.productId;
      _quantity.text = voice.quantity?.toString() ?? '';
      _from = voice.from ?? (_type.requiresFrom ? widget.address : null);
      _to =
          voice.to ?? (_type == OperationType.putaway ? widget.address : null);
      if (_type == OperationType.move && _from == _to) _from = null;
      _error = null;
      _form = GlobalKey<FormState>();
      _sourceField = GlobalKey<FormFieldState<String>>();
      _destinationField = GlobalKey<FormFieldState<String>>();
      _updateStock();
    });
  }

  void _updateStock() {
    final id = _productId;
    _stock = _type.requiresFrom && id != null ? _readStock(id) : null;
  }

  Future<List<StockPosition>?> _readStock(String productId) async {
    try {
      return await widget.api.stock(productId);
    } on WarehouseApiException {
      return null;
    }
  }

  Widget _address(
    String label,
    String? value,
    ValueChanged<String?> update, {
    Key? key,
  }) => DropdownButtonFormField<String>(
    key: key ?? ValueKey(label),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final cell in widget.cells)
        DropdownMenuItem(value: cell.address, child: Text(cell.address)),
    ],
    onChanged: _sending ? null : (value) => setState(() => update(value)),
    validator: (value) {
      if (value == null) return 'Выберите ячейку';
      if (_type == OperationType.move && _from == _to) {
        return 'Укажите разные ячейки';
      }
      return null;
    },
  );

  Widget _stockSuggestion() {
    final quantity = int.tryParse(_quantity.text) ?? 0;
    if (_stock == null || _from == null || quantity <= 0) {
      return const SizedBox.shrink();
    }
    return FutureBuilder(
      future: _stock,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.data == null) {
          return const SizedBox.shrink();
        }
        final positions = snapshot.data!;
        final available = positions
            .where((position) => position.address == _from)
            .fold(0, (total, position) => total + position.quantity);
        if (available >= quantity) return const SizedBox.shrink();
        final alternatives =
            positions
                .where(
                  (position) =>
                      position.address != _from &&
                      position.address != _to &&
                      position.quantity >= quantity &&
                      widget.cells.any(
                        (cell) => cell.address == position.address,
                      ),
                )
                .toList()
              ..sort((a, b) => a.address.compareTo(b.address));
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('В ячейке $_from доступно $available шт.'),
              if (alternatives.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final option in alternatives)
                      ActionChip(
                        label: Text(
                          '${option.address} · ${option.quantity} шт.',
                        ),
                        onPressed: _sending
                            ? null
                            : () => _sourceField.currentState?.didChange(
                                option.address,
                              ),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: AlertDialog(
      title: const Text('Новое задание'),
      content: SizedBox(
        width: 430,
        child: FutureBuilder(
          future: _products,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Не удалось загрузить список товаров.'),
                  TextButton(
                    onPressed: () =>
                        setState(() => _products = widget.api.products('')),
                    child: const Text('Повторить'),
                  ),
                ],
              );
            }
            final products = snapshot.data!;
            return Form(
              key: _form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        onPressed: _sending || _submissionUncertain
                            ? null
                            : () => _fillByVoice(products),
                        icon: const Icon(Icons.mic_none),
                        label: const Text('Заполнить голосом'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<OperationType>(
                      initialValue: _type,
                      decoration: const InputDecoration(labelText: 'Операция'),
                      items: [
                        for (final type in OperationType.values)
                          DropdownMenuItem(
                            value: type,
                            child: Text(type.label),
                          ),
                      ],
                      onChanged: _sending
                          ? null
                          : (type) => setState(() {
                              _type = type!;
                              if (_type.requiresFrom) {
                                _from ??= widget.address;
                              }
                              if (_type == OperationType.move && _to == _from) {
                                _to = null;
                              }
                              if (_type == OperationType.putaway) {
                                _to ??= widget.address;
                              }
                              _updateStock();
                            }),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: products.any((p) => p.id == _productId)
                          ? _productId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Товар'),
                      items: [
                        for (final product in products)
                          DropdownMenuItem(
                            value: product.id,
                            child: Text(product.name),
                          ),
                      ],
                      onChanged: _sending
                          ? null
                          : (value) => setState(() {
                              _productId = value;
                              _updateStock();
                            }),
                      validator: (value) =>
                          value == null ? 'Выберите товар' : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _quantity,
                      enabled: !_sending,
                      decoration: const InputDecoration(
                        labelText: 'Плановое количество',
                        suffixText: 'шт.',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        final number = int.tryParse(value ?? '');
                        return number == null ||
                                number < 1 ||
                                number > maxPlannedQuantity
                            ? 'Введите целое число от 1 до 999 999 999.'
                            : null;
                      },
                    ),
                    if (_type.requiresFrom) ...[
                      const SizedBox(height: 14),
                      _address(
                        'Откуда',
                        _from,
                        (value) => _from = value,
                        key: _sourceField,
                      ),
                    ],
                    if (_type.requiresTo) ...[
                      const SizedBox(height: 14),
                      _address(
                        'Куда',
                        _to,
                        (value) => _to = value,
                        key: _destinationField,
                      ),
                    ],
                    if (_type.requiresTo &&
                        (!_type.requiresFrom || _from != null) &&
                        matchesOrganizerLayout(widget.cells) &&
                        _productId != null &&
                        (int.tryParse(_quantity.text) ?? 0) > 0 &&
                        (int.tryParse(_quantity.text) ?? 0) <=
                            maxPlannedQuantity)
                      _PlacementSuggestion(
                        key: ValueKey((
                          _type,
                          _productId,
                          _quantity.text,
                          _from,
                        )),
                        api: widget.api,
                        products: products,
                        productId: _productId!,
                        quantity: int.parse(_quantity.text),
                        fromAddress: _type.requiresFrom ? _from : null,
                        enabled: !_sending && !_submissionUncertain,
                        onApply: (address) =>
                            _destinationField.currentState?.didChange(address),
                      ),
                    if (_type.requiresFrom) _stockSuggestion(),
                    if (_error case final error?) ...[
                      const SizedBox(height: 14),
                      Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: Text(_submissionUncertain ? 'Закрыть' : 'Отмена'),
        ),
        if (_submissionUncertain)
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, TaskDialogAction.reviewTasks),
            child: const Text('Проверить задания'),
          )
        else
          FilledButton(
            onPressed: _sending
                ? null
                : () {
                    if (_form.currentState != null) _submit();
                  },
            child: Text(_sending ? 'Создаём…' : 'Создать задание'),
          ),
      ],
    ),
  );
}

class _PlacementSuggestion extends StatefulWidget {
  const _PlacementSuggestion({
    super.key,
    required this.api,
    required this.products,
    required this.productId,
    required this.quantity,
    required this.fromAddress,
    required this.enabled,
    required this.onApply,
  });
  final WarehouseApi api;
  final List<Product> products;
  final String productId;
  final int quantity;
  final String? fromAddress;
  final bool enabled;
  final ValueChanged<String> onApply;
  @override
  State<_PlacementSuggestion> createState() => _PlacementSuggestionState();
}

class _PlacementSuggestionState extends State<_PlacementSuggestion> {
  Future<({PlacementAdvice plan, String basis})?>? _calculation;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _calculation,
    builder: (context, snapshot) {
      final waiting = snapshot.connectionState == ConnectionState.waiting;
      final result = snapshot.data;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            icon: const Icon(Icons.lightbulb_outline),
            label: Text(
              waiting ? 'Сверяем остатки…' : 'Подобрать по схеме организаторов',
            ),
            onPressed: !widget.enabled || waiting
                ? null
                : () {
                    final product = widget.products.firstWhere(
                      (p) => p.id == widget.productId,
                    );
                    final calculation = suggestOperatorPlacement(
                      widget.api,
                      product,
                      widget.quantity,
                      fromAddress: widget.fromAddress,
                      uniqueName:
                          widget.products
                              .where((p) => p.name == product.name)
                              .length ==
                          1,
                    );
                    setState(() {
                      _calculation = calculation;
                    });
                  },
          ),
          if (!waiting && snapshot.hasError)
            Text(
              snapshot.error is WarehouseApiException
                  ? (snapshot.error as WarehouseApiException).message
                  : 'Не удалось сверить данные склада. Можно повторить расчёт.',
            ),
          if (snapshot.connectionState == ConnectionState.done &&
              !snapshot.hasError &&
              result == null)
            const Text('Партия целиком не помещается ни по одному адресу.'),
          if (!waiting && result != null) ...[
            Text(
              '${result.basis} Профиль организаторов: 100 шт. на ячейку, один уровень. '
              'Оценка посещений: ${result.plan.visits}, невыполнимых заданий: ${result.plan.missed}.',
            ),
            Text(result.plan.comparison),
            OutlinedButton(
              onPressed: widget.enabled
                  ? () => widget.onApply(result.plan.moves.single.address)
                  : null,
              child: Text('Выбрать ${result.plan.moves.single.address}'),
            ),
          ],
        ],
      );
    },
  );
}
