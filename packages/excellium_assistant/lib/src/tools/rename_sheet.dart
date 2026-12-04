import '../assistant_tool.dart';
import '../workbook_tool_context.dart';

AssistantTool renameSheet(WorkbookToolContext context) => AssistantTool(
  name: 'rename_sheet',
  description: 'Changes the name of a sheet, the one shown on its tab.',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'name': ToolSchema.string(
        'New name. It cannot be empty, nor that of another sheet.',
      ),
    },
    required: ['sheet_id', 'name'],
  ),
  activityLabel: 'Renommage d\'une feuille',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final name = input.string('name').trim();
    if (name.isEmpty) {
      throw const ToolRejection('The name of a sheet cannot be empty.');
    }
    if (name != sheet.name && !await context.service.renameSheet(sheet, name)) {
      throw ToolRejection('Another sheet is already named "$name".');
    }
    return {'sheet_id': sheet.id.value, 'name': name};
  },
);
