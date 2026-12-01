import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

AssistantTool changeColumnType(WorkbookToolContext context) => AssistantTool(
  name: 'change_column_type',
  description:
      'Changes the type of the cells of a column. Existing values are '
      'converted when they make sense in the new type ("12" becomes the '
      'number 12); the others are erased, and "erased_cell_count" tells how '
      'many. Turning a column into a formula or a reference column erases '
      'all its values: set_column_formula then gives it its formula, or '
      'set_column_reference its linked sheet.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the column.'),
      'type': columnTypeProperty('New type of the cells.'),
    },
    required: ['column_id', 'type'],
  ),
  activityLabel: 'Changement du type d\'une colonne',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    final type = columnTypeNamed(input.string('type'));

    Future<int> countFilledCells() async =>
        (await context.rows(column.sheetId))
            .where((row) => row[column.id] != null)
            .length;

    final filledBefore = await countFilledCells();
    await context.service.changeColumnType(column, type);
    final filledAfter = await countFilledCells();

    return {
      'column_id': column.id.value,
      'name': column.label,
      'type': columnTypeName(type),
      'erased_cell_count': filledBefore - filledAfter,
    };
  },
);
