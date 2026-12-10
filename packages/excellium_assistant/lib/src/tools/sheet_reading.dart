import 'package:excellium_core/excellium_core.dart';

import '../workbook_tool_context.dart';
import 'cell_json.dart';

typedef LinkedRow = ({int rowNumber, String label});

/// A sheet as the tools read it: its columns and rows, plus what the cells do
/// not hold themselves, namely the values of the Formula columns and the rows
/// the Reference columns point to.
final class SheetReading {
  SheetReading._(
    this.columns,
    this.rows,
    this.formulas,
    this.linkedRows,
    this.linkedSheets,
  );

  static Future<SheetReading> load(
    WorkbookToolContext context,
    SheetId sheetId,
  ) async {
    final columns = await context.columns(sheetId);
    final rows = await context.rows(sheetId);
    final linkedRows = <RowId, LinkedRow>{};
    final linkedSheetIds = {
      for (final column in columns) ?column.reference?.targetSheetId,
    };
    for (final linkedSheetId in linkedSheetIds) {
      final linkedColumns = await context.columns(linkedSheetId);
      for (final row in await context.rows(linkedSheetId)) {
        linkedRows[row.id] = (
          rowNumber: row.position + 1,
          label: rowLabel(row, linkedColumns),
        );
      }
    }
    final linkedSheets = await context.service.linkedSheetsOf(sheetId);
    return SheetReading._(
      columns,
      rows,
      SheetFormulas(
        engine: context.formulaEngine,
        columns: columns,
        rows: rows,
        now: context.clock(),
        linkedSheets: linkedSheets,
      ),
      linkedRows,
      linkedSheets,
    );
  }

  final List<ColumnDef> columns;
  final List<SheetRow> rows;
  final SheetFormulas formulas;

  /// The rows of the other sheets that the Reference columns may point to.
  final Map<RowId, LinkedRow> linkedRows;

  /// What the formulas read of the other sheets.
  final LinkedSheets linkedSheets;

  /// The cells that break a constraint of their column, as the grid points
  /// them out.
  SheetConstraintViolations get constraintViolations =>
      sheetConstraintViolations(columns, rows, formulas: formulas);

  /// Filtered and sorted the way the grid shows them.
  List<SheetRow> rowsShownIn(ViewSpec view) => applyRowQuery(
    rows,
    columns,
    view.query,
    referenceLabel: (rowId) => linkedRows[rowId]?.label ?? '',
    computed: (row, column) => formulas.cellAt(column, row),
  );

  /// See `cellValuesReadFormat`.
  Object? cellJson(SheetRow row, ColumnDef column) {
    if (column.type == ColumnType.formula) {
      final computed = formulas.column(column.id);
      return computed.unit == FormulaUnit.text
          ? computed.texts[row.id]
          : formulaResultJson(formulas.valueAt(column, row), computed.unit);
    }
    final value = row[column.id];
    if (value is ReferenceValue) {
      return [
        for (final rowId in value.rowIds)
          if (linkedRows[rowId] case final linkedRow?)
            {'row': linkedRow.rowNumber, 'label': linkedRow.label},
      ];
    }
    return cellValueToJson(value, column.type, categories: column.categories);
  }
}

/// `null` when there is nothing to compute. A date with a time, which the
/// application shows as an event that ends when it starts, is a single
/// moment: "YYYY-MM-DDTHH:MM".
Object? formulaResultJson(double? value, FormulaUnit unit) {
  final computed = formulaAsCell(value, unit);
  return switch (computed?.value) {
    null => null,
    final EventValue moment => moment.iso.split('/').first,
    final shown => cellValueToJson(shown, computed!.type),
  };
}
