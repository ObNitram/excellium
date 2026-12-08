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
}

/// Columns are sorted by position.
abstract interface class ColumnRepository {
  Stream<List<ColumnDef>> watchColumns(SheetId sheetId);

  Future<List<ColumnDef>> getColumns(SheetId sheetId);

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
}

/// Rows are sorted by position.
abstract interface class RowRepository {
  Stream<List<SheetRow>> watchRows(SheetId sheetId);

  Future<List<SheetRow>> getRows(SheetId sheetId);

  /// The row is placed last.
  Future<SheetRow> addRow(SheetId sheetId);

  /// Adds [rows] after those of the sheet, in their order, each with its
  /// identifier, height, cells and styles; their positions are ignored. Meant
  /// for a whole sheet read from a file, written at once rather than cell by
  /// cell.
  Future<void> addRows(SheetId sheetId, List<SheetRow> rows);

  /// `null` empties the cell.
  Future<void> setCell(RowId rowId, ColumnId columnId, CellValue? value);

  /// `null` or an empty style removes the style of the cell.
  Future<void> setCellStyle(RowId rowId, ColumnId columnId, CellStyle? style);

  /// `null` restores the default height.
  Future<void> setRowHeight(RowId rowId, double? height);

  /// Also deletes its cells.
  Future<void> deleteRow(RowId id);

  /// Also deletes their cells. The rows that remain are renumbered once, rather
  /// than once per deleted row. Identifiers of missing rows are ignored.
  Future<void> deleteRows(Iterable<RowId> ids);
}

/// Views are sorted by position.
abstract interface class ViewRepository {
  Stream<List<SavedView>> watchViews(SheetId sheetId);

  Future<List<SavedView>> getViews(SheetId sheetId);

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
}

/// The conversations with the assistant are kept beside the workbook: they are
/// not part of [ExcelliumStore.snapshot], so undoing never takes one away nor
/// brings one back, and they do not go into the workbook file.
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

/// Kept beside the workbook, like the conversations: neither in
/// [ExcelliumStore.snapshot] nor in the workbook file.
abstract interface class AssistantChoiceRepository {
  /// `null` until a choice is saved.
  Future<AssistantChoice?> getChoice();

  /// Replaces the previous one.
  Future<void> saveChoice(AssistantChoice choice);
}

/// Its content is specific to each storage engine: only the store that took it,
/// with [ExcelliumStore.snapshot], can restore it.
abstract interface class WorkbookSnapshot {}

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

  /// Covers the whole workbook, including the styles and the saved views.
  Future<WorkbookSnapshot> snapshot();

  /// Puts the workbook back exactly in the state of [snapshot], identifiers
  /// included, and notifies the open streams. [snapshot] must come from this
  /// same store.
  Future<void> restore(WorkbookSnapshot snapshot);

  Future<void> close();
}
