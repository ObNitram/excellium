import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'formula_rejection.dart';
import 'read_rows.dart';
import 'sheet_reading.dart';

AssistantTool setCalcCell(WorkbookToolContext context) => AssistantTool(
  name: 'set_calc_cell',
  description:
      'Writes a calc cell: one of the cells below the table, aligned with a '
      'column, that hold a label ("Total") or a calculation over the whole '
      'table, which starts with "=" ("=Somme(Budget)"). Returns what the '
      'cell computes. A calculation in error is rejected and nothing '
      'changes. See list_formula_functions for the syntax.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string(
        'Identifier of the column the cell is aligned with.',
      ),
      'line': ToolSchema.integer(
        'Line of the cell below the table, from 1.',
        minimum: 1,
      ),
      'content': ToolSchema.string(
        'A label, or a calculation starting with "=". An empty content '
        'removes the cell.',
      ),
    },
    required: ['column_id', 'line', 'content'],
  ),
  activityLabel: 'Écriture d\'une case de calcul',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    final lineNumber = input.integer('line');
    if (lineNumber < 1) throw const ToolRejection('"line" starts at 1.');
    final content = input.string('content').trim();

    final sheet = await SheetReading.load(context, column.sheetId);
    final calcCell = sheet.formulas.calcCell(content);
    if (calcCell case CalcResult(outcome: FormulaFailure(:final error))) {
      throw formulaRejection(error);
    }

    await context.service.setCalcCell(column, lineNumber - 1, content);
    context.showCalcCells();
    return {
      'column_id': column.id.value,
      'line': lineNumber,
      'content': content,
      'result': calcCellResultJson(calcCell),
    };
  },
);
