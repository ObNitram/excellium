import 'package:excellium_core/excellium_core.dart';

import 'assistant_tool.dart';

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
    required this.activeSheetId,
    required this.showSheet,
  });

  final WorkbookService service;
  final ExcelliumStore _store;

  /// Computes the Formula columns, which hold no stored value.
  final FormulaEngine formulaEngine;

  /// The sheet the user is looking at, `null` when there is none.
  final SheetId? Function() activeSheetId;

  /// Brings a sheet in front of the user.
  final void Function(SheetId sheetId) showSheet;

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

  /// Either every change of [changes] is saved, or none.
  Future<T> atomically<T>(Future<T> Function() changes) =>
      _store.transaction(changes);
}
