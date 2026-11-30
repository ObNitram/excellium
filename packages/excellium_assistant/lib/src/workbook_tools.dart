import 'assistant_tool.dart';
import 'tools/add_column.dart';
import 'tools/add_rows.dart';
import 'tools/change_column_type.dart';
import 'tools/create_sheet.dart';
import 'tools/get_workbook_structure.dart';
import 'tools/read_rows.dart';
import 'tools/rename_column.dart';
import 'tools/set_cells.dart';
import 'workbook_tool_context.dart';

/// Everything the model can do on the workbook. A new tool gets its own file in
/// `tools/` and a line here.
List<AssistantTool> workbookTools(WorkbookToolContext context) => [
  getWorkbookStructure(context),
  readRows(context),
  createSheet(context),
  addColumn(context),
  renameColumn(context),
  changeColumnType(context),
  addRows(context),
  setCells(context),
];
