import 'dart:convert';

import 'package:excellium_core/excellium_core.dart';

import 'tools/sheet_reading.dart';
import 'tools/view_json.dart';
import 'workbook_tool_context.dart';

/// What the user has in front of them when they send a message: the shown
/// sheet, what is selected in it, and how it is sorted, filtered and grouped.
/// It lets the model understand "this column" or "the rows I see" without
/// asking.
Future<Map<String, Object?>> describeUserView(
  WorkbookToolContext context,
) async {
  final shownSheetId = context.activeSheetId();
  Sheet? shownSheet;
  for (final sheet in await context.sheets()) {
    if (sheet.id == shownSheetId) shownSheet = sheet;
  }
  if (shownSheet == null) return {'shown_sheet': null};

  final sheet = await SheetReading.load(context, shownSheet.id);
  return {
    'shown_sheet': {'id': shownSheet.id.value, 'name': shownSheet.name},
    'selection': _describeSelection(context.selection(), sheet),
    'view': viewToJson(context.currentView(shownSheet.id), sheet),
  };
}

Map<String, Object?>? _describeSelection(
  UserSelection? selection,
  SheetReading sheet,
) {
  if (selection == null) return null;
  // The selection may outlive the rows and columns it was made in.
  final selectedRows = [
    for (final row in sheet.rows)
      if (selection.rowIds.contains(row.id)) row,
  ];
  final selectedColumns = [
    for (final column in sheet.columns)
      if (selection.columnIds.contains(column.id)) column,
  ];
  Map<String, Object?> describeColumn(ColumnDef column) => {
    'column_id': column.id.value,
    'column_name': column.label,
  };

  if (selection.columnIds.isEmpty) {
    return switch (selectedRows) {
      [] => null,
      [final row] => {'kind': 'row', 'row': row.position + 1},
      _ => {
        'kind': 'rows',
        'rows': [for (final row in selectedRows) row.position + 1],
      },
    };
  }
  if (selectedColumns.isNotEmpty &&
      selectedRows.isNotEmpty &&
      selectedColumns.length + selectedRows.length > 2) {
    return {
      'kind': 'cells',
      'columns': [for (final column in selectedColumns) describeColumn(column)],
      'rows': [for (final row in selectedRows) row.position + 1],
    };
  }
  switch (selectedColumns) {
    case []:
      return null;
    case [final column]:
      if (selection.calcCellIndex case final calcCellIndex?) {
        return {
          'kind': 'calc_cell',
          ...describeColumn(column),
          'line': calcCellIndex + 1,
        };
      }
      if (selectedRows case [final row, ...]) {
        return {
          'kind': 'cell',
          ...describeColumn(column),
          'row': row.position + 1,
        };
      }
      return {'kind': 'column', ...describeColumn(column)};
    case _:
      return {
        'kind': 'columns',
        'columns': [
          for (final column in selectedColumns) describeColumn(column),
        ],
      };
  }
}

/// What the model receives in place of [message]. The block comes first so
/// that the words of the user are the last thing the model reads.
///
/// [resumesPastConversation] is for the first message after a conversation of
/// another session was reopened: what the model remembers of the workbook may
/// no longer be true.
String messageWithUserView(
  String message,
  Map<String, Object?> userView, {
  bool resumesPastConversation = false,
}) =>
    '${resumesPastConversation ? '$conversationResumedNotice\n\n' : ''}'
    '<user_view>\n${jsonEncode(userView)}\n</user_view>\n\n$message';

/// Described to the model in its instructions.
const conversationResumedNotice =
    '<conversation_resumed>\n'
    'The user reopened this conversation after a pause. The workbook may have '
    'changed since your last tool call: read it again before relying on what '
    'you remember of it.\n'
    '</conversation_resumed>';
