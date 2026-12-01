import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

AssistantTool getWorkbookStructure(
  WorkbookToolContext context,
) => AssistantTool(
  name: 'get_workbook_structure',
  description:
      'Lists the sheets of the workbook, in tab order, each with its columns: '
      'identifiers, names, types, categories, formulas, linked sheets and row '
      'counts. It reads no cell. Call it before anything else: the other '
      'tools take the sheet and column identifiers it returns.',
  inputSchema: ToolSchema.object(),
  activityLabel: 'Lecture de la structure du classeur',
  run: (input) async {
    final shownSheetId = context.activeSheetId();
    return {
      'sheets': [
        for (final sheet in await context.sheets())
          await _describeSheet(context, sheet, shown: sheet.id == shownSheetId),
      ],
    };
  },
);

Future<Map<String, Object?>> _describeSheet(
  WorkbookToolContext context,
  Sheet sheet, {
  required bool shown,
}) async {
  final rows = await context.rows(sheet.id);
  return {
    'id': sheet.id.value,
    'name': sheet.name,
    'shown_to_user': shown,
    'row_count': rows.length,
    'filled_row_count': rows.where((row) => !row.isEmpty).length,
    'columns': [
      for (final column in await context.columns(sheet.id))
        _describeColumn(column, rows),
    ],
  };
}

Map<String, Object?> _describeColumn(ColumnDef column, List<SheetRow> rows) => {
  'id': column.id.value,
  'letter': column.letter,
  // An unnamed column is displayed under its letter.
  'name': column.label,
  'type': columnTypeName(column.type),
  if (column.type == ColumnType.singleCategory ||
      column.type == ColumnType.multiCategory)
    'categories': categoriesOf(column, rows),
  if (column.type == ColumnType.formula) 'formula': column.formula,
  if (column.type == ColumnType.reference) ...{
    'linked_sheet_id': column.reference?.targetSheetId?.value,
    'several_rows_per_cell': column.reference?.cardinality == Cardinality.many,
  },
};
