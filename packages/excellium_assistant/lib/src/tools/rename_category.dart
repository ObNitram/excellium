import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'category_columns.dart';

AssistantTool renameCategory(WorkbookToolContext context) => AssistantTool(
  name: 'rename_category',
  description:
      'Changes the name of a category of a category column. It keeps its '
      'place among the categories; the cells that hold it, and the filters '
      'that cite it, take the new name. Two categories of a column cannot '
      'have the same name. Formulas that cite the old name as text are not '
      'rewritten.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the category column.'),
      'category': ToolSchema.string('Current name of the category.'),
      'new_name': ToolSchema.string('New name. It cannot be empty.'),
    },
    required: ['column_id', 'category', 'new_name'],
  ),
  activityLabel: 'Renommage d\'une catégorie',
  run: (input) async {
    final column = await categoryColumn(context, input.string('column_id'));
    final category = existingCategoryOf(column, input.string('category'));
    final newName = input.string('new_name').trim();
    if (newName.isEmpty) {
      throw const ToolRejection('The name of a category cannot be empty.');
    }
    if (newName != category && column.options.contains(newName)) {
      throw ToolRejection(
        'Column "${column.label}" already has a category "$newName": two '
        'categories of a column cannot have the same name.',
      );
    }
    if (await context.service.renameCategory(column, category, newName)) {
      // The view the user looks at may filter on it.
      context.showView(
        column.sheetId,
        context
            .currentView(column.sheetId)
            .withRenamedCategory(column.id, category, newName),
      );
    }
    return categoriesOf(context, column);
  },
);
