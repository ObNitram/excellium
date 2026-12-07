import 'assistant_tool.dart';
import 'tools/add_categories.dart';
import 'tools/add_column.dart';
import 'tools/add_rows.dart';
import 'tools/change_column_type.dart';
import 'tools/clear_view.dart';
import 'tools/create_sheet.dart';
import 'tools/delete_category.dart';
import 'tools/delete_column.dart';
import 'tools/delete_rows.dart';
import 'tools/delete_sheet.dart';
import 'tools/filter_rows.dart';
import 'tools/get_workbook_structure.dart';
import 'tools/group_rows.dart';
import 'tools/list_formula_functions.dart';
import 'tools/read_rows.dart';
import 'tools/rename_category.dart';
import 'tools/rename_column.dart';
import 'tools/rename_sheet.dart';
import 'tools/reorder_categories.dart';
import 'tools/save_view.dart';
import 'tools/set_calc_cell.dart';
import 'tools/set_cells.dart';
import 'tools/set_column_constraints.dart';
import 'tools/set_column_formula.dart';
import 'tools/set_column_reference.dart';
import 'tools/set_column_unit.dart';
import 'tools/set_style.dart';
import 'tools/sort_rows.dart';
import 'workbook_tool_context.dart';

/// Everything the model can do on the workbook. A new tool gets its own file in
/// `tools/` and a line here.
List<AssistantTool> workbookTools(WorkbookToolContext context) => [
  // Reading.
  getWorkbookStructure(context),
  readRows(context),
  // Sheets, columns and rows.
  createSheet(context),
  renameSheet(context),
  deleteSheet(context),
  addColumn(context),
  renameColumn(context),
  changeColumnType(context),
  setColumnReference(context),
  setColumnUnit(context),
  setColumnConstraints(context),
  deleteColumn(context),
  addRows(context),
  setCells(context),
  deleteRows(context),
  setStyle(context),
  // Categories of a category column.
  addCategories(context),
  renameCategory(context),
  reorderCategories(context),
  deleteCategory(context),
  // Formulas.
  listFormulaFunctions(context),
  setColumnFormula(context),
  setCalcCell(context),
  // The view of a sheet.
  sortRows(context),
  filterRows(context),
  groupRows(context),
  clearView(context),
  saveView(context),
];
