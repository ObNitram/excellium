import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

AssistantTool setColumnUnit(WorkbookToolContext context) => AssistantTool(
  name: 'set_column_unit',
  description:
      'Sets the unit of a quantity column, in which its cells are stored, '
      'read and shown: "m" makes it a column of meters. The column must '
      'already be of type quantity: add one with add_column, or change the '
      'type of a column with change_column_type. When the previous unit '
      'converts to the new one, the values are converted (3 km become 3000 '
      'm) and so are the filters on the column; otherwise (another '
      'dimension, or units of count such as pieces and bags, which never '
      'convert) the numbers stay as they are. "converted" tells which '
      'happened.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the quantity column.'),
      'unit': ToolSchema.string(
        'Symbol of the unit.',
        oneOf: [for (final unit in QuantityUnit.values) unit.symbol],
      ),
    },
    required: ['column_id', 'unit'],
  ),
  activityLabel: 'Choix de l\'unité d\'une colonne',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    if (column.type != ColumnType.quantity) {
      throw ToolRejection(
        'Column "${column.label}" is a ${columnTypeName(column.type)} '
        'column. Make it a quantity column first with change_column_type, or '
        'add a quantity column with add_column.',
      );
    }
    final symbol = input.string('unit');
    final unit = quantityUnitWithSymbol(symbol);
    if (unit == null) {
      throw ToolRejection(
        '"$symbol" is not a unit. Use one of: '
        '${QuantityUnit.values.map((unit) => unit.symbol).join(', ')}.',
      );
    }

    final previous = await context.service.setQuantityUnit(column, unit);
    final converted =
        previous != null && previous != unit && previous.convertsTo(unit);
    if (converted) {
      // The view the user looks at may filter on it.
      context.showView(
        column.sheetId,
        context
            .currentView(column.sheetId)
            .withQuantityFilterConverted(column.id, previous, unit),
      );
    }

    return {
      'column_id': column.id.value,
      'name': column.label,
      'unit': unit.symbol,
      'dimension': unit.dimension.name,
      'converted': converted,
    };
  },
);
