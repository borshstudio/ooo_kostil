import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'operator_placement.dart';
import 'placement_planner.dart';
import 'ui_kit/warehouse_theme.dart';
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
    this.initialType = OperationType.putaway,
    this.asPage = false,
  });

  final WarehouseApi api;
  final List<WarehouseCell> cells;
  final String? address;
  final Product? product;
  final OperationType initialType;
  final bool asPage;

  @override
  State<TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<TaskDialog> {
  var _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  var _sourceField = GlobalKey<FormFieldState<String>>();
  var _destinationField = GlobalKey<FormFieldState<String>>();
  late OperationType _type = widget.initialType;
  String? _productId;
  String? _from;
  String? _to;
  late Future<List<Product>> _products;
  Future<List<StockPosition>?>? _stock;
  bool _sending = false;
  bool _submissionUncertain = false;
  bool _checkedForCreation = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_type.requiresFrom) _from = widget.address;
    if (_type == OperationType.putaway) _to = widget.address;
    _productId = widget.product?.id;
    _products = widget.api.products('');
    _updateStock();
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending ||
        (_submissionUncertain && !_checkedForCreation) ||
        !_form.currentState!.validate()) {
      return;
    }
    final draft = TaskDraft(
      type: _type,
      productId: _productId!,
      quantity: int.parse(_quantity.text),
      from: _type.requiresFrom ? _from : null,
      to: _type.requiresTo ? _to : null,
    );
    setState(() {
      _sending = true;
      _submissionUncertain = false;
      _checkedForCreation = false;
      _error = null;
    });
    Set<String>? known;
    try {
      known = (await widget.api.openTasks()).map((task) => task.id).toSet();
      if (!mounted) return;
      final result = await widget.api.createTask(draft);
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      if (error is TaskSubmissionUncertain && known != null) {
        await _checkCreation(draft, known);
        return;
      }
      setState(() {
        _sending = false;
        _error = error is WarehouseApiException
            ? error.message
            : 'Не удалось получить подтверждение от сервера.';
      });
    }
  }

  Future<void> _checkCreation(TaskDraft draft, Set<String> known) async {
    setState(
      () => _error = 'Не получили ответ. Проверяем, создано ли задание…',
    );
    List<WarehouseTask> matches;
    try {
      final open = await widget.api.openTasks();
      matches = open
          .where(
            (task) =>
                !known.contains(task.id) &&
                task.type == draft.type &&
                task.productId == draft.productId &&
                task.plannedQuantity == draft.quantity &&
                task.from == draft.from &&
                task.to == draft.to,
          )
          .toList();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _submissionUncertain = true;
        _error =
            'Не удалось проверить, создано ли задание. Проверьте список заданий.';
      });
      return;
    }
    if (!mounted) return;
    if (matches.length == 1) {
      Navigator.of(context).pop(matches.single);
    } else {
      setState(() {
        _sending = false;
        _submissionUncertain = true;
        _checkedForCreation = matches.isEmpty;
        _error = matches.isEmpty
            ? 'В списке открытых нет нового задания с этими данными.'
            : 'Найдено несколько похожих заданий. Проверьте список.';
      });
    }
  }

  Future<void> _fillByVoice(List<Product> products) async {
    final voice = await showDialog<VoiceTask>(
      context: context,
      builder: (_) => VoiceTaskDialog(products: products, cells: widget.cells),
    );
    if (!mounted || voice == null) return;
    setState(() {
      _type = voice.type;
      _productId = voice.productId;
      _quantity.text = voice.quantity.toString();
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
              Semantics(
                liveRegion: true,
                child: Text(
                  'В $_from сейчас $available шт. Задание можно создать, '
                  'но подтверждение будет отклонено.',
                  style: TextStyle(color: context.colors.warning),
                ),
              ),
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
  Widget build(BuildContext context) {
    final form = SizedBox(
      width: 472,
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
                        DropdownMenuItem(value: type, child: Text(type.label)),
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
                  if (_type == OperationType.putaway &&
                      matchesOrganizerLayout(widget.cells) &&
                      _productId != null &&
                      (int.tryParse(_quantity.text) ?? 0) > 0 &&
                      (int.tryParse(_quantity.text) ?? 0) <= maxPlannedQuantity)
                    _PlacementSuggestion(
                      key: ValueKey((_productId, _quantity.text)),
                      api: widget.api,
                      products: products,
                      productId: _productId!,
                      quantity: int.parse(_quantity.text),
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
    );
    final actions = <Widget>[
      TextButton(
        onPressed: _sending ? null : () => Navigator.pop(context),
        child: Text(_submissionUncertain ? 'Закрыть' : 'Отмена'),
      ),
      if (_submissionUncertain && !_checkedForCreation)
        FilledButton(
          onPressed: () => Navigator.pop(context, TaskDialogAction.reviewTasks),
          child: const Text('Проверить задания'),
        )
      else
        FilledButton(
          onPressed: _sending
              ? null
              : () {
                  if (_form.currentState != null) _submit();
                },
          child: Text(
            _sending
                ? 'Создаём…'
                : _checkedForCreation
                ? 'Создать снова'
                : 'Создать задание',
          ),
        ),
    ];
    return PopScope(
      canPop: !_sending,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
            if (_form.currentState != null && !_submissionUncertain) _submit();
          },
        },
        child: widget.asPage
            ? Scaffold(
                appBar: AppBar(
                  title: const Text('Новое задание'),
                  leading: BackButton(onPressed: _sending ? () {} : null),
                ),
                body: Align(
                  alignment: Alignment.topCenter,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpace.xl),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.colors.surface,
                          border: Border.all(color: context.colors.border),
                          borderRadius: BorderRadius.circular(AppRadius.dialog),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpace.xl),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              form,
                              const SizedBox(height: AppSpace.l),
                              Wrap(
                                alignment: WrapAlignment.end,
                                spacing: AppSpace.s,
                                children: actions,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : AlertDialog(
                title: const Text('Новое задание'),
                content: form,
                actions: actions,
              ),
      ),
    );
  }
}

class _PlacementSuggestion extends StatefulWidget {
  const _PlacementSuggestion({
    super.key,
    required this.api,
    required this.products,
    required this.productId,
    required this.quantity,
    required this.enabled,
    required this.onApply,
  });
  final WarehouseApi api;
  final List<Product> products;
  final String productId;
  final int quantity;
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
            const Text(
              'Не удалось сверить данные склада. Можно повторить расчёт.',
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
