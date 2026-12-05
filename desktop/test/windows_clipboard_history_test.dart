import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_warehouse_desktop/windows_clipboard_history.dart';

void main() {
  const missingScanCode = 0x1600000000;
  final control = LogicalKeyboardKey.controlLeft.keyId;
  final v = LogicalKeyboardKey.keyV.keyId;

  KeyData key(
    int physical,
    int logical,
    KeyEventType type, {
    bool synthesized = false,
  }) => KeyData(
    timeStamp: const Duration(milliseconds: 100),
    type: type,
    physical: physical,
    logical: logical,
    character: null,
    synthesized: synthesized,
  );

  test(
    'Windows clipboard history events paste once across Flutter variants',
    () {
      for (final (logical, type) in [
        (v, KeyEventType.down),
        (control, KeyEventType.up),
      ]) {
        final history = WindowsClipboardHistory();
        var pastes = 0;
        var forwarded = 0;
        final events = [
          key(missingScanCode, control, KeyEventType.down),
          key(0, 0, KeyEventType.down),
          key(missingScanCode, control, KeyEventType.up, synthesized: true),
          key(missingScanCode, logical, type),
          key(missingScanCode, v, KeyEventType.up),
        ];
        for (final event in events) {
          history.handle(event, (_) {
            forwarded++;
            return false;
          }, () => pastes++);
        }
        expect(pastes, 1);
        expect(forwarded, 1);
      }
    },
  );

  test('The ordinary keyboard events are sent through unmodified', () {
    final history = WindowsClipboardHistory();
    final event = key(
      PhysicalKeyboardKey.keyV.usbHidUsage,
      v,
      KeyEventType.down,
    );
    final consumed = history.handle(event, (forwarded) {
      expect(forwarded, same(event));
      return false;
    }, () => fail('Ordinary keys use the standard paste action.'));
    expect(consumed, isFalse);
  });
}
