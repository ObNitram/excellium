import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'french.dart';

AssistantTool deleteColumn(WorkbookToolContext context) {
  Future<({Sheet sheet, ColumnDef column})> columnToDelete(
    ToolInput input,
  ) async {
    final column = await context.column(input.string('column_id'));
    final sheet = await context.sheet(column.sheetId.value);
    if ((await context.columns(sheet.id)).length < 2) {
      throw ToolRejection(
        'Column "${column.label}" is the only column of sheet '
        '"${sheet.name}": a sheet always keeps at least one column.',
      );
    }
    return (sheet: sheet, column: column);
  }

  return AssistantTool(
    name: 'delete_column',
    description:
        'Deletes a column and the values of its cells. The user is asked to '
        'confirm: call the tool directly, without asking them first. The '
        'columns that follow take a new letter; identifiers do not change. A '
        'sheet always keeps at least one column.',
    inputSchema: ToolSchema.object(
      properties: {'column_id': ToolSchema.string('Identifier of the column.')},
      required: ['column_id'],
    ),
    activityLabel: 'Suppression d\'une colonne',
    confirmation: (input) async {
      final (:sheet, :column) = await columnToDelete(input);
      final valueCount = (await context.rows(sheet.id))
          .where((row) => row[column.id] != null)
          .length;
      return ToolConfirmation(
        question:
            'Supprimer la colonne « ${column.label} » de la feuille '
            '« ${sheet.name} » ?',
        detail: lostValuesInFrench(valueCount),
        confirmLabel: 'Supprimer',
      );
    },
    run: (input) async {
      final (:sheet, :column) = await columnToDelete(input);
      if (await context.service.deleteColumn(column)) {
        // The view the user looks at may sort, filter or group by it.
        context.showView(
          sheet.id,
          context.currentView(sheet.id).withoutColumn(column.id),
        );
      }
      return {'sheet_id': sheet.id.value, 'deleted_column': column.label};
    },
  );
}
