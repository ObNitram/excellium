import '../model/assistant_choice.dart';
import '../model/assistant_conversation.dart';
import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/row.dart';
import '../model/sheet.dart';
import '../model/style.dart';
import '../model/view.dart';

/// Storage ports.
///
/// The core and the application only know these interfaces. Each storage engine
/// (SQLite through Drift today, a server tomorrow) provides an implementation,
/// checked by the contract test suite of the `excellium_store_contract`
/// package.
///
/// The `watch…` streams emit the current state on subscription, then on every
/// change.

/// Sheets are sorted by position.
abstract interface class SheetRepository {
  Stream<List<Sheet>> watchSheets();

  Future<List<Sheet>> getSheets();

  /// The sheet is placed last.
  Future<Sheet> createSheet({required String name});

  Future<void> renameSheet(SheetId id, String name);

  /// [orderedIds] must contain every identifier.
  Future<void> reorderSheets(List<SheetId> orderedIds);

  /// Also deletes its columns, rows and cells.
  Future<void> deleteSheet(SheetId id);

  /// Puts [sheet] back with its identifier and name, at its position: the
  /// sheets from there on move one place further, and a position past the end
  /// places it last. Meant to undo a deletion; its columns, rows and views are
  /// put back separately.
  Future<void> insertSheet(Sheet sheet);
}

/// Columns are sorted by position.
abstract interface class ColumnRepository {
  Stream<List<ColumnDef>> watchColumns(SheetId sheetId);

  Future<List<ColumnDef>> getColumns(SheetId sheetId);

  /// `null` if it does not exist.
  Future<ColumnDef?> getColumn(ColumnId id);

  /// The column is placed last.
  Future<ColumnDef> addColumn(
    SheetId sheetId, {
    String name = '',
    ColumnType type = ColumnType.text,
  });

  /// Saves everything except the position, which is changed with
  /// [reorderColumns].
  Future<void> updateColumn(ColumnDef column);

  /// [orderedIds] must contain every identifier of the sheet.
  Future<void> reorderColumns(SheetId sheetId, List<ColumnId> orderedIds);

  /// Also deletes the cells it contains.
  Future<void> deleteColumn(ColumnId id);

  /// Puts [column] back with its identifier and everything [updateColumn]
  /// saves, at its position in its sheet: the columns from there on move one
  /// place further, and a position past the end places it last. [cells] and
  /// [styles] are written in the rows of the sheet, which must exist. Meant to
  /// undo a deletion.
  Future<void> insertColumn(
    ColumnDef column, {
    Map<RowId, CellValue> cells = const {},
    Map<RowId, CellStyle> styles = const {},
  });
}

/// Rows are sorted by position.
abstract interface class RowRepository {
  Stream<List<SheetRow>> watchRows(SheetId sheetId);

  Future<List<SheetRow>> getRows(SheetId sheetId);

  /// In the order of the sheet. Meant for what only needs that order in a
  /// large sheet, which [getRows] would read with every cell.
  Future<List<RowId>> getRowIds(SheetId sheetId);

  /// With its cells and styles; `null` if it does not exist.
  Future<SheetRow?> getRow(RowId id);

  /// Those of [ids] that exist, with their cells and styles, in no particular
  /// order. Meant for a few rows of a large sheet, which [getRows] would read
  /// entirely.
  Future<List<SheetRow>> getRowsById(Iterable<RowId> ids);

  /// The values of the cells of the column that are not empty, by row. Meant
  /// for what only needs one column of a large sheet, which [getRows] would
  /// read entirely.
  Future<Map<RowId, CellValue>> getCellsOfColumn(ColumnId columnId);

  /// The styles of the cells of the column that have one, by row. See
  /// [getCellsOfColumn].
  Future<Map<RowId, CellStyle>> getCellStylesOfColumn(ColumnId columnId);

  /// The row is placed last.
  Future<SheetRow> addRow(SheetId sheetId);

  /// Adds [rows] after those of the sheet, in their order, each with its
  /// identifier, height, cells and styles; their positions are ignored. Meant
  /// for a whole sheet read from a file, written at once rather than cell by
  /// cell.
  Future<void> addRows(SheetId sheetId, List<SheetRow> rows);

  /// `null` empties the cell.
  Future<void> setCell(RowId rowId, ColumnId columnId, CellValue? value);

  /// Writes [values] in the cells of the column, each in its row, which must
  /// exist; `null` empties the cell. Meant for many cells of a column, written
  /// at once rather than cell by cell.
  Future<void> setCellsOfColumn(
    ColumnId columnId,
    Map<RowId, CellValue?> values,
  );

  /// `null` or an empty style removes the style of the cell.
  Future<void> setCellStyle(RowId rowId, ColumnId columnId, CellStyle? style);

  /// `null` restores the default height.
  Future<void> setRowHeight(RowId rowId, double? height);

  /// Moves each row of [positions] to its position in the sheet; the other
  /// rows keep their order and take the positions left free. The positions
  /// must differ and lie within the sheet. Identifiers of rows that are not
  /// in the sheet are ignored.
  ///
  /// Only the rows between the lowest and the highest position a moved row
  /// leaves or takes are written: moving a row next to its neighbour in a
  /// large sheet writes two rows, not every row of the sheet.
  Future<void> moveRowsTo(SheetId sheetId, Map<RowId, int> positions);

  /// Also deletes its cells.
  Future<void> deleteRow(RowId id);

  /// Also deletes their cells. The rows that remain are renumbered once, rather
  /// than once per deleted row. Identifiers of missing rows are ignored.
  Future<void> deleteRows(Iterable<RowId> ids);

  /// Puts each of [rows] back in its sheet, with its identifier, height, cells
  /// and styles, at its position: the rows from there on move one place
  /// further, and a position past the end places it last. The rows are placed
  /// in the order of [rows], so rows of a same sheet come back exactly where
  /// they were when given by increasing position. Meant to undo a deletion.
  Future<void> insertRows(List<SheetRow> rows);
}

/// Views are sorted by position.
abstract interface class ViewRepository {
  Stream<List<SavedView>> watchViews(SheetId sheetId);

  Future<List<SavedView>> getViews(SheetId sheetId);

  /// `null` if it does not exist.
  Future<SavedView?> getView(ViewId id);

  /// The view is placed last, and is not the default view of its sheet.
  Future<SavedView> createView(
    SheetId sheetId, {
    required String name,
    required ViewSpec spec,
  });

  /// Saves the name and the content of [view], but neither its position nor
  /// whether it is the default view, which [setDefaultView] changes.
  Future<void> updateView(SavedView view);

  /// Makes [viewId] the view the sheet opens on, and the other views of the
  /// sheet stop being it. `null` makes the full view the default again.
  Future<void> setDefaultView(SheetId sheetId, ViewId? viewId);

  /// Deleting the default view makes the full view the default again.
  Future<void> deleteView(ViewId id);

  /// Puts [view] back with its identifier, name and content, at its position
  /// in its sheet: the views from there on move one place further, and a
  /// position past the end places it last. Like [createView], it is not the
  /// default view. Meant to undo a deletion.
  Future<void> insertView(SavedView view);
}

/// The conversations with the assistant are kept beside the workbook: undoing
/// never takes one away nor brings one back, and they do not go into the
/// workbook file.
///
/// They are listed without their content, the most recently used first.
abstract interface class AssistantConversationRepository {
  Stream<List<AssistantConversationSummary>> watchConversations();

  Future<List<AssistantConversationSummary>> getConversations();

  /// `null` if it was never saved.
  Future<SavedAssistantConversation?> getConversation(
    AssistantConversationId id,
  );

  /// Adds the conversation, or replaces what was saved of it.
  Future<void> saveConversation(SavedAssistantConversation conversation);

  /// For good: nothing brings it back. Does nothing if it was never saved.
  Future<void> deleteConversation(AssistantConversationId id);
}

/// Kept beside the workbook, like the conversations: neither undone nor in the
/// workbook file.
abstract interface class AssistantChoiceRepository {
  /// `null` until a choice is saved.
  Future<AssistantChoice?> getChoice();

  /// Replaces the previous one.
  Future<void> saveChoice(AssistantChoice choice);
}

/// Thrown at opening, before anything is written, when the saved workbook was
/// last opened by a newer version of the application. This version would not
/// know what the newer one added, and would mark the workbook as its own: the
/// newer one would then apply its changes a second time.
final class StoreFromNewerVersionException implements Exception {
  const StoreFromNewerVersionException({
    required this.storedVersion,
    required this.supportedVersion,
  });

  final int storedVersion;
  final int supportedVersion;

  @override
  String toString() =>
      'StoreFromNewerVersionException(stockage en version $storedVersion, '
      'application en version $supportedVersion)';
}

abstract interface class ExcelliumStore {
  SheetRepository get sheets;

  ColumnRepository get columns;

  RowRepository get rows;

  ViewRepository get views;

  AssistantConversationRepository get assistantConversations;

  AssistantChoiceRepository get assistantChoice;

  /// Runs [action] atomically: either everything is saved, or nothing.
  ///
  /// Two transactions never interleave: the second one waits for the end of the
  /// first, and reads what it wrote. A transaction opened within another one is
  /// part of it.
  Future<T> transaction<T>(Future<T> Function() action);

  Future<void> close();
}

/// What a transaction of an [ExcelliumStoreThatMayRefuse] became: [result] is
/// what its action returned, and [written] is false when nothing it wrote was
/// kept.
typedef TransactionOutcome<T> = ({T result, bool written});

/// A store that may end a transaction with nothing saved, although nothing
/// went wrong: the copy of a guest of a shared workbook, whose host refuses an
/// edit made on a copy that missed the latest edits of the others. The action
/// ran as usual; its writes are just not kept.
abstract interface class ExcelliumStoreThatMayRefuse implements ExcelliumStore {
  /// Like [transaction], and says whether the writes were kept.
  Future<TransactionOutcome<T>> transactionWithOutcome<T>(
    Future<T> Function() action,
  );
}
