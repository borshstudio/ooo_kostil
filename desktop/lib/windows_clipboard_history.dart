import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class WindowsClipboardHistory {
  static final instance = WindowsClipboardHistory();

  // Windows can send a history selection with a missing scan code.
  static const _missingScanCode = 0x1600000000;
  final _control = LogicalKeyboardKey.controlLeft.keyId;
  final _v = LogicalKeyboardKey.keyV.keyId;
  Duration? _historyControl;
  VoidCallback? pasteInWebView;

  void install() {
    final dispatcher = PlatformDispatcher.instance;
    final original = dispatcher.onKeyData;
    if (original != null) {
      dispatcher.onKeyData = (data) => handle(data, original, _paste);
    }
  }

  bool handle(KeyData data, KeyDataCallback forward, VoidCallback paste) {
    if (data.physical == 0 && data.logical == 0) return forward(data);
    if (data.physical != _missingScanCode) {
      _historyControl = null;
      return forward(data);
    }
    if (data.synthesized) return true;
    if (data.logical == _control && data.type == KeyEventType.down) {
      _historyControl = data.timeStamp;
      return true;
    }
    final start = _historyControl;
    _historyControl = null;
    if (start != null &&
        data.timeStamp - start <= const Duration(milliseconds: 250)) {
      // Flutter versions differ on the logical key reported for the paste.
      if ((data.logical == _v && data.type == KeyEventType.down) ||
          (data.logical == _control && data.type == KeyEventType.up)) {
        paste();
      }
    }
    return true;
  }

  void _paste() {
    final context = FocusManager.instance.primaryFocus?.context;
    const intent = PasteTextIntent(SelectionChangedCause.keyboard);
    if (context != null &&
        Actions.maybeFind<PasteTextIntent>(context) != null) {
      Actions.maybeInvoke(context, intent);
    } else {
      pasteInWebView?.call();
    }
  }
}
