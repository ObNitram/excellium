import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

AssistantTool setColumnReference(WorkbookToolContext context) => AssistantTool(
  name: 'set_column_reference',
  description:
      'Links a reference column to a sheet, or changes that link. The cells '
      'of the column then point to rows of the linked sheet and show their '
      'label (the content of their first column): use it to relate two '
      'tables, such as tasks and the people in charge of them. The column '
      'must already be of type reference: add one with add_column, or '
      'change the type of a column with change_column_type. Only the '
      'properties given change. Linking the column to another sheet empties '
      'its cells, which pointed to rows of the previous one; '
      '"erased_cell_count" tells how many. The cells are then filled with '
      'set_cells or add_rows.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the reference column.'),
      'linked_sheet_id': ToolSchema.string(
        'Identifier of the sheet whose rows the cells point to. It must be '
        'another sheet than the one of the column. Required as long as the '
        'column is not linked.',
      ),
      'several_rows_per_cell': ToolSchema.boolean(
        'Whether a cell may point to several rows of the linked sheet. '
        'False, one row per cell, as long as it was never set.',
      ),
      'search_column_ids': ToolSchema.array(
        'Identifiers of the columns of the linked sheet in which the user '
        'searches for the row to pick. The first column of the linked sheet '
        'as long as it was never set.',
        items: {'type': 'string'},
      ),
    },
    required: ['column_id'],
  ),
  activityLabel: 'Liaison d\'une colonne à une feuille',
  run: (input) async {
    final column = await context.column(input.string('column_id'));
    if (column.type != ColumnType.reference) {
      throw ToolRejection(
        'Column "${column.label}" is a ${columnTypeName(column.type)} '
        'column. Make it a reference column first with change_column_type, '
        'which erases its values, or add a reference column with add_column.',
      );
    }
    final link = column.reference ?? const ReferenceConfig();
    final sheet = await context.sheet(column.sheetId.value);

    final linkedSheetId =
        input.optionalString('linked_sheet_id') ?? link.targetSheetId?.value;
    if (linkedSheetId == null) {
      throw ToolRejection(
        '"linked_sheet_id" is required: column "${column.label}" is not '
        'linked to a sheet yet.',
      );
    }
    final linkedSheet = await context.sheet(linkedSheetId);
    if (linkedSheet.id == sheet.id) {
      throw ToolRejection(
        'A reference column points to the rows of another sheet: column '
        '"${column.label}" cannot be linked to its own sheet, '
        '"${sheet.name}".',
      );
    }
    final changesLinkedSheet = linkedSheet.id != link.targetSheetId;

    final searchColumnIds = input.optionalList('search_column_ids') == null
        // The search columns of the previous sheet mean nothing in another.
        ? (changesLinkedSheet ? const <ColumnId>[] : link.searchColumnIds)
        : [
            for (final columnId in input.strings('search_column_ids'))
              (await context.columnOf(linkedSheet, columnId)).id,
          ];
    final cardinality = switch (input.optionalBoolean(
      'several_rows_per_cell',
    )) {
      null => link.cardinality,
      true => Cardinality.many,
      false => Cardinality.one,
    };

    var erasedCellCount = 0;
    await context.atomically(() async {
      if (changesLinkedSheet) {
        for (final row in await context.rows(sheet.id)) {
          if (row[column.id] == null) continue;
          await context.service.setValue(row, column, null);
          erasedCellCount++;
        }
      }
      await context.service.configureReference(
        column,
        ReferenceConfig(
          targetSheetId: linkedSheet.id,
          cardinality: cardinality,
          searchColumnIds: searchColumnIds,
        ),
      );
    });

    return {
      'column_id': column.id.value,
      'name': column.label,
      'linked_sheet_id': linkedSheet.id.value,
      'linked_sheet_name': linkedSheet.name,
      'several_rows_per_cell': cardinality == Cardinality.many,
      'erased_cell_count': erasedCellCount,
    };
  },
);
