import 'dart:convert';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'category_columns.dart';

AssistantTool reorderCategories(WorkbookToolContext context) => AssistantTool(
  name: 'reorder_categories',
  description:
      'Changes the order of the categories of a category column, which is '
      'also the order of the steps of a kanban and of the groups when rows '
      'are grouped by this column. Give every category of the column, each '
      'once, in the new order. No cell changes.',
  inputSchema: ToolSchema.object(
    properties: {
      'column_id': ToolSchema.string('Identifier of the category column.'),
      'categories': ToolSchema.array(
        'Every category of the column, in the new order.',
        items: {'type': 'string'},
      ),
    },
    required: ['column_id', 'categories'],
  ),
  activityLabel: 'Changement de l\'ordre des catégories',
  run: (input) async {
    final column = await categoryColumn(context, input.string('column_id'));
    final ordered = [
      for (final name in input.strings('categories')) name.trim(),
    ];
    final missing = [
      for (final category in column.categories)
        if (!ordered.contains(category.name)) category.name,
    ];
    final unknown = [
      for (final name in ordered)
        if (column.categoryNamed(name) == null) name,
    ];
    final repeated = ordered.length != ordered.toSet().length;
    if (missing.isNotEmpty || unknown.isNotEmpty || repeated) {
      throw ToolRejection(
        [
          '"categories" must hold every category of column '
              '"${column.label}", each once.',
          categoryListOf(column),
          if (missing.isNotEmpty) 'Missing: ${jsonEncode(missing)}.',
          if (unknown.isNotEmpty) 'Not categories: ${jsonEncode(unknown)}.',
          if (repeated) 'Some are given more than once.',
        ].join(' '),
      );
    }
    await context.service.reorderCategories(column, [
      for (final name in ordered) column.categoryNamed(name)!.id,
    ]);
    return categoriesOf(context, column);
  },
);
