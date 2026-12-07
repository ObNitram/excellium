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

/// The state is the reason why the last confirmation was rejected, if it was.
final cellEntryProvider = NotifierProvider<CellEntry, CellInputError?>(
  CellEntry.new,
);

/// The typed text is shared by the field displayed in the cell and the one of
/// the edit bar: what is typed in one shows in the other.
///
/// Enter confirms the input and moves to the next row. Selecting something else
/// confirms it too, as in a spreadsheet; Escape gives it up.
class CellEntry extends Notifier<CellInputError?> {
  final controller = TextEditingController();

  /// `null` when the selected cell is not on screen.
  FocusNode? cellField;

  /// Text of the cell as it was loaded in the field: if it has not changed, no
  /// input is in progress.
  String _loadedText = '';

  @override
  CellInputError? build() {
    ref.onDispose(controller.dispose);
    ref.listen<SelectedCell?>(selectedCellProvider, _follow);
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

  static String _text(SelectedCell? cell) =>
      cell == null ? '' : cellInputText(cell.row[cell.column.id]);

  /// A deleted row or column has nothing left to receive.
  bool _isStillInItsSheet(SelectedCell cell) {
    if (!typedInCell(cell.column.type)) return false;
    final sheetId = cell.row.sheetId;
    final rows = ref.read(rowsProvider(sheetId)).value ?? const [];
    final columns = ref.read(columnsProvider(sheetId)).value ?? const [];
    return rows.any((row) => row.id == cell.row.id) &&
        columns.any((column) => column.id == cell.column.id);
  }

  /// If the input is accepted, the selection moves to the next displayed row,
  /// ready to be replaced, so that inputs can be chained. If it is rejected,
  /// the text stays for correction.
  Future<void> submit(SelectedCell cell, FocusNode field) async {
    final text = controller.text;
    final accepted = parseCellInput(
      cell.column.type,
      text,
      quantityUnit: cell.column.quantityUnit,
    ) is CellInputOk;
    final rows = ref.read(displayedRowsProvider(cell.row.sheetId));
    final index = rows.indexWhere((row) => row.id == cell.row.id);
    if (accepted && index >= 0 && index + 1 < rows.length) {
      // Without waiting for the save, which takes long on a large sheet: the
      // keys typed meanwhile go to the next row. Leaving the cell saves the
      // input, as a click on another cell does.
      ref
          .read(selectionProvider.notifier)
          .select(rows[index + 1].id, cell.column.id, edit: true);
      return;
    }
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
