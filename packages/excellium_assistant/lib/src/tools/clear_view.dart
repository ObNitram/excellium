import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'view_json.dart';

AssistantTool clearView(WorkbookToolContext context) => AssistantTool(
  name: 'clear_view',
  description:
      'Shows every row and column of a sheet again: removes the sort, every '
      'filter and the grouping of its view, and shows its hidden columns. '
      'The layout (grid, kanban, calendar, timeline) stays.',
  inputSchema: ToolSchema.object(
    properties: {'sheet_id': ToolSchema.string('Identifier of the sheet.')},
    required: ['sheet_id'],
  ),
  activityLabel: 'Réinitialisation de la vue',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    context.showView(
      sheet.id,
      ViewSpec(layout: context.currentView(sheet.id).layout),
    );
    return describeViewOf(context, sheet);
  },
);
