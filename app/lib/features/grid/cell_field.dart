import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/workbook_fields.dart';
import '../editing/cell_entry.dart';
import 'cell_keys.dart';
import 'grid_providers.dart';

/// Takes the place of the text of the selected cell, as in the mockup: the user
/// types in the cell itself.
///
/// It has the font, the size and the alignment of the text it replaces, which
/// therefore does not move when the cell turns into an input field. Its content
/// is that of [CellEntry], shared with the edit bar.
///
/// As in a spreadsheet, the arrows confirm the input and move to the neighbour
/// cell, until a click in the selected cell or F2 starts editing its text: they
/// then move the cursor.
class CellField extends ConsumerStatefulWidget {
  const CellField({
    super.key,
    required this.cell,
    required this.style,
    required this.textAlign,
    required this.wrap,
  });

  final SelectedCell cell;
  final TextStyle style;
  final TextAlign textAlign;
  final bool wrap;

  static const double _cursorWidth = 2;

  /// Room that an input field reserves for its cursor at the end of the text:
  /// the cursor and a 1 px gap. The cell adds it to the right of the field, so
  /// that a centered or right-aligned text stays where it was displayed.
  static const double caretMargin = _cursorWidth + 1;

  @override
  ConsumerState<CellField> createState() => _CellFieldState();
}

class _CellFieldState extends ConsumerState<CellField> {
  late final _focus = FocusNode(onKeyEvent: _moveFromCell);
  late final CellEntry _entry;

  @override
  void initState() {
    super.initState();
    _entry = ref.read(cellEntryProvider.notifier);
    _entry.cellField = _focus;
    _entry.editingTextInCell = false;
    WorkbookFields.register(_focus, pending: () => _entry.pending);
  }

  @override
  void dispose() {
    // The next cell may have registered its field already.
    if (identical(_entry.cellField, _focus)) _entry.cellField = null;
    WorkbookFields.unregister(_focus);
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _moveFromCell(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.f2) {
      _editText();
      _entry.controller.selection = TextSelection.collapsed(
        offset: _entry.controller.text.length,
      );
      return KeyEventResult.handled;
    }
    final move = cellMoveOf(event);
    switch (move) {
      case null:
      // Enter alone is the action of the field: see onSubmitted.
      case (key: CellMoveKey.enter, direction: AxisDirection.down):
      case (key: CellMoveKey.arrow, direction: _) when _entry.editingTextInCell:
        return KeyEventResult.ignored;
      case (key: _, :final direction):
        unawaited(_entry.submit(widget.cell, _focus, towards: direction));
        return KeyEventResult.handled;
    }
  }

  void _editText() => _entry.editingTextInCell = true;

  @override
  Widget build(BuildContext context) {
    // The exact style of the replaced text: the one `Text` would have computed
    // here, without inheriting anything from the default style of input fields.
    final style = DefaultTextStyle.of(context).style
        .merge(widget.style)
        .copyWith(inherit: false);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _entry.cancel,
      },
      child: TextField(
        controller: _entry.controller,
        focusNode: _focus,
        style: style,
        // Like `Text`: the line height is that of the text.
        strutStyle: StrutStyle.disabled,
        cursorWidth: CellField._cursorWidth,
        textAlign: widget.textAlign,
        maxLines: widget.wrap ? null : 1,
        // Enter confirms, even on several lines.
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.done,
        // Neither frame nor padding: the frame is that of the selected cell.
        decoration: null,
        scrollPadding: EdgeInsets.zero,
        // Getting focus back, after a menu, leaves the cursor where it was.
        // When needed, [CellEntry] selects the text.
        selectAllOnFocus: false,
        // Enter keeps the focus: the next row takes it at the next frame, and
        // nothing typed in between is lost.
        onEditingComplete: () {},
        onSubmitted: (_) => _entry.submit(widget.cell, _focus),
        // The first click selects the cell; a click in the selected cell
        // places the cursor in its text.
        onTap: _editText,
      ),
    );
  }
}
