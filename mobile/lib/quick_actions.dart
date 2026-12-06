import 'package:flutter/material.dart';

import 'warehouse_design.dart';

enum QuickAction { operator, voice, scan }

class WarehouseQuickActions extends StatelessWidget {
  const WarehouseQuickActions({
    super.key,
    required this.shiftActive,
    required this.hasPendingOutcome,
    required this.changeShift,
  });

  final bool shiftActive;
  final bool hasPendingOutcome;
  final VoidCallback changeShift;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Быстрые действия', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _QuickActionButton(
              label: 'Связь с оператором',
              icon: Icons.support_agent,
              onPressed: () => Navigator.pop(context, QuickAction.operator),
            ),
            _QuickActionButton(
              label: 'Голосовые команды',
              icon: Icons.mic_none,
              onPressed: shiftActive
                  ? () => Navigator.pop(context, QuickAction.voice)
                  : null,
            ),
            _QuickActionButton(
              label: 'Отсканировать товар',
              icon: Icons.qr_code_scanner,
              onPressed: shiftActive
                  ? () => Navigator.pop(context, QuickAction.scan)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          shiftActive
              ? 'Смена активна'
              : 'Начните смену, чтобы выполнять задания.',
          style: TextStyle(color: shiftActive ? wmsGreen : wmsMuted),
        ),
        const SizedBox(height: 8),
        if (hasPendingOutcome)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Сначала получите результат отправленного задания.'),
          ),
        if (shiftActive)
          OutlinedButton(
            onPressed: hasPendingOutcome ? null : changeShift,
            child: const Text('Закончить смену'),
          )
        else
          FilledButton(
            onPressed: changeShift,
            child: const Text('Начать смену'),
          ),
      ],
    ),
  );
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        IconButton.filled(
          tooltip: label,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(56),
            backgroundColor: const Color(0xFF38211B),
            foregroundColor: wmsAccent,
            shape: const CircleBorder(),
          ),
          onPressed: onPressed,
          icon: Icon(icon),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: onPressed == null ? wmsMuted : wmsText,
              fontSize: 12,
            ),
          ),
        ),
      ],
    ),
  );
}
