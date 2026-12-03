import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

AssistantTool createSheet(WorkbookToolContext context) => AssistantTool(
  name: 'create_sheet',
  description:
      'Adds a sheet at the end of the workbook and shows it to the user. The '
      'sheet gets the given columns, in order, and '
      '${WorkbookService.defaultRowCount} empty rows to fill with add_rows. '
      'A formula column then gets its formula from set_column_formula, a '
      'reference column its linked sheet from set_column_reference, and a '
      'quantity column its unit from set_column_unit. '
      'Returns the identifiers of the sheet and of its columns.',
  inputSchema: ToolSchema.object(
    properties: {
      'name': ToolSchema.string(
        'Name of the sheet, shown on its tab. Without it the sheet is called '
        '"Feuille N".',
      ),
      'columns': ToolSchema.array(
        'The columns of the sheet. Without it the sheet gets '
        '${WorkbookService.defaultColumnCount} unnamed text columns.',
        items: ToolSchema.object(
          properties: {
            'name': ToolSchema.string('Name of the column.'),
            'type': columnTypeProperty(
              'Type of the cells of the column. Defaults to text.',
            ),
          },
          required: ['name'],
        ),
      ),
    },
  ),
  activityLabel: 'Création d\'une feuille',
  run: (input) async {
    final requestedColumns = [
      for (final column in input.objects('columns'))
        (
          name: column.string('name'),
          type: switch (column.optionalString('type')) {
            null => ColumnType.text,
            final typeName => columnTypeNamed(typeName),
          },
        ),
    ];

    final sheet = await context.atomically(() async {
      final sheet = await context.service.createSheet(
        name: input.optionalString('name'),
        columnCount: requestedColumns.isEmpty
            ? WorkbookService.defaultColumnCount
            : requestedColumns.length,
      );
      final createdColumns = await context.columns(sheet.id);
      for (final (index, requested) in requestedColumns.indexed) {
        await context.service.renameColumn(
          createdColumns[index],
          requested.name,
        );
        await context.service.changeColumnType(
          createdColumns[index],
          requested.type,
        );
      }
      return sheet;
    });
    context.showSheet(sheet.id);

    return {
      'sheet_id': sheet.id.value,
      'sheet_name': sheet.name,
      'columns': [
        for (final column in await context.columns(sheet.id))
          {
            'id': column.id.value,
            'letter': column.letter,
            'name': column.label,
            'type': columnTypeName(column.type),
          },
      ],
    };
  },
);
