import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import '../workbook/workbook_providers.dart';

/// In display order.
final columnsProvider = StreamProvider.family<List<ColumnDef>, SheetId>(
  (ref, sheetId) => ref.watch(storeProvider).columns.watchColumns(sheetId),
);

final rowsProvider = StreamProvider.family<List<SheetRow>, SheetId>(
  (ref, sheetId) => ref.watch(storeProvider).rows.watchRows(sheetId),
);

/// For displaying a row where it is referenced.
final rowLabelsProvider = Provider.family<Map<RowId, String>, SheetId>((
  ref,
  sheetId,
) {
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  final rows = ref.watch(rowsProvider(sheetId)).value ?? const [];
  return {for (final row in rows) row.id: rowLabel(row, columns)};
});

/// The row the grid must bring into view once it shows it: that of a kanban
/// card the user asked to see in the grid, for example. `null` once done.
final rowToRevealProvider = NotifierProvider<RowToReveal, RowId?>(
  RowToReveal.new,
);

class RowToReveal extends Notifier<RowId?> {
  @override
  RowId? build() => null;

  void reveal(RowId rowId) => state = rowId;

  void done() => state = null;
}

sealed class GridSelection {
  const GridSelection();
}

/// Everything but a whole row: a selection that lies in a single column.
sealed class SelectionInColumn extends GridSelection {
  const SelectionInColumn(this.columnId);

  final ColumnId columnId;
}

final class CellSelected extends SelectionInColumn {
  const CellSelected(this.rowId, super.columnId);

  final RowId rowId;

  @override
  bool operator ==(Object other) =>
      other is CellSelected &&
      other.rowId == rowId &&
      other.columnId == columnId;

  @override
  int get hashCode => Object.hash(rowId, columnId);
}

final class ColumnSelected extends SelectionInColumn {
  const ColumnSelected(super.columnId);

  @override
  bool operator ==(Object other) =>
      other is ColumnSelected && other.columnId == columnId;

  @override
  int get hashCode => Object.hash(ColumnSelected, columnId);
}

/// A calc cell below a column, at the bottom of the grid. [index] is a
/// zero-based line number.
final class CalcCellSelected extends SelectionInColumn {
  const CalcCellSelected(this.index, super.columnId);

  final int index;

  @override
  bool operator ==(Object other) =>
      other is CalcCellSelected &&
      other.index == index &&
      other.columnId == columnId;

  @override
  int get hashCode => Object.hash(CalcCellSelected, index, columnId);
}

/// The cell of a column on a group row. Its content applies to all the groups;
/// [groupKey] tells which one was clicked.
final class GroupCalcSelected extends SelectionInColumn {
  const GroupCalcSelected(super.columnId, this.groupKey);

  final String groupKey;

  @override
  bool operator ==(Object other) =>
      other is GroupCalcSelected &&
      other.columnId == columnId &&
      other.groupKey == groupKey;

  @override
  int get hashCode => Object.hash(GroupCalcSelected, columnId, groupKey);
}

final class RowSelected extends GridSelection {
  const RowSelected(this.rowId);

  final RowId rowId;

  @override
  bool operator ==(Object other) =>
      other is RowSelected && other.rowId == rowId;

  @override
  int get hashCode => Object.hash(RowSelected, rowId);
}

final selectionProvider = NotifierProvider<Selection, GridSelection?>(
  Selection.new,
);

class Selection extends Notifier<GridSelection?> {
  @override
  GridSelection? build() {
    // Switching tabs clears the selection.
    ref.watch(activeSheetProvider.select((sheet) => sheet?.id));
    return null;
  }

  /// With [edit], the edit bar takes the input: that is the case when the cell
  /// is clicked in the grid.
  void select(RowId rowId, ColumnId columnId, {bool edit = false}) {
    state = CellSelected(rowId, columnId);
    if (edit) _requestEdit();
  }

  void selectColumn(ColumnId columnId) => state = ColumnSelected(columnId);

  void selectRow(RowId rowId) => state = RowSelected(rowId);

  void selectCalcCell(int index, ColumnId columnId, {bool edit = false}) {
    state = CalcCellSelected(index, columnId);
    if (edit) _requestEdit();
  }

  void selectGroupCalc(
    ColumnId columnId,
    String groupKey, {
    bool edit = false,
  }) {
    state = GroupCalcSelected(columnId, groupKey);
    if (edit) _requestEdit();
  }

  void clear() => state = null;

  void _requestEdit() => ref.read(editRequestProvider.notifier).request();
}

/// Requests for immediate input: the value changes on every click on a cell,
/// and the edit bar responds by giving focus to its field.
///
/// It is a separate signal from the selection, because clicking the already
/// selected cell a second time must also hand over to the field.
final editRequestProvider = NotifierProvider<EditRequest, int>(EditRequest.new);

class EditRequest extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

/// The row and the column are up to date. `null` when nothing is selected, or
/// when the selection is not a cell.
typedef SelectedCell = ({SheetRow row, ColumnDef column});

final selectedCellProvider = Provider<SelectedCell?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final selection = ref.watch(selectionProvider);
  if (sheet == null || selection is! CellSelected) return null;
  final column = _findColumn(ref, sheet.id, selection.columnId);
  final row = ref.watch(selectedRowProvider);
  if (column == null || row == null) return null;
  return (row: row, column: column);
});

/// The row of the selected cell, or the entirely selected row, up to date.
final selectedRowProvider = Provider<SheetRow?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final rowId = switch (ref.watch(selectionProvider)) {
    CellSelected(:final rowId) || RowSelected(:final rowId) => rowId,
    _ => null,
  };
  if (sheet == null || rowId == null) return null;
  final rows = ref.watch(rowsProvider(sheet.id)).value ?? const [];
  for (final row in rows) {
    if (row.id == rowId) return row;
  }
  return null;
});

/// The column of the selected cell, or the entirely selected column. `null` for
/// a calc cell, which cannot be styled.
final selectedColumnProvider = Provider<ColumnDef?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final selection = ref.watch(selectionProvider);
  if (sheet == null) return null;
  return switch (selection) {
    CellSelected(:final columnId) ||
    ColumnSelected(:final columnId) => _findColumn(ref, sheet.id, columnId),
    _ => null,
  };
});

/// The column of the selected calc cell, up to date.
final calcColumnProvider = Provider<ColumnDef?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final selection = ref.watch(selectionProvider);
  if (sheet == null) return null;
  return switch (selection) {
    CalcCellSelected(:final columnId) ||
    GroupCalcSelected(:final columnId) => _findColumn(ref, sheet.id, columnId),
    _ => null,
  };
});

final sheetFormulasProvider = Provider.family<SheetFormulas, SheetId>((
  ref,
  sheetId,
) {
  return SheetFormulas(
    engine: ref.watch(formulaEngineProvider),
    columns: ref.watch(columnsProvider(sheetId)).value ?? const [],
    rows: ref.watch(rowsProvider(sheetId)).value ?? const [],
  );
});

/// Display setting, only kept for the session. The pane is initially folded, so
/// that all the room goes to the table.
typedef CalcPaneState = ({double height, bool hidden});

final calcPaneProvider = NotifierProvider<CalcPane, CalcPaneState>(
  CalcPane.new,
);

class CalcPane extends Notifier<CalcPaneState> {
  static const double defaultHeight = 96;
  static const double minHeight = 32;
  static const double maxHeight = 420;

  /// Below this height, dragging the bar folds the pane.
  static const double collapseBelow = 14;

  @override
  CalcPaneState build() => (height: defaultHeight, hidden: true);

  void setHeight(double height) => state = (
    height: height.clamp(minHeight, maxHeight).toDouble(),
    hidden: false,
  );

  void toggle() => state = (height: state.height, hidden: !state.hidden);

  void hide() => state = (height: state.height, hidden: true);

  void show() => state = (height: state.height, hidden: false);

  void reset() => state = (height: defaultHeight, hidden: false);
}

ColumnDef? _findColumn(Ref ref, SheetId sheetId, ColumnId columnId) {
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  for (final column in columns) {
    if (column.id == columnId) return column;
  }
  return null;
}

/// Size being set with the mouse, before it is saved: the grid follows the
/// gesture without writing to the storage on every pixel.
typedef ResizePreview = ({String id, double size});

final columnResizeProvider = NotifierProvider<ResizeState, ResizePreview?>(
  ResizeState.new,
);

final rowResizeProvider = NotifierProvider<ResizeState, ResizePreview?>(
  ResizeState.new,
);

class ResizeState extends Notifier<ResizePreview?> {
  @override
  ResizePreview? build() => null;

  void update(String id, double size) => state = (id: id, size: size);

  void end() => state = null;
}
