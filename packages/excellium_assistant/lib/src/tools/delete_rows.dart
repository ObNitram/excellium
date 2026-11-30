import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'french.dart';

AssistantTool deleteRows(WorkbookToolContext context) {
  Future<({Sheet sheet, List<SheetRow> rows})> rowsToDelete(
    ToolInput input,
  ) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final rows = await context.rowsNumbered(sheet, input.integers('rows'));
    if (rows.isEmpty) throw const ToolRejection('"rows" is empty.');
    return (sheet: sheet, rows: rows);
  }

  return AssistantTool(
    name: 'delete_rows',
    description:
        'Deletes rows of a sheet, named by their number. The user is asked '
        'to confirm when the rows hold values: call the tool directly, '
        'without asking them first. The rows that follow a deleted row are '
        'renumbered, so read the sheet again before using row numbers. Cells '
        'of other sheets that referred to a deleted row lose that reference.',
    inputSchema: ToolSchema.object(
      properties: {
        'sheet_id': ToolSchema.string('Identifier of the sheet.'),
        'rows': ToolSchema.array(
          'Numbers of the rows to delete.',
          items: {'type': 'integer', 'minimum': 1},
        ),
      },
      required: ['sheet_id', 'rows'],
    ),
    activityLabel: 'Suppression de lignes',
    confirmation: (input) async {
      final (:sheet, :rows) = await rowsToDelete(input);
      final valueCount = rows.fold(0, (count, row) => count + row.cells.length);
      // As in the grid, an empty row is deleted without asking.
      if (valueCount == 0) return null;
      final rowNumbers = [for (final row in rows) row.position + 1];
      return ToolConfirmation(
        question: rows.length == 1
            ? 'Supprimer la ligne ${rowNumbers.single} de la feuille '
                  '« ${sheet.name} » ?'
            : 'Supprimer ${rows.length} lignes de la feuille '
                  '« ${sheet.name} » ?',
        detail: [
          if (rows.length > 1) 'Lignes ${enumerateInFrench(rowNumbers)}.',
          lostValuesInFrench(valueCount),
        ].join(' '),
        confirmLabel: 'Supprimer',
      );
    },
    run: (input) async {
      final (:sheet, :rows) = await rowsToDelete(input);
      await context.atomically(() async {
        for (final row in rows) {
          await context.service.deleteRow(row);
        }
      });
      return {
        'sheet_id': sheet.id.value,
        'deleted_rows': [for (final row in rows) row.position + 1],
        'row_count': (await context.rows(sheet.id)).length,
      };
    },
  );
}
