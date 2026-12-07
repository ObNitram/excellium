import 'package:excellium_core/excellium_core.dart';

import '../assistant_tool.dart';
import '../workbook_tool_context.dart';
import 'cell_json.dart';
import 'constraints_json.dart';

AssistantTool addRows(WorkbookToolContext context) => AssistantTool(
  name: 'add_rows',
  description:
      'Adds filled rows to a sheet: the first entirely empty rows are used, '
      'then new rows are appended. "rows" holds one list per row, with one '
      'value per identifier of "column_ids", in the same order; the columns '
      'left out stay empty. Nothing is added if any value is rejected. '
      'Returns the numbers of the rows that were filled. '
      '$cellValuesWrittenFormat',
  inputSchema: ToolSchema.object(
    properties: {
      'sheet_id': ToolSchema.string('Identifier of the sheet.'),
      'column_ids': ToolSchema.array(
        'Identifiers of the columns the values go to.',
        items: {'type': 'string'},
      ),
      'rows': ToolSchema.array(
        'One list of values per row to add.',
        items: {
          'type': 'array',
          'description': 'One value per identifier of "column_ids".',
          'items': <String, Object?>{},
        },
      ),
    },
    required: ['sheet_id', 'column_ids', 'rows'],
  ),
  activityLabel: 'Ajout de lignes',
  run: (input) async {
    final sheet = await context.sheet(input.string('sheet_id'));
    final sheetColumns = {
      for (final column in await context.columns(sheet.id))
        column.id.value: column,
    };
    final columns = [
      for (final columnId in input.strings('column_ids'))
        sheetColumns[columnId] ??
            (throw ToolRejection(
              'Sheet "${sheet.name}" has no column with the identifier '
              '"$columnId".',
            )),
    ];

    final linkedSheets = {
      for (final column in columns)
        column.id: await context.linkedSheetOf(column),
    };

    final rowsToAdd = <Map<ColumnId, CellValue>>[];
    for (final (index, row) in input.list('rows').indexed) {
      if (row is! List<Object?> || row.length != columns.length) {
        throw ToolRejection(
          'Item ${index + 1} of "rows" must be a list of ${columns.length} '
          'values, one per identifier of "column_ids".',
        );
      }
      final values = <ColumnId, CellValue>{};
      for (final (position, column) in columns.indexed) {
        final value = cellValueFromJson(
          row[position],
          column,
          linkedSheet: linkedSheets[column.id],
        );
        if (value != null) values[column.id] = value;
      }
      if (values.isEmpty) {
        throw ToolRejection('Item ${index + 1} of "rows" has no value.');
      }
      rowsToAdd.add(values);
    }

    final filledRowNumbers = await context.atomically(() async {
      final numbers = <int>[];
      for (final (index, values) in rowsToAdd.indexed) {
        try {
          final filled = await context.service.addRowWith(sheet.id, values);
          numbers.add(filled.position + 1);
        } on ConstraintRefusalException catch (refusal) {
          throw ToolRejection(
            'Item ${index + 1} of "rows": '
            '${constraintRefusalMessage(refusal.violation)} Nothing was '
            'added.',
          );
        }
      }
      return numbers;
    });

    return {'sheet_id': sheet.id.value, 'filled_rows': filledRowNumbers};
  },
);
