import 'package:excellium_core/excellium_core.dart';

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
      'set_column_reference its linked sheet. A column turned into a quantity '
      'column takes the unit its texts are written in ("3 km"), or the one '
      'it had as a quantity column before; "unit" tells which, and is null '
      'until set_column_unit gives one.',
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
    final changed = await context.column(column.id.value);

    return {
      'column_id': column.id.value,
      'name': column.label,
      'type': columnTypeName(type),
      if (type == ColumnType.quantity) 'unit': changed.quantityUnit?.symbol,
      'erased_cell_count': filledBefore - filledAfter,
    };
  },
);
