import 'dart:convert';

import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'column_types.dart';

/// Only single and multiple category columns have categories.
Future<ColumnDef> categoryColumn(
  WorkbookToolContext context,
  String columnId,
) async {
  final column = await context.column(columnId);
  if (column.type != ColumnType.singleCategory &&
      column.type != ColumnType.multiCategory) {
    throw ToolRejection(
      'Column "${column.label}" is a ${columnTypeName(column.type)} column: '
      'only single_category and multi_category columns have categories.',
    );
  }
  return column;
}

/// [name] without surrounding spaces, once checked that [column] has it.
String existingCategoryOf(ColumnDef column, String name) {
  final trimmed = name.trim();
  if (column.options.contains(trimmed)) return trimmed;
  throw ToolRejection(
    'Column "${column.label}" has no category "$trimmed". '
    '${categoryListOf(column)}',
  );
}

String categoryListOf(ColumnDef column) => column.options.isEmpty
    ? 'It has no category yet.'
    : 'Its categories: ${jsonEncode(column.options)}.';

/// What the tools return once the categories of [column] have changed.
Future<Map<String, Object?>> categoriesOf(
  WorkbookToolContext context,
  ColumnDef column,
) async {
  final current = await context.column(column.id.value);
  return {
    'column_id': current.id.value,
    'name': current.label,
    'categories': current.options,
  };
}
