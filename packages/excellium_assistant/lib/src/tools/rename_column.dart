import '../assistant_tool.dart';
import '../workbook_tool_context.dart';

AssistantTool renameColumn(WorkbookToolContext context) => AssistantTool(
  name: 'rename_column',
  description:
      'Changes the name of a column. Formulas of the sheet that cite the old '
      'name are not rewritten.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the column.'),
      'name': ToolSchema.string(
        'New name. An empty name puts the letter of the column back.',
      ),
    },
    required: ['column_id', 'name'],
  ),
  activityLabel: 'Renommage d\'une colonne',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    await context.service.renameColumn(column, input.string('name'));
    final renamed = await context.column(column.id.value);
    return {'column_id': renamed.id.value, 'name': renamed.label};
  },
);
