import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

AssistantTool addColumn(WorkbookToolContext context) => AssistantTool(
  name: 'add_column',
  description:
      'Adds a column at the right end of a sheet. Its cells start empty. A '
      'formula column then gets its formula from set_column_formula, a '
      'reference column its linked sheet from set_column_reference, and a '
      'quantity column its unit from set_column_unit. Returns the identifier '
      'of the column.',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'name': ToolSchema.string(
        'Name of the column. Without it the column is displayed under its '
        'letter.',
      ),
      'type': columnTypeProperty(
        'Type of the cells of the column. Defaults to text.',
      ),
    },
    required: ['sheet_id'],
  ),
  activityLabel: 'Ajout d\'une colonne',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final name = input.optionalString('name') ?? '';
    final type = switch (input.optionalString('type')) {
      null => ColumnType.text,
      final typeName => columnTypeNamed(typeName),
    };

    final added = await context.atomically(() async {
      final added = await context.service.addColumn(sheet.id);
      await context.service.renameColumn(added, name);
      await context.service.changeColumnType(added, type);
      return added;
    });
    final column = await context.column(added.id.value);

    return {
      'column_id': column.id.value,
      'letter': column.letter,
      'name': column.label,
      'type': columnTypeName(column.type),
    };
  },
);
