import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';
import 'view_json.dart';

AssistantTool groupRows(WorkbookToolContext context) => AssistantTool(
  name: 'group_rows',
  description:
      'Groups the rows the user sees in the grid of a sheet by the values of '
      'a category or reference column, or stops grouping them. It changes '
      'the view of the sheet, not the workbook: Ctrl+Z does not undo it.',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'column_id': ToolSchema.string(
        'Identifier of the category or reference column to group by. Leave '
        'it out to stop grouping.',
      ),
    },
    required: ['sheet_id'],
  ),
  activityLabel: 'Regroupement des lignes',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final columnId = input.optionalString('column_id');
    final view = context.currentView(sheet.id);
    if (columnId == null) {
      context.showView(sheet.id, view.copyWith(clearGroupBy: true));
    } else {
      final column = await context.columnOf(sheet, columnId);
      if (!canGroupBy(column.type)) {
        throw ToolRejection(
          'Column "${column.label}" is a ${columnTypeName(column.type)} '
          'column: rows are only grouped by a category or reference column.',
        );
      }
      context.showView(sheet.id, view.copyWith(groupBy: column.id));
    }
    return describeViewOf(context, sheet);
  },
);
