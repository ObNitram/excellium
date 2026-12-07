import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';
import 'formula_rejection.dart';
import 'sheet_reading.dart';

AssistantTool setColumnFormula(WorkbookToolContext context) => AssistantTool(
  name: 'set_column_formula',
  description:
      'Sets the formula of a formula column, computed for each row from the '
      'other columns of the sheet. The column must already be of type '
      'formula: add one with add_column, or change the type of a column '
      'with change_column_type. A formula in error is rejected and nothing '
      'changes. See list_formula_functions for the syntax.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the formula column.'),
      'formula': ToolSchema.string(
        'The formula, without a leading "=": Quantité × Prix. An empty '
        'formula leaves the column without values.',
      ),
    },
    required: ['column_id', 'formula'],
  ),
  activityLabel: 'Écriture d\'une formule',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    if (column.type != ColumnType.formula) {
      throw ToolRejection(
        'Column "${column.label}" is ${aColumnOfType(column.type)}. '
        'Make it a formula column first with change_column_type, '
        'which erases its values, or add a formula column with add_column.',
      );
    }
    final formula = input.string('formula').trim();

    final sheet = await SheetReading.load(context, column.sheetId);
    final computedWithTheFormula = SheetFormulas(
      engine: context.formulaEngine,
      columns: [
        for (final other in sheet.columns)
          other.id == column.id ? other.copyWith(formula: formula) : other,
      ],
      rows: sheet.rows,
      now: context.clock(),
      linkedSheets: sheet.linkedSheets,
    ).column(column.id);
    if (computedWithTheFormula.error case final error?) {
      throw formulaRejection(error);
    }

    await context.service.setFormula(column, formula);
    return {
      'column_id': column.id.value,
      'formula': formula,
      'computed_row_count': computedWithTheFormula.resultCount,
    };
  },
);
