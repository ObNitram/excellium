import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';
import 'constraints_json.dart';

AssistantTool getWorkbookStructure(
  WorkbookToolContext context,
) => AssistantTool(
  name: 'get_workbook_structure',
  description:
      'Lists the sheets of the workbook, in tab order, each with its columns: '
      'identifiers, names, types, categories, formulas, linked sheets, units, '
      'constraints and row counts, and how many cells break a constraint. It '
      'reads no cell. Call it before anything else: the '
      'other tools take the sheet and column identifiers it returns.',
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
  final columns = await context.columns(sheet.id);
  final violations = sheetConstraintViolations(
    columns,
    rows,
    formulas: SheetFormulas(
      engine: context.formulaEngine,
      columns: columns,
      rows: rows,
      now: context.clock(),
      linkedSheets: await context.service.linkedSheetsOf(sheet.id),
    ),
  );
  return {
    'id': sheet.id.value,
    'name': sheet.name,
    'shown_to_user': shown,
    'row_count': rows.length,
    'filled_row_count': rows.where((row) => !row.isEmpty).length,
    if (!violations.isEmpty)
      'cells_breaking_a_constraint': violations.cells.length,
    'columns': [for (final column in columns) _describeColumn(column, rows)],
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
    'categories': column.options,
  if (column.type == ColumnType.formula) 'formula': column.formula,
  // null until set_column_unit gives one.
  if (column.type == ColumnType.quantity) ...{
    'unit': column.quantityUnit?.symbol,
    'dimension': column.quantityUnit?.dimension.name,
  },
  if (column.type == ColumnType.reference) ...{
    'linked_sheet_id': column.reference?.targetSheetId?.value,
    'several_rows_per_cell': column.reference?.cardinality == Cardinality.many,
  },
  if (!column.constraints.isEmpty && column.type.acceptsConstraints)
    'constraints': constraintsToJson(column),
};
