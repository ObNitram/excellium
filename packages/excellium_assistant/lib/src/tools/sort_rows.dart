import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'view_json.dart';

AssistantTool sortRows(WorkbookToolContext context) => AssistantTool(
  name: 'sort_rows',
  description:
      'Sorts the rows the user sees in a sheet by one column, or stops '
      'sorting them. It changes the view of the sheet, not the workbook: '
      'rows keep their numbers, and Ctrl+Z does not undo it. Empty cells '
      'come last in both directions.',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'column_id': ToolSchema.string(
        'Identifier of the column to sort by. Leave it out to stop sorting.',
      ),
      'descending': ToolSchema.boolean(
        'Largest, latest or last in the alphabet first. Defaults to false.',
      ),
    },
    required: ['sheet_id'],
  ),
  activityLabel: 'Tri des lignes',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final columnId = input.optionalString('column_id');
    final sortColumn = columnId == null
        ? null
        : await context.columnOf(sheet, columnId);
    final view = context.currentView(sheet.id);
    context.showView(
      sheet.id,
      view.copyWith(
        query: RowQuery(
          sort: sortColumn == null
              ? null
              : SortSpec(
                  sortColumn.id,
                  ascending: !(input.optionalBoolean('descending') ?? false),
                ),
          filters: view.query.filters,
        ),
      ),
    );
    return describeViewOf(context, sheet);
  },
);
