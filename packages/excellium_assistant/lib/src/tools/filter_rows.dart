import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'view_json.dart';

AssistantTool filterRows(WorkbookToolContext context) => AssistantTool(
  name: 'filter_rows',
  description:
      'Shows only the rows of a sheet whose cell in one column meets a '
      'criterion, or removes the filter of that column when no criterion is '
      'given. The filters of the other columns stay: a row is shown when it '
      'meets all of them. It changes the view of the sheet, not the '
      'workbook: nothing is deleted, and Ctrl+Z does not undo it. '
      '$filterCriteriaFormat',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'column_id': ToolSchema.string('Identifier of the column to filter.'),
      'contains': ToolSchema.string(
        'Text column: the text the cell must contain, whatever the case.',
      ),
      'min': {
        'description':
            'Number, percent, quantity, formula, date, event or duration '
            'column: the smallest value shown, itself included. For an event, '
            'the first day of the range.',
      },
      'max': {
        'description':
            'Number, percent, quantity, formula, date, event or duration '
            'column: the largest value shown, itself included. For an event, '
            'the last day of the range.',
      },
      'any_of': ToolSchema.array(
        'Category column: the cell must have at least one of these.',
        items: {'type': 'string'},
      ),
      'checked': ToolSchema.boolean(
        'Boolean column: true shows the checked rows, false the others.',
      ),
      'linked_rows': ToolSchema.array(
        'Reference column: the cell must point to at least one of these rows '
        'of the linked sheet.',
        items: {'type': 'integer', 'minimum': 1},
      ),
    },
    required: ['sheet_id', 'column_id'],
  ),
  activityLabel: 'Filtrage des lignes',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final column = await context.columnOf(sheet, input.string('column_id'));
    final linkedSheetId = column.reference?.targetSheetId;
    final filter = filterFromInput(
      input,
      column,
      linkedSheetId == null ? const [] : await context.rows(linkedSheetId),
    );

    final view = context.currentView(sheet.id);
    final filters = Map<ColumnId, FilterSpec>.of(view.query.filters);
    if (filter == null) {
      filters.remove(column.id);
    } else {
      filters[column.id] = filter;
    }
    context.showView(
      sheet.id,
      view.copyWith(
        query: RowQuery(sort: view.query.sort, filters: filters),
      ),
    );
    return describeViewOf(context, sheet);
  },
);
