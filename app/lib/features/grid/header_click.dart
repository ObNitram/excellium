import 'package:flutter/services.dart';

/// What a click on a column header or a row number does to the columns or rows
/// already selected whole.
enum HeaderClick {
  /// Selects the clicked one alone.
  plain,

  /// Ctrl+click (Cmd+click on macOS): adds the clicked one to the selection,
  /// or takes it out.
  toggling,

  /// Shift+click: selects every one from the anchor, the last one clicked
  /// without Shift, to the clicked one.
  extending;

  /// Read when the click happens: the keys held down at that moment.
  static HeaderClick fromKeyboard() {
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isShiftPressed) return extending;
    if (keyboard.isControlPressed || keyboard.isMetaPressed) return toggling;
    return plain;
  }
}
