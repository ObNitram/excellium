import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'french.dart';

AssistantTool deleteSheet(WorkbookToolContext context) {
  Future<Sheet> sheetToDelete(ToolInput input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    if ((await context.sheets()).length < 2) {
      throw ToolRejection(
        'Sheet "${sheet.name}" is the only sheet: a workbook always keeps at '
        'least one sheet.',
      );
    }
    return sheet;
  }

  return AssistantTool(
    name: 'delete_sheet',
    description:
        'Deletes a sheet with its columns, rows and saved views. The user is '
        'asked to confirm: call the tool directly, without asking them '
        'first. Reference columns of other sheets that pointed to it are '
        'emptied. A workbook always keeps at least one sheet.',
    inputSchema: ToolSchema.object(
      properties: {'sheet_id': ToolSchema.string('Identifier of the sheet.')},
      required: ['sheet_id'],
    ),
    activityLabel: 'Suppression d\'une feuille',
    confirmation: (input) async {
      final sheet = await sheetToDelete(input);
      final columnsLinkedToIt = <String>[];
      for (final other in await context.sheets()) {
        if (other.id == sheet.id) continue;
        for (final column in await context.columns(other.id)) {
          if (column.reference?.targetSheetId == sheet.id) {
            columnsLinkedToIt.add('« ${column.label} » (${other.name})');
          }
        }
      }
      return ToolConfirmation(
        question: 'Supprimer la feuille « ${sheet.name} » ?',
        detail: [
          'Ses colonnes, ses lignes et ses vues enregistrées seront '
              'supprimées. Ctrl+Z annule la suppression.',
          if (columnsLinkedToIt.length == 1)
            'La colonne ${columnsLinkedToIt.single} y fait référence : elle '
                'sera vidée.',
          if (columnsLinkedToIt.length > 1)
            'Les colonnes ${enumerateInFrench(columnsLinkedToIt)} y font '
                'référence : elles seront vidées.',
        ].join(' '),
        confirmLabel: 'Supprimer',
      );
    },
    run: (input) async {
      final sheet = await sheetToDelete(input);
      await context.service.deleteSheet(sheet.id);
      return {'deleted_sheet': sheet.name};
    },
  );
}
