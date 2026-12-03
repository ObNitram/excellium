import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'cell_json.dart';
import 'column_types.dart';
import 'sheet_reading.dart';

const int _defaultRowLimit = 50;
const int _highestRowLimit = 500;

AssistantTool readRows(WorkbookToolContext context) => AssistantTool(
  name: 'read_rows',
  description:
      'Reads the cells of a sheet. Each row comes with its number, the one '
      'displayed in the grid, and one value per column, in the order of '
      '"columns". Entirely empty rows are left out unless asked for. When '
      'the sheet has more rows than returned, "next_row" is the number to '
      'pass as "first_row" to read on; with "only_rows_in_view", '
      '"rows_not_returned" tells instead how many are missing, and '
      '"next_skip_rows" is the number to pass as "skip_rows" to read on. '
      '"calc_cells" lists the calc cells below the table, with what they '
      'compute. $cellValuesReadFormat',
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
      'only_rows_in_view': ToolSchema.boolean(
        'Return only the rows the user sees, filtered and sorted by the '
        'current view of the sheet, in the order of the grid; "first_row" is '
        'then ignored. Defaults to false: every row, by number.',
      ),
      'skip_rows': ToolSchema.integer(
        'With "only_rows_in_view": how many rows to skip, in the order of the '
        'grid, before the first one returned. Ignored otherwise. Defaults '
        'to 0.',
        minimum: 0,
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
    final readsTheView = input.optionalBoolean('only_rows_in_view') ?? false;
    final rowsInViewToSkip = readsTheView
        ? input.optionalInteger('skip_rows') ?? 0
        : 0;

    final reading = await SheetReading.load(context, sheet.id);
    final candidateRows = readsTheView
        ? reading.rowsShownIn(context.currentView(sheet.id))
        : reading.rows;

    final returnedRows = <Map<String, Object?>>[];
    int? nextRowNumber;
    // In the order of a view, a row number does not tell where to resume.
    var rowsInViewNotReturned = 0;
    var skippedRowsInView = 0;
    for (final row in candidateRows) {
      final rowNumber = row.position + 1;
      if (!readsTheView && rowNumber < firstRowNumber) continue;
      if (row.isEmpty && !includesEmptyRows) continue;
      if (skippedRowsInView < rowsInViewToSkip) {
        skippedRowsInView++;
        continue;
      }
      if (returnedRows.length == rowLimit) {
        if (readsTheView) {
          rowsInViewNotReturned++;
          continue;
        }
        nextRowNumber = rowNumber;
        break;
      }
      returnedRows.add({
        'row': rowNumber,
        'values': [
          for (final column in reading.columns) reading.cellJson(row, column),
        ],
      });
    }

    return {
      'sheet_id': sheet.id.value,
      'sheet_name': sheet.name,
      'columns': [
        for (final column in reading.columns)
          {
            'id': column.id.value,
            'name': column.label,
            'type': columnTypeName(column.type),
            if (column.type == ColumnType.quantity)
              'unit': column.quantityUnit?.symbol,
          },
      ],
      'rows': returnedRows,
      'row_count': reading.rows.length,
      'next_row': ?nextRowNumber,
      if (rowsInViewNotReturned > 0) ...{
        'rows_not_returned': rowsInViewNotReturned,
        'next_skip_rows': skippedRowsInView + returnedRows.length,
      },
      'calc_cells': [
        for (final column in reading.columns)
          for (final MapEntry(key: lineIndex, value: content)
              in column.calcCells.entries)
            {
              'column_id': column.id.value,
              'line': lineIndex + 1,
              'content': content,
              'result': calcCellResultJson(reading.formulas.calcCell(content)),
            },
      ],
    };
  },
);

/// The text of a label, the value of a calculation, one value per column for a
/// function applied to several columns, and `null` when there is nothing to
/// compute or the calculation is in error.
Object? calcCellResultJson(CalcCell cell) => switch (cell) {
  CalcBlank() => null,
  CalcText(:final text) => text,
  CalcResult(:final outcome) => switch (outcome) {
    FormulaScalar(:final value, :final unit) => formulaResultJson(value, unit),
    FormulaMultiple(:final parts) => [
      for (final part in parts)
        {
          'label': part.label,
          'value': formulaResultJson(part.value, part.unit),
        },
    ],
    FormulaColumn() || FormulaFailure() || FormulaEmpty() => null,
  },
};
