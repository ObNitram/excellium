import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'cell_json.dart';
import 'constraints_json.dart';

AssistantTool setCells(WorkbookToolContext context) => AssistantTool(
  name: 'set_cells',
  description:
      'Sets or empties cells of the existing rows of a sheet. Rows are named '
      'by their number, the one read_rows returns. Nothing is changed if any '
      'cell is rejected. To fill new rows, use add_rows instead. '
      '$cellValuesWrittenFormat',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'cells': ToolSchema.array(
        'The cells to set.',
        items: ToolSchema.object(
          properties: {
            'row': ToolSchema.integer('Number of the row.', minimum: 1),
            'column_id': ToolSchema.string('Identifier of the column.'),
            'value': {'description': 'New value; null empties the cell.'},
          },
          required: ['row', 'column_id', 'value'],
        ),
      ),
    },
    required: ['sheet_id', 'cells'],
  ),
  activityLabel: 'Modification de cellules',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final columns = {
      for (final column in await context.columns(sheet.id))
        column.id.value: column,
    };
    final rows = await context.rows(sheet.id);
    final rowsByNumber = {for (final row in rows) row.position + 1: row};

    final changes = <({SheetRow row, ColumnDef column, CellValue? value})>[];
    for (final cell in input.objects('cells')) {
      final rowNumber = cell.integer('row');
      final row = rowsByNumber[rowNumber];
      if (row == null) {
        throw ToolRejection(
          'Sheet "${sheet.name}" has no row $rowNumber: its rows go from 1 '
          'to ${rows.length}. Use add_rows to add rows.',
        );
      }
      final columnId = cell.string('column_id');
      final column = columns[columnId];
      if (column == null) {
        throw ToolRejection(
          'Sheet "${sheet.name}" has no column with the identifier '
          '"$columnId".',
        );
      }
      changes.add((
        row: row,
        column: column,
        value: cellValueFromJson(
          cell['value'],
          column,
          linkedSheet: await context.linkedSheetOf(column),
        ),
      ));
    }
    if (changes.isEmpty) throw const ToolRejection('"cells" is empty.');

    try {
      await context.atomically(() async {
        for (final change in changes) {
          await context.service.setValue(
            change.row,
            change.column,
            change.value,
          );
        }
      });
    } on ConstraintRefusalException catch (refusal) {
      throw ToolRejection(
        'Row ${refusal.row.position + 1}: '
        '${constraintRefusalMessage(refusal.violation)} Nothing was changed.',
      );
    }

    return {'sheet_id': sheet.id.value, 'set_cell_count': changes.length};
  },
);
