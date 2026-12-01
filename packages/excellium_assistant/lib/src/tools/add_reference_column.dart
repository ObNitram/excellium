import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

AssistantTool addReferenceColumn(WorkbookToolContext context) => AssistantTool(
  name: 'add_reference_column',
  description:
      'Adds a reference column at the right end of a sheet: a column whose '
      'cells point to rows of another sheet, the linked sheet, and show the '
      'label of those rows (the content of their first column). Use it to '
      'relate two tables, such as tasks and the people in charge of them. '
      'The cells start empty and no tool sets them yet: the user picks the '
      'rows in the application. Returns the identifier of the column.',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string(
        'Identifier of the sheet the column is added to.',
      ),
      'linked_sheet_id': ToolSchema.string(
        'Identifier of the sheet whose rows the cells point to. It must be '
        'another sheet.',
      ),
      'name': ToolSchema.string(
        'Name of the column. Without it the column is displayed under its '
        'letter.',
      ),
      'several_rows_per_cell': ToolSchema.boolean(
        'Whether a cell may point to several rows of the linked sheet. '
        'Defaults to false: one row per cell.',
      ),
      'search_column_ids': ToolSchema.array(
        'Identifiers of the columns of the linked sheet in which the user '
        'searches for the row to pick. Defaults to its first column.',
        items: {'type': 'string'},
      ),
    },
    required: ['sheet_id', 'linked_sheet_id'],
  ),
  activityLabel: 'Ajout d\'une colonne Référence',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final linkedSheet = await context.sheet(input.string('linked_sheet_id'));
    if (linkedSheet.id == sheet.id) {
      throw ToolRejection(
        'A reference column points to the rows of another sheet: sheet '
        '"${sheet.name}" cannot be linked to itself.',
      );
    }
    final searchColumns = [
      for (final columnId
          in input.optionalList('search_column_ids') == null
              ? const <String>[]
              : input.strings('search_column_ids'))
        await context.columnOf(linkedSheet, columnId),
    ];
    final allowsSeveralRows =
        input.optionalBoolean('several_rows_per_cell') ?? false;

    final added = await context.atomically(() async {
      final added = await context.service.addColumn(sheet.id);
      await context.service.renameColumn(
        added,
        input.optionalString('name') ?? '',
      );
      await context.service.changeColumnType(added, ColumnType.reference);
      await context.service.configureReference(
        added,
        ReferenceConfig(
          targetSheetId: linkedSheet.id,
          cardinality: allowsSeveralRows ? Cardinality.many : Cardinality.one,
          searchColumnIds: [for (final column in searchColumns) column.id],
        ),
      );
      return added;
    });
    final column = await context.column(added.id.value);

    return {
      'column_id': column.id.value,
      'letter': column.letter,
      'name': column.label,
      'type': columnTypeName(column.type),
      'linked_sheet_id': linkedSheet.id.value,
      'several_rows_per_cell': allowsSeveralRows,
    };
  },
);
