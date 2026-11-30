import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'cell_json.dart';
import 'column_types.dart';

const int _defaultRowLimit = 200;
const int _highestRowLimit = 500;

AssistantTool readRows(WorkbookToolContext context) => AssistantTool(
  name: 'read_rows',
  description:
      'Reads the cells of a sheet. Each row comes with its number, the one '
      'displayed in the grid, and one value per column, in the order of '
      '"columns". Entirely empty rows are left out unless asked for. When '
      'the sheet has more rows than returned, "next_row" is the number to '
      'pass as "first_row" to read on. $cellValuesReadFormat',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'first_row': ToolSchema.integer(
        'Number of the first row to read. Defaults to 1.',
        minimum: 1,
      ),
      'max_rows': ToolSchema.integer(
        'How many rows to return at most. Defaults to $_defaultRowLimit; '
        'the highest value is $_highestRowLimit.',
        minimum: 1,
      ),
      'include_empty_rows': ToolSchema.boolean(
        'Also return the rows that have no value at all. Defaults to false.',
      ),
    },
    required: ['sheet_id'],
  ),
  activityLabel: 'Lecture des lignes',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final firstRowNumber = input.optionalInteger('first_row') ?? 1;
    final rowLimit = (input.optionalInteger('max_rows') ?? _defaultRowLimit)
        .clamp(1, _highestRowLimit);
    final includesEmptyRows =
        input.optionalBoolean('include_empty_rows') ?? false;

    final columns = await context.columns(sheet.id);
    final rows = await context.rows(sheet.id);
    final formulas = SheetFormulas(
      engine: context.formulaEngine,
      columns: columns,
      rows: rows,
    );
    final linkedRows = await _loadLinkedRows(context, columns);

    final returnedRows = <Map<String, Object?>>[];
    int? nextRowNumber;
    for (final row in rows) {
      final rowNumber = row.position + 1;
      if (rowNumber < firstRowNumber) continue;
      if (row.isEmpty && !includesEmptyRows) continue;
      if (returnedRows.length == rowLimit) {
        nextRowNumber = rowNumber;
        break;
      }
      returnedRows.add({
        'row': rowNumber,
        'values': [
          for (final column in columns)
            _readCell(row, column, formulas, linkedRows),
        ],
      });
    }

    return {
      'sheet_id': sheet.id.value,
      'sheet_name': sheet.name,
      'columns': [
        for (final column in columns)
          {
            'id': column.id.value,
            'name': column.label,
            'type': columnTypeName(column.type),
          },
      ],
      'rows': returnedRows,
      'row_count': rows.length,
      'next_row': ?nextRowNumber,
    };
  },
);

typedef _LinkedRow = ({int rowNumber, String label});

/// The rows that the Reference columns of a sheet may point to, by identifier.
Future<Map<RowId, _LinkedRow>> _loadLinkedRows(
  WorkbookToolContext context,
  List<ColumnDef> columns,
) async {
  final linkedSheetIds = {
    for (final column in columns) ?column.reference?.targetSheetId,
  };
  final linkedRows = <RowId, _LinkedRow>{};
  for (final sheetId in linkedSheetIds) {
    final linkedColumns = await context.columns(sheetId);
    for (final row in await context.rows(sheetId)) {
      linkedRows[row.id] = (
        rowNumber: row.position + 1,
        label: rowLabel(row, linkedColumns),
      );
    }
  }
  return linkedRows;
}

Object? _readCell(
  SheetRow row,
  ColumnDef column,
  SheetFormulas formulas,
  Map<RowId, _LinkedRow> linkedRows,
) {
  if (column.type == ColumnType.formula) {
    final computed = formulaAsCell(
      formulas.valueAt(column, row),
      formulas.column(column.id).unit,
    );
    return computed == null
        ? null
        : cellValueToJson(computed.value, computed.type);
  }
  final value = row[column.id];
  if (value is ReferenceValue) {
    return [
      for (final rowId in value.rowIds)
        if (linkedRows[rowId] case final linkedRow?)
          {'row': linkedRow.rowNumber, 'label': linkedRow.label},
    ];
  }
  return cellValueToJson(value, column.type);
}
