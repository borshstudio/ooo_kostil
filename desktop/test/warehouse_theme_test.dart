import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/main.dart';
import 'package:smart_warehouse_desktop/ui_kit/warehouse_theme.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return (math.max(first, second) + .05) / (math.min(first, second) + .05);
}

void main() {
  for (final (name, c) in [
    ('светлая', AppColors.light),
    ('тёмная', AppColors.dark),
  ]) {
    test('Контраст токенов: $name', () {
      for (final (label, foreground, background) in [
        ('text/bg', c.text, c.bg),
        ('text/surface', c.text, c.surface),
        ('textSecondary/surface', c.textSecondary, c.surface),
        ('onPrimary/primary', c.onPrimary, c.primary),
        ('primaryStrong/surface', c.primaryStrong, c.surface),
        ('primaryStrong/primaryContainer', c.primaryStrong, c.primaryContainer),
        ('text/primaryContainer', c.text, c.primaryContainer),
        ('success/successBg', c.success, c.successBg),
        ('warning/warningBg', c.warning, c.warningBg),
        ('danger/dangerBg', c.danger, c.dangerBg),
        ('info/infoBg', c.info, c.infoBg),
        ('onDanger/danger', c.onDanger, c.danger),
        ('typePutaway/typePutawayBg', c.typePutaway, c.typePutawayBg),
        ('typeMove/typeMoveBg', c.typeMove, c.typeMoveBg),
        ('typePick/typePickBg', c.typePick, c.typePickBg),
      ]) {
        expect(
          _contrast(foreground, background),
          greaterThanOrEqualTo(
            c == AppColors.dark && label == 'onPrimary/primary' ? 3 : 4.5,
          ),
          reason: label,
        );
      }
      expect(_contrast(c.borderStrong, c.surface), greaterThanOrEqualTo(3));
    });
  }

  testWidgets('Тема применяется при первом кадре и сохраняет введённый адрес', (
    tester,
  ) async {
    final selected = <ThemeMode>[];
    await tester.pumpWidget(
      WarehouseApp(
        api: null,
        initialTheme: ThemeMode.dark,
        onThemeChanged: (mode) async => selected.add(mode),
      ),
    );
    final fields = find.byType(TextFormField);
    expect(Theme.of(tester.element(fields.first)).brightness, Brightness.dark);
    await tester.enterText(fields.first, 'https://example.test/hs/wms');
    await tester.tap(find.byTooltip('Тема · Ctrl+Shift+L'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Светлая'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(fields.first)).brightness, Brightness.light);
    expect(selected, [ThemeMode.light]);
    expect(find.text('https://example.test/hs/wms'), findsOneWidget);
  });
}
