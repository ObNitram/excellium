import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'category_columns.dart';
import 'french.dart';

AssistantTool deleteCategory(WorkbookToolContext context) {
  Future<({ColumnDef column, String category})> categoryToDelete(
    ToolInput input,
  ) async {
    final column = await categoryColumn(context, input.string('column_id'));
    return (
      column: column,
      category: existingCategoryOf(column, input.string('category')),
    );
  }

  return AssistantTool(
    name: 'delete_category',
    description:
        'Deletes a category of a category column. The user is asked to '
        'confirm: call the tool directly, without asking them first. The '
        'cells that held it lose it: in a single category column they become '
        'empty, in a multiple category column they keep their other '
        'categories. The filters that cite it no longer do.',
    inputSchema: ToolSchema.object(
      properties: {
        'column_id': ToolSchema.string('Identifier of the category column.'),
        'category': ToolSchema.string('Name of the category.'),
      },
      required: ['column_id', 'category'],
    ),
    activityLabel: 'Suppression d\'une catégorie',
    confirmation: (input) async {
      final (:column, :category) = await categoryToDelete(input);
      final holderCount = (await context.rows(column.sheetId))
          .where(
            (row) => switch (row[column.id]) {
              CategoryValue(:final categories) => categories.contains(category),
              _ => false,
            },
          )
          .length;
      final whatBecomesOfTheRows = categoryHoldersInFrench(
        holderCount,
        severalPerCell: column.type == ColumnType.multiCategory,
      );
      return ToolConfirmation(
        question:
            'Supprimer la catégorie « $category » de la colonne '
            '« ${column.label} » ?',
        detail: '$whatBecomesOfTheRows Ctrl+Z annule la suppression.',
        confirmLabel: 'Supprimer',
      );
    },
    run: (input) async {
      final (:column, :category) = await categoryToDelete(input);
      if (await context.service.deleteCategory(column, category)) {
        // The view the user looks at may filter on it.
        context.showView(
          column.sheetId,
          context
              .currentView(column.sheetId)
              .withoutCategory(column.id, category),
        );
      }
      return {
        ...await categoriesOf(context, column),
        'deleted_category': category,
      };
    },
  );
}
