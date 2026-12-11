import 'dart:async';

import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/providers.dart';
import '../collaboration/collaboration.dart';
import '../workbook/workbook_providers.dart';
import 'header_click.dart';

/// In display order.
final columnsProvider = StreamProvider.family<List<ColumnDef>, SheetId>(
  (ref, sheetId) => ref.watch(storeProvider).columns.watchColumns(sheetId),
);

/// As the store has them. Read [rowsProvider] instead, which also shows what
/// was just saved.
final storedRowsProvider = StreamProvider.family<List<SheetRow>, SheetId>(
  (ref, sheetId) => ref.watch(storeProvider).rows.watchRows(sheetId),
);

/// As the store has them, with the values of the [pendingSavesProvider] it
/// does not show yet.
final rowsProvider =
    NotifierProvider.family<ShownRows, AsyncValue<List<SheetRow>>, SheetId>(
      ShownRows.new,
    );

class ShownRows extends Notifier<AsyncValue<List<SheetRow>>> {
  ShownRows(this.sheetId);

  final SheetId sheetId;

  @override
  AsyncValue<List<SheetRow>> build() {
    final stored = ref.watch(storedRowsProvider(sheetId));
    final pending = [
      for (final save in ref.watch(pendingSavesProvider))
        if (save.sheetId == sheetId) save,
    ];
    if (pending.isEmpty) return stored;
    return stored.whenData(
      (rows) => [for (final row in rows) _withPendingValues(row, pending)],
    );
  }

  /// After a save, the store gives the rows that were already shown with the
  /// pending values: whatever reads them is not computed a second time.
  @override
  bool updateShouldNotify(
    AsyncValue<List<SheetRow>> previous,
    AsyncValue<List<SheetRow>> next,
  ) =>
      previous is! AsyncData<List<SheetRow>> ||
      next is! AsyncData<List<SheetRow>> ||
      previous.isLoading != next.isLoading ||
      !listEquals(previous.value, next.value);
}

SheetRow _withPendingValues(SheetRow row, List<PendingSave> pending) {
  var shown = row;
  for (final save in pending) {
    if (save.rowId != row.id) continue;
    for (final MapEntry(key: columnId, :value) in save.values.entries) {
      shown = shown.withCell(columnId, value);
    }
  }
  return shown;
}

/// Values saved in a row, shown in [rowsProvider] until the store shows them.
final class PendingSave {
  PendingSave._(this.sheetId, this.rowId, this.values);

  final SheetId sheetId;
  final RowId rowId;
  final Map<ColumnId, CellValue?> values;

  /// From then on, the next rows of the store show these values, or what came
  /// after them.
  bool _saveFinished = false;
  ProviderSubscription<AsyncValue<List<SheetRow>>>? _storedRowsSubscription;

  /// Also when the row is gone.
  bool _isShownBy(List<SheetRow> rows) {
    final row = rows.where((row) => row.id == rowId).firstOrNull;
    return row == null ||
        values.entries.every((saved) => row[saved.key] == saved.value);
  }
}

/// The store shows the values saved a little after the save: without them, a
/// cell would show its old value for a moment, and a row moved in a calendar, a
/// kanban or a timeline would go back to its old place.
///
/// Every change of the values of a row made on screen goes through here.
final pendingSavesProvider = NotifierProvider<PendingSaves, List<PendingSave>>(
  PendingSaves.new,
);

class PendingSaves extends Notifier<List<PendingSave>> {
  @override
  List<PendingSave> build() => const [];

  /// Like [WorkbookService.setValues], shown in the rows at once. A value that
  /// breaks an error-level constraint of its column is not saved, and goes to
  /// [refusedCellWriteProvider].
  Future<void> save(SheetRow row, Map<ColumnDef, CellValue?> values) =>
      _reportingRefusal([(row: row, values: values)], () {
        return _showWhileSaving([
          PendingSave._(row.sheetId, row.id, {
            for (final MapEntry(key: column, :value) in values.entries)
              column.id: value,
          }),
        ], (service) => service.setValues(row, values));
      });

  /// Like [WorkbookService.clearCells], shown in the rows at once. A refusal
  /// goes to [refusedCellWriteProvider], as with [save], and nothing is
  /// emptied.
  Future<void> clearCells(List<SheetRow> rows, List<ColumnDef> columns) =>
      _writeCells([
        for (final row in rows)
          (
            row: row,
            values: <ColumnDef, CellValue?>{
              for (final column in columns)
                if (column.type != ColumnType.formula && row[column.id] != null)
                  column: null,
            },
          ),
      ], (service) => service.clearCells(rows, columns));

  /// Like [WorkbookService.fillCells], shown in the rows at once. A refusal
  /// goes to [refusedCellWriteProvider], and nothing is written.
  Future<void> fillCells(List<RowWrite> writes) =>
      _writeCells(writes, (service) => service.fillCells(writes));

  /// Like [WorkbookService.pasteCells], shown in the rows at once; the rows it
  /// adds come with the store. A refusal goes to [refusedCellWriteProvider],
  /// and nothing is written.
  Future<void> pasteCells(
    SheetId sheetId,
    List<RowWrite> writes, {
    List<Map<ColumnDef, CellValue>> addedRows = const [],
  }) => _reportingRefusal(
    writes,
    () => _showWhileSaving([
      for (final (:row, :values) in writes)
        PendingSave._(row.sheetId, row.id, {
          for (final MapEntry(key: column, :value) in values.entries)
            column.id: value,
        }),
    ], (service) => service.pasteCells(sheetId, writes, addedRows: addedRows)),
  );

  /// [write] saves [writes], which the rows show in the meantime.
  Future<void> _writeCells(
    List<RowWrite> writes,
    Future<void> Function(WorkbookService service) write,
  ) {
    final written = [
      for (final write in writes)
        if (write.values.isNotEmpty) write,
    ];
    if (written.isEmpty) return Future.value();
    return _reportingRefusal(
      written,
      () => _showWhileSaving([
        for (final (:row, :values) in written)
          PendingSave._(row.sheetId, row.id, {
            for (final MapEntry(key: column, :value) in values.entries)
              column.id: value,
          }),
      ], write),
    );
  }

  /// Like [WorkbookService.enterText]: an accepted text is shown in the rows at
  /// once.
  Future<CellEntryRefusal?> enterText(
    SheetRow row,
    ColumnDef column,
    String text,
  ) async {
    final input = parseCellInput(
      column.type,
      text,
      quantityUnit: column.quantityUnit,
      categories: column.categories,
    );
    if (input is! CellInputOk) {
      return ref.read(workbookServiceProvider).enterText(row, column, text);
    }
    // Refused before it shows, rather than shown then taken back.
    if (refusalOf(row, {column: input.value}) case final refusal?) {
      return RefusedByConstraint(refusal.violation);
    }
    return _showWhileSaving(
      [
        PendingSave._(row.sheetId, row.id, {column.id: input.value}),
      ],
      (service) => service.enterText(row, column, text),
      // The service reads the column as it is stored, which may have just
      // changed type.
      savedNothing: (refusal) => refusal != null,
    );
  }

  /// Like [WorkbookService.toggleCellCategory], shown in the rows at once. A
  /// refusal goes to [refusedCellWriteProvider], as with [save].
  Future<void> toggleCellCategory(
    SheetRow row,
    ColumnDef column,
    String categoryName,
  ) {
    final name = categoryName.trim();
    if (name.isEmpty) return Future.value();
    final value = toggleCategory(
      row[column.id],
      name,
      categories: column.categories,
      multiple: column.type == ColumnType.multiCategory,
    );
    return _reportingRefusal(
      [
        (row: row, values: {column: value}),
      ],
      () => _showWhileSaving([
        PendingSave._(row.sheetId, row.id, {column.id: value}),
      ], (service) => service.toggleCellCategory(row, column, name)),
    );
  }

  /// Like [WorkbookService.addRowWith]. `null` when a value breaks an
  /// error-level constraint of its column: nothing is added, and the refusal
  /// goes to [refusedCellWriteProvider].
  Future<SheetRow?> addRowWith(
    SheetId sheetId,
    Map<ColumnId, CellValue> values,
  ) async {
    try {
      return await ref
          .read(workbookServiceProvider)
          .addRowWith(sheetId, values);
    } on ConstraintRefusalException catch (refusal) {
      if (ref.mounted) {
        ref.read(refusedCellWriteProvider.notifier).report(refusal);
      }
      return null;
    }
  }

  /// Runs [write] unless the values of one of [writes] break an error-level
  /// constraint in its row.
  Future<void> _reportingRefusal(
    List<RowWrite> writes,
    Future<void> Function() write,
  ) async {
    final refusals = ref.read(refusedCellWriteProvider.notifier);
    for (final (:row, :values) in writes) {
      if (refusalOf(row, values) case final refusal?) {
        refusals.report(refusal);
        return;
      }
    }
    try {
      await write();
    } on ConstraintRefusalException catch (refusal) {
      // The rows on screen were behind the store.
      if (ref.mounted) refusals.report(refusal);
    }
  }

  /// What the service would refuse, judged from the rows on screen, so as
  /// not to wait for the store.
  ConstraintRefusalException? refusalOf(
    SheetRow row,
    Map<ColumnDef, CellValue?> values,
  ) {
    final sheetColumns =
        ref.read(columnsProvider(row.sheetId)).value ?? const <ColumnDef>[];
    final columns = {for (final column in sheetColumns) column.id: column};
    var filled = row;
    for (final MapEntry(key: column, :value) in values.entries) {
      filled = filled.withCell(column.id, value);
    }
    for (final MapEntry(key: given, :value) in values.entries) {
      if (value == row[given.id]) continue;
      final column = columns[given.id] ?? given;
      if (!column.constraints.refusesAnything) continue;
      final violation = constraintRefusingValue(
        column,
        filled,
        value,
        sheetRows: column.constraints.needsSheetRowsToRefuse
            ? _rowsOnScreen(row.sheetId)
            : const [],
        formulasOver: (rows) => SheetFormulas(
          engine: ref.read(formulaEngineProvider),
          columns: sheetColumns,
          rows: rows,
          now: ref.read(clockProvider)(),
          linkedSheets: linkedSheetsOf(
            row.sheetId,
            sheets: ref.read(sheetsProvider).value ?? const [],
            columnsOf: (sheetId) => ref.read(columnsProvider(sheetId)).value,
            rowsOf: _rowsOnScreen,
          ),
        ),
      );
      if (violation != null) {
        return ConstraintRefusalException(filled, violation);
      }
    }
    return null;
  }

  /// What [rowsProvider] gives, which this provider cannot read: it depends
  /// on it.
  List<SheetRow> _rowsOnScreen(SheetId sheetId) {
    final pending = [
      for (final save in state)
        if (save.sheetId == sheetId) save,
    ];
    return [
      for (final row
          in ref.read(storedRowsProvider(sheetId)).value ?? const <SheetRow>[])
        _withPendingValues(row, pending),
    ];
  }

  /// Each of [saves] is shown in the rows of its sheet until the store shows
  /// it, or until [write] fails or, according to [savedNothing], changes
  /// nothing. In a shared workbook, the host may refuse it: nothing is then
  /// written.
  Future<T> _showWhileSaving<T>(
    List<PendingSave> saves,
    Future<T> Function(WorkbookService service) write, {
    bool Function(T result)? savedNothing,
  }) async {
    for (final pending in saves) {
      pending._storedRowsSubscription = ref.listen(
        storedRowsProvider(pending.sheetId),
        (_, next) {
          final rows = next.value;
          if (rows != null &&
              (pending._saveFinished || pending._isShownBy(rows))) {
            _forget(pending);
          }
        },
      );
    }
    state = [...state, ...saves];
    final service = ref.read(workbookServiceProvider);
    final sharedStore = ref.read(sharedStoreProvider);
    final T result;
    final bool someEditNotWritten;
    try {
      (:result, :someEditNotWritten) = sharedStore == null
          ? (result: await write(service), someEditNotWritten: false)
          : await sharedStore.outcomeOf(() => write(service));
    } catch (_) {
      saves.forEach(_forget);
      rethrow;
    }
    if (!ref.mounted) return result;
    final nothingSaved =
        someEditNotWritten || (savedNothing?.call(result) ?? false);
    for (final pending in saves) {
      final rows = ref.read(storedRowsProvider(pending.sheetId)).value;
      if (rows == null || pending._isShownBy(rows) || nothingSaved) {
        _forget(pending);
      } else {
        pending._saveFinished = true;
      }
    }
    return result;
  }

  void _forget(PendingSave pending) {
    pending._storedRowsSubscription?.close();
    if (!ref.mounted || !state.contains(pending)) return;
    state = [
      for (final other in state)
        if (!identical(other, pending)) other,
    ];
  }
}

/// A cell value that an error-level constraint of its column refused, when it
/// was picked, dragged or created rather than typed: the edit bar explains it
/// when it is the selected cell, a message otherwise. Each refusal is a new
/// state, even when it repeats the previous one.
final refusedCellWriteProvider =
    NotifierProvider<RefusedCellWrites, ConstraintRefusalException?>(
      RefusedCellWrites.new,
    );

class RefusedCellWrites extends Notifier<ConstraintRefusalException?> {
  @override
  ConstraintRefusalException? build() => null;

  void report(ConstraintRefusalException refusal) => state = refusal;

  @override
  bool updateShouldNotify(
    ConstraintRefusalException? previous,
    ConstraintRefusalException? next,
  ) => !identical(previous, next);
}

/// The cells of the sheet that break a constraint of their column, as the rows
/// are shown.
final constraintViolationsProvider =
    Provider.family<SheetConstraintViolations, SheetId>((ref, sheetId) {
      final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
      // Without constraints, the rows are not even watched.
      if (columns.every((column) => column.constraints.isEmpty)) {
        return SheetConstraintViolations.none;
      }
      final rows = ref.watch(rowsProvider(sheetId)).value ?? const [];
      final hasConditions = columns.any(
        (column) => column.constraints.conditions.isNotEmpty,
      );
      // The formulas follow every row and every column: a condition of a
      // column is computed again when a column it cites changes.
      return sheetConstraintViolations(
        columns,
        rows,
        formulas: hasConditions
            ? ref.watch(sheetFormulasProvider(sheetId))
            : null,
      );
    });

/// For displaying a row where it is referenced.
final rowLabelsProvider = Provider.family<Map<RowId, String>, SheetId>((
  ref,
  sheetId,
) {
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  final rows = ref.watch(rowsProvider(sheetId)).value ?? const [];
  return {for (final row in rows) row.id: rowLabel(row, columns)};
});

/// A cell that references several rows of the sheet shows them in this order
/// (see `rowIdsInSheetOrder`).
final rowPositionsProvider = Provider.family<Map<RowId, int>, SheetId>((
  ref,
  sheetId,
) {
  final rows = ref.watch(rowsProvider(sheetId)).value ?? const [];
  return {for (final row in rows) row.id: row.position};
});

/// The row the grid must bring into view once it shows it, and the column too
/// when there is one: the row of a kanban card the user asked to see in the
/// grid, or the cell reached with the keyboard. `null` once done.
final rowToRevealProvider =
    NotifierProvider<RowToReveal, ({RowId rowId, ColumnId? columnId})?>(
      RowToReveal.new,
    );

class RowToReveal extends Notifier<({RowId rowId, ColumnId? columnId})?> {
  @override
  ({RowId rowId, ColumnId? columnId})? build() => null;

  void reveal(RowId rowId, {ColumnId? columnId}) =>
      state = (rowId: rowId, columnId: columnId);

  void done() => state = null;
}

sealed class GridSelection {
  const GridSelection();

  /// Selected by clicks on their headers.
  Set<ColumnId> get wholeColumnIds => const {};

  /// Selected by clicks on their numbers.
  Set<RowId> get wholeRowIds => const {};
}

/// A cell, a calc cell or one whole column: a selection that lies in a single
/// column.
sealed class SelectionInColumn extends GridSelection {
  const SelectionInColumn(this.columnId);

  final ColumnId columnId;
}

final class CellSelected extends SelectionInColumn {
  const CellSelected(this.rowId, super.columnId);

  final RowId rowId;

  @override
  bool operator ==(Object other) =>
      other is CellSelected &&
      other.rowId == rowId &&
      other.columnId == columnId;

  @override
  int get hashCode => Object.hash(rowId, columnId);
}

final class ColumnSelected extends SelectionInColumn {
  const ColumnSelected(super.columnId);

  @override
  Set<ColumnId> get wholeColumnIds => {columnId};

  @override
  bool operator ==(Object other) =>
      other is ColumnSelected && other.columnId == columnId;

  @override
  int get hashCode => Object.hash(ColumnSelected, columnId);
}

/// Two whole columns or more, picked with Ctrl+click or Shift+click. A single
/// one is a [ColumnSelected]: only that one can be styled, sorted, grouped or
/// given a formula.
final class ColumnsSelected extends GridSelection {
  ColumnsSelected(Iterable<ColumnId> columnIds, {required this.anchor})
    : columnIds = Set.unmodifiable(columnIds);

  final Set<ColumnId> columnIds;

  /// Where Shift+click extends the selection from.
  final ColumnId anchor;

  @override
  Set<ColumnId> get wholeColumnIds => columnIds;

  @override
  bool operator ==(Object other) =>
      other is ColumnsSelected &&
      other.anchor == anchor &&
      _sameIds(other.columnIds, columnIds);

  @override
  int get hashCode =>
      Object.hash(ColumnsSelected, anchor, Object.hashAllUnordered(columnIds));
}

typedef CellAt = ({RowId rowId, ColumnId columnId});

/// The ones of [shownInOrder] from [from] to [to], both included, whichever
/// comes first. Empty when one of the two is not shown.
List<T> shownFromTo<T>(List<T> shownInOrder, T from, T to) {
  final start = shownInOrder.indexOf(from);
  final end = shownInOrder.indexOf(to);
  if (start < 0 || end < 0) return const [];
  return start <= end
      ? shownInOrder.sublist(start, end + 1)
      : shownInOrder.sublist(end, start + 1);
}

/// The cells picked by dragging the mouse from [anchor] to [extent], or with
/// Shift+click: the rectangle of the rows and columns the grid shows between
/// the two, as in a spreadsheet. The rectangle follows the display order, not
/// the order of the sheet. A single cell is a [CellSelected].
final class CellRangeSelected extends GridSelection {
  const CellRangeSelected(this.anchor, this.extent);

  /// Where the drag started: it stays while the other corner follows the
  /// pointer.
  final CellAt anchor;
  final CellAt extent;

  /// The rows of [shownInOrder] from that of [anchor] to that of [extent].
  /// Empty when one of the two is no longer shown.
  List<RowId> rowIdsAmong(List<RowId> shownInOrder) =>
      shownFromTo(shownInOrder, anchor.rowId, extent.rowId);

  List<ColumnId> columnIdsAmong(List<ColumnId> shownInOrder) =>
      shownFromTo(shownInOrder, anchor.columnId, extent.columnId);

  @override
  bool operator ==(Object other) =>
      other is CellRangeSelected &&
      other.anchor == anchor &&
      other.extent == extent;

  @override
  int get hashCode => Object.hash(CellRangeSelected, anchor, extent);
}

/// A calc cell below a column, at the bottom of the grid. [index] is a
/// zero-based line number.
final class CalcCellSelected extends SelectionInColumn {
  const CalcCellSelected(this.index, super.columnId);

  final int index;

  @override
  bool operator ==(Object other) =>
      other is CalcCellSelected &&
      other.index == index &&
      other.columnId == columnId;

  @override
  int get hashCode => Object.hash(CalcCellSelected, index, columnId);
}

/// The cell of a column on a group row. Its content applies to all the groups;
/// [groupKey] tells which one was clicked.
final class GroupCalcSelected extends SelectionInColumn {
  const GroupCalcSelected(super.columnId, this.groupKey);

  final String groupKey;

  @override
  bool operator ==(Object other) =>
      other is GroupCalcSelected &&
      other.columnId == columnId &&
      other.groupKey == groupKey;

  @override
  int get hashCode => Object.hash(GroupCalcSelected, columnId, groupKey);
}

final class RowSelected extends GridSelection {
  const RowSelected(this.rowId);

  final RowId rowId;

  @override
  Set<RowId> get wholeRowIds => {rowId};

  @override
  bool operator ==(Object other) =>
      other is RowSelected && other.rowId == rowId;

  @override
  int get hashCode => Object.hash(RowSelected, rowId);
}

/// Two whole rows or more, picked with Ctrl+click or Shift+click. A single one
/// is a [RowSelected].
final class RowsSelected extends GridSelection {
  RowsSelected(Iterable<RowId> rowIds, {required this.anchor})
    : rowIds = Set.unmodifiable(rowIds);

  final Set<RowId> rowIds;

  /// Where Shift+click extends the selection from.
  final RowId anchor;

  @override
  Set<RowId> get wholeRowIds => rowIds;

  @override
  bool operator ==(Object other) =>
      other is RowsSelected &&
      other.anchor == anchor &&
      _sameIds(other.rowIds, rowIds);

  @override
  int get hashCode =>
      Object.hash(RowsSelected, anchor, Object.hashAllUnordered(rowIds));
}

bool _sameIds<T>(Set<T> some, Set<T> others) =>
    some.length == others.length && some.containsAll(others);

/// The rows a drag of their numbers moves, or the columns a drag of their
/// headers moves: they show faded until the drop. Empty without a drag.
class MovedByDrag<T> extends Notifier<Set<T>> {
  @override
  Set<T> build() => const {};

  void start(Set<T> ids) => state = ids;

  void end() => state = const {};
}

final rowsMovedByDragProvider =
    NotifierProvider<MovedByDrag<RowId>, Set<RowId>>(MovedByDrag<RowId>.new);

final columnsMovedByDragProvider =
    NotifierProvider<MovedByDrag<ColumnId>, Set<ColumnId>>(
      MovedByDrag<ColumnId>.new,
    );

final selectionProvider = NotifierProvider<Selection, GridSelection?>(
  Selection.new,
);

class Selection extends Notifier<GridSelection?> {
  @override
  GridSelection? build() {
    // Switching tabs clears the selection.
    ref.watch(activeSheetProvider.select((sheet) => sheet?.id));
    return null;
  }

  /// With [edit], the edit bar takes the input: that is the case when the cell
  /// is clicked in the grid.
  void select(RowId rowId, ColumnId columnId, {bool edit = false}) {
    state = CellSelected(rowId, columnId);
    if (edit) _requestEdit();
  }

  /// Unlike a click, a single cell does not take the input: the mouse button
  /// may still be down.
  void selectCells(CellAt anchor, CellAt extent) => state = anchor == extent
      ? CellSelected(anchor.rowId, anchor.columnId)
      : CellRangeSelected(anchor, extent);

  void selectColumn(ColumnId columnId) => state = ColumnSelected(columnId);

  void selectRow(RowId rowId) => state = RowSelected(rowId);

  /// [shownColumnIds], in display order, gives the range of a Shift+click.
  void clickColumnHeader(
    ColumnId columnId,
    HeaderClick click, {
    required List<ColumnId> shownColumnIds,
  }) {
    final current = state;
    final (:ids, :anchor) = _afterHeaderClick<ColumnId>(
      columnId,
      click,
      selected: current?.wholeColumnIds ?? const {},
      anchor: switch (current) {
        ColumnsSelected(:final anchor) => anchor,
        SelectionInColumn(:final columnId) => columnId,
        CellRangeSelected(:final anchor) => anchor.columnId,
        _ => null,
      },
      shownInOrder: shownColumnIds,
    );
    state = switch (ids.length) {
      0 => null,
      1 => ColumnSelected(ids.single),
      _ => ColumnsSelected(ids, anchor: anchor),
    };
  }

  /// [shownRowIds], in display order, gives the range of a Shift+click.
  void clickRowNumber(
    RowId rowId,
    HeaderClick click, {
    required List<RowId> shownRowIds,
  }) {
    final current = state;
    final (:ids, :anchor) = _afterHeaderClick<RowId>(
      rowId,
      click,
      selected: current?.wholeRowIds ?? const {},
      anchor: switch (current) {
        RowsSelected(:final anchor) => anchor,
        RowSelected(:final rowId) || CellSelected(:final rowId) => rowId,
        CellRangeSelected(:final anchor) => anchor.rowId,
        _ => null,
      },
      shownInOrder: shownRowIds,
    );
    state = switch (ids.length) {
      0 => null,
      1 => RowSelected(ids.single),
      _ => RowsSelected(ids, anchor: anchor),
    };
  }

  /// Shared by columns and rows. A Shift+click without an anchor in view
  /// selects the clicked one alone.
  static ({Set<T> ids, T anchor}) _afterHeaderClick<T>(
    T clicked,
    HeaderClick click, {
    required Set<T> selected,
    required T? anchor,
    required List<T> shownInOrder,
  }) {
    switch (click) {
      case HeaderClick.plain:
        return (ids: {clicked}, anchor: clicked);
      case HeaderClick.toggling:
        final ids = {...selected};
        if (!ids.remove(clicked)) ids.add(clicked);
        return (ids: ids, anchor: clicked);
      case HeaderClick.extending:
        final from = anchor == null ? -1 : shownInOrder.indexOf(anchor);
        final to = shownInOrder.indexOf(clicked);
        if (anchor == null || from < 0 || to < 0) {
          return (ids: {clicked}, anchor: clicked);
        }
        final (first, last) = from < to ? (from, to) : (to, from);
        return (
          ids: shownInOrder.sublist(first, last + 1).toSet(),
          anchor: anchor,
        );
    }
  }

  void selectCalcCell(int index, ColumnId columnId, {bool edit = false}) {
    state = CalcCellSelected(index, columnId);
    if (edit) _requestEdit();
  }

  void selectGroupCalc(
    ColumnId columnId,
    String groupKey, {
    bool edit = false,
  }) {
    state = GroupCalcSelected(columnId, groupKey);
    if (edit) _requestEdit();
  }

  void clear() => state = null;

  void _requestEdit() => ref.read(editRequestProvider.notifier).request();
}

/// Requests for immediate input: the value changes on every click on a cell,
/// and the edit bar responds by giving focus to its field.
///
/// It is a separate signal from the selection, because clicking the already
/// selected cell a second time must also hand over to the field.
final editRequestProvider = NotifierProvider<EditRequest, int>(EditRequest.new);

class EditRequest extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

/// The row and the column are up to date. `null` when nothing is selected, or
/// when the selection is not a cell.
typedef SelectedCell = ({SheetRow row, ColumnDef column});

final selectedCellProvider = Provider<SelectedCell?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final selection = ref.watch(selectionProvider);
  if (sheet == null || selection is! CellSelected) return null;
  final column = _findColumn(ref, sheet.id, selection.columnId);
  final row = ref.watch(selectedRowProvider);
  if (column == null || row == null) return null;
  return (row: row, column: column);
});

/// The row of the selected cell, or the entirely selected row, up to date.
final selectedRowProvider = Provider<SheetRow?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final rowId = switch (ref.watch(selectionProvider)) {
    CellSelected(:final rowId) || RowSelected(:final rowId) => rowId,
    _ => null,
  };
  if (sheet == null || rowId == null) return null;
  final rows = ref.watch(rowsProvider(sheet.id)).value ?? const [];
  for (final row in rows) {
    if (row.id == rowId) return row;
  }
  return null;
});

/// The rows selected by clicks on their numbers, up to date, in the order of
/// the sheet.
final selectedWholeRowsProvider = Provider<List<SheetRow>>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final ids = ref.watch(selectionProvider)?.wholeRowIds ?? const {};
  if (sheet == null || ids.isEmpty) return const [];
  final rows = ref.watch(rowsProvider(sheet.id)).value ?? const [];
  return [
    for (final row in rows)
      if (ids.contains(row.id)) row,
  ];
});

/// The columns selected by clicks on their headers, up to date, in the order of
/// the sheet.
final selectedWholeColumnsProvider = Provider<List<ColumnDef>>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final ids = ref.watch(selectionProvider)?.wholeColumnIds ?? const {};
  if (sheet == null || ids.isEmpty) return const [];
  final columns = ref.watch(columnsProvider(sheet.id)).value ?? const [];
  return [
    for (final column in columns)
      if (ids.contains(column.id)) column,
  ];
});

/// The column of the selected cell, or the entirely selected column. `null` for
/// a calc cell, which cannot be styled.
final selectedColumnProvider = Provider<ColumnDef?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final selection = ref.watch(selectionProvider);
  if (sheet == null) return null;
  return switch (selection) {
    CellSelected(:final columnId) ||
    ColumnSelected(:final columnId) => _findColumn(ref, sheet.id, columnId),
    _ => null,
  };
});

/// The column of the selected calc cell, up to date.
final calcColumnProvider = Provider<ColumnDef?>((ref) {
  final sheet = ref.watch(activeSheetProvider);
  final selection = ref.watch(selectionProvider);
  if (sheet == null) return null;
  return switch (selection) {
    CalcCellSelected(:final columnId) ||
    GroupCalcSelected(:final columnId) => _findColumn(ref, sheet.id, columnId),
    _ => null,
  };
});

/// What the formulas of [sheetId] read of the other [sheets]: their columns,
/// and the rows of those linked to it by Reference columns, one way or the
/// other. [columnsOf] and [rowsOf] give `null` while they are loading.
LinkedSheets linkedSheetsOf(
  SheetId sheetId, {
  required List<Sheet> sheets,
  required List<ColumnDef>? Function(SheetId sheetId) columnsOf,
  required List<SheetRow>? Function(SheetId sheetId) rowsOf,
}) {
  final columns = {
    for (final sheet in sheets) sheet.id: columnsOf(sheet.id) ?? const [],
  };
  return LinkedSheets(
    sheets: sheets,
    columns: columns,
    rows: {
      for (final linked in LinkedSheets.reachableFrom(sheetId, columns))
        if (linked != sheetId) linked: rowsOf(linked) ?? const [],
    },
  );
}

final sheetFormulasProvider = Provider.family<SheetFormulas, SheetId>((
  ref,
  sheetId,
) {
  final now = ref.watch(clockProvider)();
  Timer? untilTheNextMinute;
  ref.onDispose(() => untilTheNextMinute?.cancel());
  return SheetFormulas(
    engine: ref.watch(formulaEngineProvider),
    columns: ref.watch(columnsProvider(sheetId)).value ?? const [],
    rows: ref.watch(rowsProvider(sheetId)).value ?? const [],
    // Read when the sheet changes: Aujourdhui() moves to the next day with the
    // first change after midnight.
    now: now,
    // Maintenant() is computed again at every minute, as long as a formula
    // shown reads it: only then does the sheet start the timer.
    onTimeOfDayRead: () => untilTheNextMinute ??= Timer(
      _untilTheNextMinute(now),
      ref.invalidateSelf,
    ),
    linkedSheets: linkedSheetsOf(
      sheetId,
      sheets: ref.watch(sheetsProvider).value ?? const [],
      columnsOf: (linked) => ref.watch(columnsProvider(linked)).value,
      rowsOf: (linked) => ref.watch(rowsProvider(linked)).value,
    ),
  );
});

/// What a Formula column gives, shown with its type ("Formule (Durée)"):
/// `null` while its formula is empty or rejected, and for any other column.
final formulaResultUnitProvider =
    Provider.family<FormulaUnit?, ({SheetId sheetId, ColumnId columnId})>((
      ref,
      key,
    ) {
      final columns = ref.watch(columnsProvider(key.sheetId)).value;
      final column = columns
          ?.where((column) => column.id == key.columnId)
          .firstOrNull;
      if (column == null ||
          column.type != ColumnType.formula ||
          column.formula.trim().isEmpty) {
        return null;
      }
      final values = ref
          .watch(sheetFormulasProvider(key.sheetId))
          .column(key.columnId);
      return values.hasError ? null : values.unit;
    });

/// The result of the Formula [column] for [row], as a cell of the type of the
/// result; `null` when the formula gives nothing there, or is in error.
({CellValue value, ColumnType type})? computedCell(
  SheetFormulas formulas,
  ColumnDef column,
  SheetRow row,
) {
  return formulas.column(column.id).cellAt(row.id);
}

Duration _untilTheNextMinute(DateTime now) =>
    const Duration(minutes: 1) -
    Duration(
      seconds: now.second,
      milliseconds: now.millisecond,
      microseconds: now.microsecond,
    );

/// Display setting, only kept for the session. The pane is initially folded, so
/// that all the room goes to the table.
typedef CalcPaneState = ({double height, bool hidden});

final calcPaneProvider = NotifierProvider<CalcPane, CalcPaneState>(
  CalcPane.new,
);

class CalcPane extends Notifier<CalcPaneState> {
  static const double defaultHeight = 96;
  static const double minHeight = 32;
  static const double maxHeight = 420;

  /// Below this height, dragging the bar folds the pane.
  static const double collapseBelow = 14;

  @override
  CalcPaneState build() => (height: defaultHeight, hidden: true);

  void setHeight(double height) => state = (
    height: height.clamp(minHeight, maxHeight).toDouble(),
    hidden: false,
  );

  void toggle() => state = (height: state.height, hidden: !state.hidden);

  void hide() => state = (height: state.height, hidden: true);

  void show() => state = (height: state.height, hidden: false);

  void reset() => state = (height: defaultHeight, hidden: false);
}

ColumnDef? _findColumn(Ref ref, SheetId sheetId, ColumnId columnId) {
  final columns = ref.watch(columnsProvider(sheetId)).value ?? const [];
  for (final column in columns) {
    if (column.id == columnId) return column;
  }
  return null;
}

/// Size being set with the mouse, before it is saved: the grid follows the
/// gesture without writing to the storage on every pixel.
typedef ResizePreview = ({String id, double size});

final columnResizeProvider = NotifierProvider<ResizeState, ResizePreview?>(
  ResizeState.new,
);

final rowResizeProvider = NotifierProvider<ResizeState, ResizePreview?>(
  ResizeState.new,
);

class ResizeState extends Notifier<ResizePreview?> {
  @override
  ResizePreview? build() => null;

  void update(String id, double size) => state = (id: id, size: size);

  void end() => state = null;
}
