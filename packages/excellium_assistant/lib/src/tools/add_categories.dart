import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'category_columns.dart';

AssistantTool addCategories(WorkbookToolContext context) => AssistantTool(
  name: 'add_categories',
  description:
      'Adds categories to a category column without giving them to any '
      'cell: the steps of a kanban, or the choices offered before any row '
      'uses them. They go after the existing categories, in the order given; '
      'a name the column already has is left as it is. Writing a new '
      'category name in a cell with set_cells or add_rows also adds it. '
      'Returns the categories of the column.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the category column.'),
      'names': ToolSchema.array(
        'Names of the categories to add.',
        items: {'type': 'string'},
      ),
    },
    required: ['column_id', 'names'],
  ),
  activityLabel: 'Ajout de catégories',
  run: (input) async {
    final column = await categoryColumn(context, input.string('column_id'));
    final names = [for (final name in input.strings('names')) name.trim()];
    if (names.isEmpty) throw const ToolRejection('"names" is empty.');
    if (names.contains('')) {
      throw const ToolRejection('The name of a category cannot be empty.');
    }
    await context.atomically(() async {
      for (final name in names) {
        await context.service.addCategory(column, name);
      }
    });
    return categoriesOf(context, column);
  },
);
