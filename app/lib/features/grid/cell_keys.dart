import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../editing/cell_entry.dart';
import 'grid_providers.dart';

enum CellMoveKey { enter, tab, arrow }

/// How a key moves the selection to a neighbour cell, as in a spreadsheet:
/// Enter goes down and Tab right, Shift+Enter up and Shift+Tab left, and an
/// arrow its own way. `null` for any other key, a released key, or one held
/// with Ctrl, Alt or Meta; Shift+arrow is left to the selection of text.
({CellMoveKey key, AxisDirection direction})? cellMoveOf(KeyEvent event) {
  if (event is KeyUpEvent) return null;
  final keyboard = HardwareKeyboard.instance;
  if (keyboard.isControlPressed ||
      keyboard.isAltPressed ||
      keyboard.isMetaPressed) {
    return null;
  }
  final shift = keyboard.isShiftPressed;
  return switch (event.logicalKey) {
    LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => (
      key: CellMoveKey.enter,
      direction: shift ? AxisDirection.up : AxisDirection.down,
    ),
    LogicalKeyboardKey.tab => (
      key: CellMoveKey.tab,
      direction: shift ? AxisDirection.left : AxisDirection.right,
    ),
    LogicalKeyboardKey.arrowUp when !shift => (
      key: CellMoveKey.arrow,
      direction: AxisDirection.up,
    ),
    LogicalKeyboardKey.arrowDown when !shift => (
      key: CellMoveKey.arrow,
      direction: AxisDirection.down,
    ),
    LogicalKeyboardKey.arrowLeft when !shift => (
      key: CellMoveKey.arrow,
      direction: AxisDirection.left,
    ),
    LogicalKeyboardKey.arrowRight when !shift => (
      key: CellMoveKey.arrow,
      direction: AxisDirection.right,
    ),
    _ => null,
  };
}

/// Gives the keyboard to the selected cell of a type that is neither typed nor
/// searched in the cell (a boolean, a formula): Enter, Tab and the arrows move
/// from it too.
class CellKeyboardFocus extends ConsumerStatefulWidget {
  const CellKeyboardFocus({super.key, required this.cell, required this.child});

  final SelectedCell cell;
  final Widget child;

  @override
  ConsumerState<CellKeyboardFocus> createState() => _CellKeyboardFocusState();
}

class _CellKeyboardFocusState extends ConsumerState<CellKeyboardFocus> {
  late final _focus = FocusNode(onKeyEvent: _moveFromCell);
  late final CellEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = ref.read(cellEntryProvider.notifier);
    _entry.cellField = _focus;
  }

  @override
  void dispose() {
    // The next cell may have registered its own already.
    if (identical(_entry.cellField, _focus)) _entry.cellField = null;
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _moveFromCell(FocusNode node, KeyEvent event) {
    final move = cellMoveOf(event);
    if (move == null) return KeyEventResult.ignored;
    _entry.selectNeighbour(widget.cell, move.direction);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _focus, child: widget.child);
}
