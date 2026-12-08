import 'package:excellium_core/excellium_core.dart';

import 'assistant_tool.dart';

/// What the user has selected in the shown sheet: whole columns ([columnIds]
/// alone), whole rows ([rowIds] alone), a cell (one column and one row), a
/// range of cells (the columns and the rows it spans) or a calc cell below the
/// table (one column and [calcCellIndex], zero-based).
typedef UserSelection = ({
  List<ColumnId> columnIds,
  List<RowId> rowIds,
  int? calcCellIndex,
});

/// The sheet a Reference column points to, with its rows.
typedef LinkedSheet = ({Sheet sheet, List<SheetRow> rows});

/// What the workbook tools work with.
///
/// Reads go through the lookups below. Every change goes through [service],
/// like the interface does, so that the rules of the workbook and the undo
/// history apply to the model too.
final class WorkbookToolContext {
  const WorkbookToolContext({
    required this.service,
    required this._store,
    required this.formulaEngine,
    required this.clock,
    required this.activeSheetId,
    required this.showSheet,
    required this.selection,
    required this.currentView,
    required this.showView,
    required this.showCalcCells,
  });

  final WorkbookService service;
  final ExcelliumStore _store;

  /// Computes the Formula columns, which hold no stored value.
  final FormulaEngine formulaEngine;

  /// What `Aujourdhui()` reads in a formula.
  final DateTime Function() clock;

  /// The sheet the user is looking at, `null` when there is none.
  final SheetId? Function() activeSheetId;

  /// Brings a sheet in front of the user.
  final void Function(SheetId sheetId) showSheet;

  /// `null` when nothing is selected.
  final UserSelection? Function() selection;

  /// How the user currently looks at a sheet: sort, filters, grouping, hidden
  /// columns, layout. It is a display setting of the application, not a part
  /// of the workbook: changing it is not recorded in the undo history.
  final ViewSpec Function(SheetId sheetId) currentView;

  final void Function(SheetId sheetId, ViewSpec view) showView;

  /// Opens the pane of the calc cells, which starts folded.
  final void Function() showCalcCells;

  Future<List<Sheet>> sheets() => _store.sheets.getSheets();

  Future<List<ColumnDef>> columns(SheetId sheetId) =>
      _store.columns.getColumns(sheetId);

  Future<List<SheetRow>> rows(SheetId sheetId) => _store.rows.getRows(sheetId);

  Future<Sheet> sheet(String id) async {
    for (final sheet in await sheets()) {
      if (sheet.id.value == id) return sheet;
    }
    throw ToolRejection(
      'No sheet has the identifier "$id". Call get_workbook_structure to '
      'list the sheets.',
    );
  }

  /// Column identifiers are unique across the workbook.
  Future<ColumnDef> column(String id) async {
    for (final sheet in await sheets()) {
      for (final column in await columns(sheet.id)) {
        if (column.id.value == id) return column;
      }
    }
    throw ToolRejection(
      'No column has the identifier "$id". Call get_workbook_structure to '
      'list the columns.',
    );
  }

  Future<ColumnDef> columnOf(Sheet sheet, String id) async {
    for (final column in await columns(sheet.id)) {
      if (column.id.value == id) return column;
    }
    throw ToolRejection(
      'Sheet "${sheet.name}" has no column with the identifier "$id".',
    );
  }

  /// `null` unless [column] is a Reference column linked to a sheet.
  Future<LinkedSheet?> linkedSheetOf(ColumnDef column) async {
    final linkedSheetId = column.reference?.targetSheetId;
    if (column.type != ColumnType.reference || linkedSheetId == null) {
      return null;
    }
    for (final sheet in await sheets()) {
      if (sheet.id == linkedSheetId) {
        return (sheet: sheet, rows: await rows(sheet.id));
      }
    }
    return null;
  }

  /// [numbers] are those displayed in the grid. Returned in ascending order,
  /// without duplicates.
  Future<List<SheetRow>> rowsNumbered(Sheet sheet, List<int> numbers) async {
    final sheetRows = await rows(sheet.id);
    final rowsByNumber = {for (final row in sheetRows) row.position + 1: row};
    return [
      for (final number in numbers.toSet().toList()..sort())
        rowsByNumber[number] ??
            (throw ToolRejection(
              'Sheet "${sheet.name}" has no row $number: its rows go from 1 '
              'to ${sheetRows.length}.',
            )),
    ];
  }

  /// Either every change of [changes] is saved, or none. Through [service],
  /// so that the history forgets what a failed transaction took back.
  Future<T> atomically<T>(Future<T> Function() changes) =>
      service.atomically(changes);
}
