import '../assistant_tool.dart';
import '../workbook_tool_context.dart';

AssistantTool saveView(WorkbookToolContext context) => AssistantTool(
  name: 'save_view',
  description:
      'Saves the current view of a sheet (layout, sort, filters, grouping, '
      'hidden columns) under a name, so that the user finds it again in the '
      'list of views of the sheet. Set the view first with sort_rows, '
      'filter_rows and group_rows.',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'name': ToolSchema.string(
        'Name of the saved view. Without it the view is called "Vue N".',
      ),
    },
    required: ['sheet_id'],
  ),
  activityLabel: 'Enregistrement de la vue',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final savedView = await context.service.saveView(
      sheet.id,
      context.currentView(sheet.id),
      name: input.optionalString('name'),
    );
    return {'sheet_id': sheet.id.value, 'view_name': savedView.name};
  },
);
