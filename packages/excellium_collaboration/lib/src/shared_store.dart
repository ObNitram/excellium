import 'dart:async';

import 'package:excellium_core/excellium_core.dart';

import 'store_operations.dart';

/// What became of an edit that a guest submitted to the host.
enum SubmittedEditOutcome {
  /// The host ordered it, and it was written here in that order.
  written,

  /// The host could not apply it, as it was made on a copy that missed the
  /// latest edits of the others (a row deleted meanwhile): nothing of it was
  /// written anywhere.
  refused,

  /// The sharing ended before the host ordered it.
  sharingEnded,
}

/// What a [SharedStore] does with the writes made on this device, once its
/// workbook is shared. The collaboration session implements it.
abstract interface class WorkbookSharing {
  /// True on the host: its copy is the reference, and it gives the edits of
  /// everyone their order. False on a guest.
  bool get ordersEdits;

  /// False on a guest until the host's workbook has replaced the copy of this
  /// device ([SharedStore.replaceWholeWorkbook]): until then, its edits are
  /// only written here, and the replacement drops them.
  bool get holdsSharedWorkbook;

  /// On the host: [operations] were just written here, as one edit. Called
  /// before any other edit starts, so that the order of the calls is the
  /// order of the writes.
  void published(List<StoreOperation> operations);

  /// On a guest: sends [operations] to the host. Completes once the host has
  /// ordered them and they were applied to this copy, once it refused them,
  /// or once the sharing ended.
  Future<SubmittedEditOutcome> submitted(List<StoreOperation> operations);
}

/// The store of a workbook that may be shared with others: it wraps the store
/// of this device, and does not change its behavior while the workbook is not
/// shared.
///
/// Once shared, every edit (a transaction, or a single write outside of one)
/// is recorded as a list of [StoreOperation]s:
/// - on the host, the edit is written, then [WorkbookSharing.published];
/// - on a guest, the edit is run to find what it writes, then taken back, and
///   [WorkbookSharing.submitted] to the host. The guest's copy only changes in
///   the order the host gives, so that it never differs from the host's. The
///   edit completes once its writes came back from the host and were applied:
///   what follows reads them, as it would without sharing. When the host
///   refuses it, the edit completes all the same, with nothing written
///   ([transactionWithOutcome]), and [refusedEdits] says so. When the sharing
///   ends first, the copy here is this device's alone, and the edit is
///   written in it.
///
/// The writes that come from the others ([applyOrderedEdit],
/// [applyEditOfGuest]) go straight to the store of this device, and so stay
/// out of the undo history: each person only undoes their own edits.
final class SharedStore implements ExcelliumStoreThatMayRefuse {
  SharedStore(this._local) {
    sheets = _SharedSheets(_local.sheets, this);
    columns = _SharedColumns(_local.columns, this);
    rows = _SharedRows(_local.rows, this);
    views = _SharedViews(_local.views, this);
  }

  final ExcelliumStore _local;
  WorkbookSharing? _sharing;
  final _refusedEdits = StreamController<void>.broadcast();

  /// An event for each edit of this device that was not written: the host
  /// refused it, or the sharing ended before the host ordered it and the
  /// edits of the others left it nothing to apply to here.
  Stream<void> get refusedEdits => _refusedEdits.stream;

  /// Runs [edits], made on this device, and tells whether one of them was
  /// not written, as [refusedEdits] says: whatever showed it while it was
  /// sent stops showing it.
  Future<({T result, bool someEditNotWritten})> outcomeOf<T>(
    Future<T> Function() edits,
  ) async {
    final editsNotWritten = _EditsNotWritten();
    final result = await runZoned(
      edits,
      zoneValues: {_editsNotWrittenZoneKey: editsNotWritten},
    );
    return (result: result, someEditNotWritten: editsNotWritten.someEdit);
  }

  /// The edits of this device and those of the others, one at a time: the
  /// host numbers them in the order they are written.
  Future<void> _lastEdit = Future.value();

  /// Holds the operations of the edit being recorded, across its awaits.
  final Object _editZoneKey = Object();

  /// Marks an edit that is not shared, across its awaits. An edit started
  /// before the workbook was shared stays local to its end: otherwise its last
  /// writes would be shared alone, and a guest would wait for the host from
  /// inside a transaction that keeps the store locked, and so the host's
  /// workbook from being written.
  final Object _localEditZoneKey = Object();

  /// Holds the [_EditsNotWritten] of the [outcomeOf] in progress.
  final Object _editsNotWrittenZoneKey = Object();

  @override
  late final SheetRepository sheets;

  @override
  late final ColumnRepository columns;

  @override
  late final RowRepository rows;

  @override
  late final ViewRepository views;

  /// Neither undone nor shared: each person keeps their own conversations.
  @override
  AssistantConversationRepository get assistantConversations =>
      _local.assistantConversations;

  @override
  AssistantChoiceRepository get assistantChoice => _local.assistantChoice;

  bool get isShared => _sharing != null;

  /// `null` stops sharing: the edits are again written here only.
  set sharing(WorkbookSharing? sharing) => _sharing = sharing;

  List<StoreOperation>? get _operationsOfTheEditInProgress =>
      Zone.current[_editZoneKey] as List<StoreOperation>?;

  bool get _isInLocalEdit => Zone.current[_localEditZoneKey] == true;

  @override
  Future<T> transaction<T>(Future<T> Function() action) async =>
      (await transactionWithOutcome(action)).result;

  @override
  Future<TransactionOutcome<T>> transactionWithOutcome<T>(
    Future<T> Function() action,
  ) async {
    final sharing = _sharing;
    if (_operationsOfTheEditInProgress != null || _isInLocalEdit) {
      return (result: await _local.transaction(action), written: true);
    }
    if (sharing == null) {
      return (result: await _writtenLocally(action), written: true);
    }
    if (sharing.ordersEdits) {
      return (result: await _writtenAsHost(sharing, action), written: true);
    }
    if (!sharing.holdsSharedWorkbook) {
      // One at a time with the replacement: written before it, and dropped.
      return (
        result: await _oneEditAtATime(() => _writtenLocally(action)),
        written: true,
      );
    }
    return _submittedAsGuest(sharing, action);
  }

  Future<T> _writtenLocally<T>(Future<T> Function() action) => runZoned(
    () => _local.transaction(action),
    zoneValues: {_localEditZoneKey: true},
  );

  Future<T> _writtenAsHost<T>(
    WorkbookSharing sharing,
    Future<T> Function() action,
  ) => _oneEditAtATime(() async {
    final operations = <StoreOperation>[];
    final result = await runZoned(
      () => _local.transaction(action),
      zoneValues: {_editZoneKey: operations},
    );
    if (operations.isNotEmpty) sharing.published(operations);
    return result;
  });

  Future<TransactionOutcome<T>> _submittedAsGuest<T>(
    WorkbookSharing sharing,
    Future<T> Function() action,
  ) async {
    final operations = <StoreOperation>[];
    late T result;
    await _oneEditAtATime(() async {
      // A transaction of the store is taken back by throwing out of it.
      try {
        await runZoned(
          () => _local.transaction(() async {
            result = await action();
            throw const _TakenBack();
          }),
          zoneValues: {_editZoneKey: operations},
        );
      } on _TakenBack {
        // The copy is as it was: the host decides when the edit is written.
      }
    });
    if (operations.isEmpty) return (result: result, written: true);
    final written = switch (await sharing.submitted(operations)) {
      SubmittedEditOutcome.written => true,
      SubmittedEditOutcome.refused => false,
      SubmittedEditOutcome.sharingEnded => await _writtenHereAlone(operations),
    };
    if (!written) {
      _refusedEdits.add(null);
      (Zone.current[_editsNotWrittenZoneKey] as _EditsNotWritten?)?.someEdit =
          true;
    }
    return (result: result, written: written);
  }

  /// Once the sharing ended, the copy here is this device's alone: an edit
  /// still waiting for the host is written in it, unless the edits of the
  /// others written meanwhile left it nothing to apply to, which the store
  /// says by failing.
  Future<bool> _writtenHereAlone(List<StoreOperation> operations) =>
      _oneEditAtATime(() async {
        try {
          await _local.transaction(() async {
            for (final operation in operations) {
              await operation.applyTo(_local);
            }
          });
        } on Object {
          return false;
        }
        return true;
      });

  Future<T> _oneEditAtATime<T>(Future<T> Function() edit) {
    final result = _lastEdit.then((_) => edit());
    _lastEdit = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Runs [write] as part of the edit in progress, or as an edit of its own.
  Future<T> _write<T>(
    Future<T> Function() write,
    StoreOperation Function(T result) operationOf,
  ) async {
    if (_sharing == null || _isInLocalEdit) return write();
    final operations = _operationsOfTheEditInProgress;
    if (operations == null) {
      return transaction(() => _write(write, operationOf));
    }
    final result = await write();
    operations.add(operationOf(result));
    return result;
  }

  /// On a guest: an edit the host ordered, written here in that order.
  Future<void> applyOrderedEdit(List<StoreOperation> operations) =>
      _oneEditAtATime(
        () => _local.transaction(() async {
          for (final operation in operations) {
            await operation.applyTo(_local);
          }
        }),
      );

  /// On the host: the edit of a guest, written here if it still applies.
  /// [whenWritten] runs before any other edit starts, to number it. Returns
  /// false, without writing anything, when one of its writes fails: it was
  /// made on a copy that missed the latest edits (a row deleted meanwhile).
  Future<bool> applyEditOfGuest(
    List<StoreOperation> operations, {
    required void Function() whenWritten,
  }) => _oneEditAtATime(() async {
    try {
      await _local.transaction(() async {
        for (final operation in operations) {
          await operation.applyTo(_local);
        }
      });
    } on Object {
      return false;
    }
    whenWritten();
    return true;
  });

  /// Reads the whole workbook between two edits, for a guest that joins:
  /// [whenRead] runs before any other edit starts, to tell which edits the
  /// content already holds.
  Future<WorkbookContent> readWholeWorkbook({
    required void Function() whenRead,
  }) => _oneEditAtATime(() async {
    final content = await _local.transaction(
      () async => WorkbookContent([
        for (final sheet in await _local.sheets.getSheets())
          SheetContent(
            sheet: sheet,
            columns: await _local.columns.getColumns(sheet.id),
            rows: await _local.rows.getRows(sheet.id),
            views: await _local.views.getViews(sheet.id),
          ),
      ]),
    );
    whenRead();
    return content;
  });

  /// On a guest that joins: its copy becomes [content], with the identifiers
  /// of the host's copy, which the edits to come name. [whenReplaced] runs
  /// before any other edit starts, so that the edits that follow are shared.
  Future<void> replaceWholeWorkbook(
    WorkbookContent content, {
    required void Function() whenReplaced,
  }) => _oneEditAtATime(() async {
    await _local.transaction(() async {
      for (final sheet in await _local.sheets.getSheets()) {
        await _local.sheets.deleteSheet(sheet.id);
      }
      for (final sheetContent in content.sheets) {
        final sheetId = sheetContent.sheet.id;
        await _local.sheets.insertSheet(sheetContent.sheet);
        for (final column in sheetContent.columns) {
          await _local.columns.insertColumn(column);
        }
        await _local.rows.addRows(sheetId, sheetContent.rows);
        for (final view in sheetContent.views) {
          await _local.views.insertView(view);
          if (view.isDefault) {
            await _local.views.setDefaultView(sheetId, view.id);
          }
        }
      }
    });
    whenReplaced();
  });

  @override
  Future<void> close() async {
    await _refusedEdits.close();
    await _local.close();
  }
}

final class _EditsNotWritten {
  bool someEdit = false;
}

/// Thrown to take back the writes of a guest's edit once they are recorded.
final class _TakenBack implements Exception {
  const _TakenBack();
}

final class _SharedSheets implements SheetRepository {
  _SharedSheets(this._local, this._store);

  final SheetRepository _local;
  final SharedStore _store;

  @override
  Stream<List<Sheet>> watchSheets() => _local.watchSheets();

  @override
  Future<List<Sheet>> getSheets() => _local.getSheets();

  @override
  Future<Sheet> createSheet({required String name}) =>
      _store._write(() => _local.createSheet(name: name), InsertSheet.new);

  @override
  Future<void> renameSheet(SheetId id, String name) => _store._write(
    () => _local.renameSheet(id, name),
    (_) => RenameSheet(id, name),
  );

  @override
  Future<void> reorderSheets(List<SheetId> orderedIds) => _store._write(
    () => _local.reorderSheets(orderedIds),
    (_) => ReorderSheets([...orderedIds]),
  );

  @override
  Future<void> deleteSheet(SheetId id) =>
      _store._write(() => _local.deleteSheet(id), (_) => DeleteSheet(id));

  @override
  Future<void> insertSheet(Sheet sheet) =>
      _store._write(() => _local.insertSheet(sheet), (_) => InsertSheet(sheet));
}

final class _SharedColumns implements ColumnRepository {
  _SharedColumns(this._local, this._store);

  final ColumnRepository _local;
  final SharedStore _store;

  @override
  Stream<List<ColumnDef>> watchColumns(SheetId sheetId) =>
      _local.watchColumns(sheetId);

  @override
  Future<List<ColumnDef>> getColumns(SheetId sheetId) =>
      _local.getColumns(sheetId);

  @override
  Future<ColumnDef?> getColumn(ColumnId id) => _local.getColumn(id);

  @override
  Future<ColumnDef> addColumn(
    SheetId sheetId, {
    String name = '',
    ColumnType type = ColumnType.text,
  }) => _store._write(
    () => _local.addColumn(sheetId, name: name, type: type),
    InsertColumn.new,
  );

  @override
  Future<void> updateColumn(ColumnDef column) => _store._write(
    () => _local.updateColumn(column),
    (_) => UpdateColumn(column),
  );

  @override
  Future<void> reorderColumns(SheetId sheetId, List<ColumnId> orderedIds) =>
      _store._write(
        () => _local.reorderColumns(sheetId, orderedIds),
        (_) => ReorderColumns(sheetId, [...orderedIds]),
      );

  @override
  Future<void> deleteColumn(ColumnId id) =>
      _store._write(() => _local.deleteColumn(id), (_) => DeleteColumn(id));

  @override
  Future<void> insertColumn(
    ColumnDef column, {
    Map<RowId, CellValue> cells = const {},
    Map<RowId, CellStyle> styles = const {},
  }) => _store._write(
    () => _local.insertColumn(column, cells: cells, styles: styles),
    (_) => InsertColumn(column, cells: {...cells}, styles: {...styles}),
  );
}

final class _SharedRows implements RowRepository {
  _SharedRows(this._local, this._store);

  final RowRepository _local;
  final SharedStore _store;

  @override
  Stream<List<SheetRow>> watchRows(SheetId sheetId) =>
      _local.watchRows(sheetId);

  @override
  Future<List<SheetRow>> getRows(SheetId sheetId) => _local.getRows(sheetId);

  @override
  Future<List<RowId>> getRowIds(SheetId sheetId) => _local.getRowIds(sheetId);

  @override
  Future<SheetRow?> getRow(RowId id) => _local.getRow(id);

  @override
  Future<List<SheetRow>> getRowsById(Iterable<RowId> ids) =>
      _local.getRowsById(ids);

  @override
  Future<Map<RowId, CellValue>> getCellsOfColumn(ColumnId columnId) =>
      _local.getCellsOfColumn(columnId);

  @override
  Future<Map<RowId, CellStyle>> getCellStylesOfColumn(ColumnId columnId) =>
      _local.getCellStylesOfColumn(columnId);

  @override
  Future<SheetRow> addRow(SheetId sheetId) => _store._write(
    () => _local.addRow(sheetId),
    (row) => AddRows(sheetId, [row]),
  );

  @override
  Future<void> addRows(SheetId sheetId, List<SheetRow> rows) => _store._write(
    () => _local.addRows(sheetId, rows),
    (_) => AddRows(sheetId, [...rows]),
  );

  @override
  Future<void> setCell(RowId rowId, ColumnId columnId, CellValue? value) =>
      _store._write(
        () => _local.setCell(rowId, columnId, value),
        (_) => SetCell(rowId, columnId, value),
      );

  @override
  Future<void> setCellsOfColumn(
    ColumnId columnId,
    Map<RowId, CellValue?> values,
  ) => _store._write(
    () => _local.setCellsOfColumn(columnId, values),
    (_) => SetCellsOfColumn(columnId, {...values}),
  );

  @override
  Future<void> setCellStyle(RowId rowId, ColumnId columnId, CellStyle? style) =>
      _store._write(
        () => _local.setCellStyle(rowId, columnId, style),
        (_) => SetCellStyle(rowId, columnId, style),
      );

  @override
  Future<void> setRowHeight(RowId rowId, double? height) => _store._write(
    () => _local.setRowHeight(rowId, height),
    (_) => SetRowHeight(rowId, height),
  );

  @override
  Future<void> moveRowsTo(SheetId sheetId, Map<RowId, int> positions) =>
      _store._write(
        () => _local.moveRowsTo(sheetId, positions),
        (_) => MoveRowsTo(sheetId, {...positions}),
      );

  @override
  Future<void> deleteRow(RowId id) =>
      _store._write(() => _local.deleteRow(id), (_) => DeleteRows([id]));

  @override
  Future<void> deleteRows(Iterable<RowId> ids) {
    final listed = ids.toList();
    return _store._write(
      () => _local.deleteRows(listed),
      (_) => DeleteRows(listed),
    );
  }

  @override
  Future<void> insertRows(List<SheetRow> rows) => _store._write(
    () => _local.insertRows(rows),
    (_) => InsertRows([...rows]),
  );
}

final class _SharedViews implements ViewRepository {
  _SharedViews(this._local, this._store);

  final ViewRepository _local;
  final SharedStore _store;

  @override
  Stream<List<SavedView>> watchViews(SheetId sheetId) =>
      _local.watchViews(sheetId);

  @override
  Future<List<SavedView>> getViews(SheetId sheetId) => _local.getViews(sheetId);

  @override
  Future<SavedView?> getView(ViewId id) => _local.getView(id);

  @override
  Future<SavedView> createView(
    SheetId sheetId, {
    required String name,
    required ViewSpec spec,
  }) => _store._write(
    () => _local.createView(sheetId, name: name, spec: spec),
    InsertView.new,
  );

  @override
  Future<void> updateView(SavedView view) =>
      _store._write(() => _local.updateView(view), (_) => UpdateView(view));

  @override
  Future<void> setDefaultView(SheetId sheetId, ViewId? viewId) => _store._write(
    () => _local.setDefaultView(sheetId, viewId),
    (_) => SetDefaultView(sheetId, viewId),
  );

  @override
  Future<void> deleteView(ViewId id) =>
      _store._write(() => _local.deleteView(id), (_) => DeleteView(id));

  @override
  Future<void> insertView(SavedView view) =>
      _store._write(() => _local.insertView(view), (_) => InsertView(view));
}
