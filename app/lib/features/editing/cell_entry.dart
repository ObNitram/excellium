import 'dart:async';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../grid/grid_providers.dart';
import '../views/view_providers.dart';

/// Whether the text and the cursor appear in the cell itself as soon as it is
/// selected.
///
/// The other types are set differently: pills of a category, checkbox of a
/// boolean, search of a reference, formula of the column.
bool typedInCell(ColumnType type) => switch (type) {
  ColumnType.text ||
  ColumnType.number ||
  ColumnType.percent ||
  ColumnType.quantity ||
  ColumnType.date ||
  ColumnType.event ||
  ColumnType.duration => true,
  ColumnType.singleCategory ||
  ColumnType.multiCategory ||
  ColumnType.boolean ||
  ColumnType.reference ||
  ColumnType.formula => false,
};

/// The state is the reason why the last confirmation was refused, if it was:
/// a text that does not read, or a value that an error-level constraint of the
/// column refuses, typed or picked.
final cellEntryProvider = NotifierProvider<CellEntry, CellEntryRefusal?>(
  CellEntry.new,
);

/// The typed text is shared by the field displayed in the cell and the one of
/// the edit bar: what is typed in one shows in the other.
///
/// Enter confirms the input and moves to the next row, Tab to the next column.
/// Selecting something else confirms it too, as in a spreadsheet; Escape gives
/// it up.
class CellEntry extends Notifier<CellEntryRefusal?> {
  final controller = TextEditingController();

  /// What takes the keys in the selected cell: its input field, its search, or
  /// for the other types the focus that Enter, Tab and the arrows move from.
  /// `null` when the selected cell is not on screen.
  FocusNode? cellField;

  /// Set by a click in the text of the selected cell, or F2, until another cell
  /// gets selected: the arrows then move the cursor, and dragging the mouse
  /// selects text rather than cells, as in the edit mode of a spreadsheet.
  bool editingTextInCell = false;

  /// Text of the cell as it was loaded in the field: if it has not changed, no
  /// input is in progress.
  String _loadedText = '';

  @override
  CellEntryRefusal? build() {
    ref.onDispose(controller.dispose);
    ref.listen<SelectedCell?>(selectedCellProvider, _follow);
    ref.listen(refusedCellWriteProvider, (_, refusal) {
      final cell = ref.read(selectedCellProvider);
      if (refusal != null &&
          cell != null &&
          refusal.row.id == cell.row.id &&
          refusal.violation.column.id == cell.column.id) {
        state = RefusedByConstraint(refusal.violation);
      }
    });
    _load(ref.read(selectedCellProvider));
    return null;
  }

  /// Whether text was typed without being confirmed.
  bool get pending => controller.text != _loadedText;

  /// Aligns the field on the cell when the selection or its value changes.
  void _follow(SelectedCell? previous, SelectedCell? next) {
    final moved =
        previous?.row.id != next?.row.id ||
        previous?.column.id != next?.column.id;
    if (moved && previous != null && pending && _isStillInItsSheet(previous)) {
      // A rejected input is given up: the cell keeps its value.
      final typed = controller.text;
      // Once the providers have followed the selection: the value shown while
      // it is saved changes the rows they are computing.
      scheduleMicrotask(() {
        if (!ref.mounted) return;
        unawaited(
          ref
              .read(pendingSavesProvider.notifier)
              .enterText(previous.row, previous.column, typed),
        );
      });
    }
    // Same cell, same value: only something else has changed (its style,
    // another cell). What is being typed stays.
    if (!moved && _text(next) == _loadedText) return;
    _load(next);
    state = null;
  }

  void _load(SelectedCell? cell) {
    final text = _text(cell);
    _loadedText = text;
    if (controller.text == text) return;
    controller.text = text;
    // A value that has just arrived (a date picked in the calendar, an undo) is
    // selected, so that typing replaces it.
    selectAll();
  }

  static String _text(SelectedCell? cell) => cell == null
      ? ''
      : cellInputText(
          cell.row[cell.column.id],
          categories: cell.column.categories,
        );

  /// A deleted row or column has nothing left to receive.
  bool _isStillInItsSheet(SelectedCell cell) {
    if (!typedInCell(cell.column.type)) return false;
    final sheetId = cell.row.sheetId;
    final rows = ref.read(rowsProvider(sheetId)).value ?? const [];
    final columns = ref.read(columnsProvider(sheetId)).value ?? const [];
    return rows.any((row) => row.id == cell.row.id) &&
        columns.any((column) => column.id == cell.column.id);
  }

  /// If the input is accepted, the selection moves to the next displayed cell
  /// [towards], ready to be replaced, so that inputs can be chained. If it is
  /// rejected, the text stays for correction.
  Future<void> submit(
    SelectedCell cell,
    FocusNode field, {
    AxisDirection towards = AxisDirection.down,
  }) async {
    final text = controller.text;
    final input = parseCellInput(
      cell.column.type,
      text,
      quantityUnit: cell.column.quantityUnit,
      categories: cell.column.categories,
    );
    final accepted =
        input is CellInputOk && !_refusedByConstraint(cell, input.value);
    // Without waiting for the save, which takes long on a large sheet: the
    // keys typed meanwhile go to the next cell. Leaving the cell saves the
    // input, as a click on another cell does.
    if (accepted && selectNeighbour(cell, towards)) return;
    final error = await ref
        .read(pendingSavesProvider.notifier)
        .enterText(cell.row, cell.column, text);
    if (!ref.mounted) return;
    if (error != null) {
      state = error;
      selectAll();
    } else if (controller.text == text) {
      // Confirmed: leaving the cell must not save it a second time.
      _loadedText = text;
    }
    field.requestFocus();
  }

  bool _refusedByConstraint(SelectedCell cell, CellValue? value) =>
      ref.read(pendingSavesProvider.notifier).refusalOf(cell.row, {
        cell.column: value,
      }) !=
      null;

  /// Selects the cell next to [from] [towards], among the rows and the columns
  /// that the grid displays, ready for input, and brings it into view. Returns
  /// false at the edge of the grid, where the selection stays.
  bool selectNeighbour(SelectedCell from, AxisDirection towards) {
    final sheetId = from.row.sheetId;
    final rows = ref.read(displayedRowsProvider(sheetId));
    final columns = ref.read(visibleColumnsProvider(sheetId));
    var rowIndex = rows.indexWhere((row) => row.id == from.row.id);
    var columnIndex = columns.indexWhere(
      (column) => column.id == from.column.id,
    );
    if (rowIndex < 0 || columnIndex < 0) return false;
    switch (towards) {
      case AxisDirection.up:
        rowIndex--;
      case AxisDirection.down:
        rowIndex++;
      case AxisDirection.left:
        columnIndex--;
      case AxisDirection.right:
        columnIndex++;
    }
    if (rowIndex < 0 ||
        rowIndex >= rows.length ||
        columnIndex < 0 ||
        columnIndex >= columns.length) {
      return false;
    }
    selectFromKeyboard(rows[rowIndex].id, columns[columnIndex]);
    return true;
  }

  /// Selects the cell of [column] in [rowId] as the keyboard reaches it: ready
  /// for input, and brought into view.
  void selectFromKeyboard(RowId rowId, ColumnDef column) {
    // A click on a formula cell gives the input to the formula of its column,
    // in the edit bar. The keyboard stays in the grid instead, to move on.
    final keyboardStaysInGrid = column.type == ColumnType.formula;
    ref
        .read(selectionProvider.notifier)
        .select(rowId, column.id, edit: !keyboardStaysInGrid);
    if (keyboardStaysInGrid) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => cellField?.requestFocus(),
      );
    }
    ref.read(rowToRevealProvider.notifier).reveal(rowId, columnId: column.id);
  }

  void cancel() {
    if (controller.text != _loadedText) controller.text = _loadedText;
    state = null;
    selectAll();
  }

  /// Typing then replaces everything, as in a spreadsheet.
  void selectAll() => controller.selection = TextSelection(
    baseOffset: 0,
    extentOffset: controller.text.length,
  );
}
