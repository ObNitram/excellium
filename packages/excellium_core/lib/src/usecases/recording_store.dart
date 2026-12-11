import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';

import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/row.dart';
import '../model/sheet.dart';
import '../model/style.dart';
import '../model/view.dart';
import '../ports/store.dart';

/// Undoes one write to the store, by writing back what it replaced.
///
/// [laterChangesKept] is true when an entry of the history is undone alone,
/// while the changes made after it stay: what the write targets may have been
/// deleted since, and a deletion must not leave the workbook without a sheet,
/// nor a sheet without a column.
typedef InverseWrite = Future<void> Function(
  ExcelliumStore store, {
  required bool laterChangesKept,
});

/// Where [RecordingStore] keeps the inverse of each write.
abstract interface class InverseWriteJournal {
  bool get isRecording;

  /// The inverses kept so far for the step being recorded; `null` before its
  /// first write.
  List<InverseWrite>? get keptInverses;

  void keep(InverseWrite inverse);
}

/// Writes to the store it wraps and, while the journal records, keeps the
/// inverse of each write: what it reads just before writing is what the
/// inverse writes back. A write that changes nothing keeps nothing.
///
/// The inverse of a change to a column or a view only writes back the fields
/// that change touched, so that undoing it alone leaves the later changes to
/// the other fields in place.
///
/// The inverses of a transaction that the store took back, because it failed
/// or because the store refused it ([ExcelliumStoreThatMayRefuse]), are not
/// kept: they would undo writes that never happened.
final class RecordingStore implements ExcelliumStoreThatMayRefuse {
  RecordingStore(this._inner, this._journal) {
    sheets = _RecordingSheets(_inner.sheets, this);
    columns = _RecordingColumns(_inner.columns, this);
    rows = _RecordingRows(_inner.rows, this);
    views = _RecordingViews(_inner.views, this);
  }

  final ExcelliumStore _inner;
  final InverseWriteJournal _journal;

  /// Marks the transactions of this store, across their awaits.
  final Object _transactionZoneKey = Object();

  /// A recorded write made outside a transaction, to a store that may refuse
  /// it, needs a transaction of its own: its inverse is kept only if the write
  /// is.
  bool get _writeNeedsItsOwnTransaction =>
      _journal.isRecording &&
      _inner is ExcelliumStoreThatMayRefuse &&
      Zone.current[_transactionZoneKey] == null;

  @override
  late final SheetRepository sheets;

  @override
  late final ColumnRepository columns;

  @override
  late final RowRepository rows;

  @override
  late final ViewRepository views;

  @override
  AssistantConversationRepository get assistantConversations =>
      _inner.assistantConversations;

  @override
  AssistantChoiceRepository get assistantChoice => _inner.assistantChoice;

  @override
  Future<T> transaction<T>(Future<T> Function() action) async =>
      (await transactionWithOutcome(action)).result;

  @override
  Future<TransactionOutcome<T>> transactionWithOutcome<T>(
    Future<T> Function() action,
  ) async {
    final keptBefore = _journal.keptInverses;
    final keptCountBefore = keptBefore?.length ?? 0;
    void forgetTheInversesKeptSince() {
      final kept = _journal.keptInverses;
      if (kept != null && (keptBefore == null || identical(kept, keptBefore))) {
        kept.removeRange(keptCountBefore, kept.length);
      }
    }

    final TransactionOutcome<T> outcome;
    try {
      outcome = await runZoned(
        () async => switch (_inner) {
          final ExcelliumStoreThatMayRefuse inner =>
            await inner.transactionWithOutcome(action),
          _ => (result: await _inner.transaction(action), written: true),
        },
        zoneValues: {_transactionZoneKey: true},
      );
    } catch (_) {
      forgetTheInversesKeptSince();
      rethrow;
    }
    if (!outcome.written) forgetTheInversesKeptSince();
    return outcome;
  }

  @override
  Future<void> close() => _inner.close();
}

/// [current] with the identifiers that [before] also holds put back in the
/// order of [before], in the places they occupy now; the others stay where
/// they are. Gives [before] back when nothing was added or removed since.
List<T> _reorderedLike<T>(List<T> current, List<T> before) {
  final common = current.toSet().intersection(before.toSet());
  final commonInOrderOfBefore = before.where(common.contains).iterator;
  return [
    for (final id in current)
      if (common.contains(id))
        (commonInOrderOfBefore..moveNext()).current
      else
        id,
  ];
}

bool _same(Object? one, Object? other) =>
    const DeepCollectionEquality().equals(one, other);

Future<bool> _sheetExists(ExcelliumStore store, SheetId id) async =>
    (await store.sheets.getSheets()).any((sheet) => sheet.id == id);

Future<bool> _rowAndColumnExist(
  ExcelliumStore store,
  RowId rowId,
  ColumnId columnId,
) async =>
    await store.rows.getRow(rowId) != null &&
    await store.columns.getColumn(columnId) != null;

/// The inverse of a creation. Undone alone, it spares the last sheet of the
/// workbook.
InverseWrite _deleteSheet(SheetId id) =>
    (store, {required laterChangesKept}) async {
      if (laterChangesKept) {
        final sheets = await store.sheets.getSheets();
        if (sheets.length <= 1 || !sheets.any((sheet) => sheet.id == id)) {
          return;
        }
      }
      await store.sheets.deleteSheet(id);
    };

/// The inverse of a creation. Undone alone, it spares the last column of a
/// sheet.
InverseWrite _deleteColumn(ColumnId id) =>
    (store, {required laterChangesKept}) async {
      if (laterChangesKept) {
        final column = await store.columns.getColumn(id);
        if (column == null ||
            (await store.columns.getColumns(column.sheetId)).length <= 1) {
          return;
        }
      }
      await store.columns.deleteColumn(id);
    };

InverseWrite _deleteRows(List<RowId> ids) =>
    (store, {required laterChangesKept}) => store.rows.deleteRows(ids);

InverseWrite _deleteView(ViewId id) =>
    (store, {required laterChangesKept}) => store.views.deleteView(id);

/// Puts back a deleted view, as the default view of its sheet if it was.
Future<void> _insertView(ExcelliumStore store, SavedView view) async {
  await store.views.insertView(view);
  if (view.isDefault) await store.views.setDefaultView(view.sheetId, view.id);
}

final class _RecordingSheets implements SheetRepository {
  _RecordingSheets(this._inner, this._store);

  final SheetRepository _inner;
  final RecordingStore _store;

  InverseWriteJournal get _journal => _store._journal;

  @override
  Stream<List<Sheet>> watchSheets() => _inner.watchSheets();

  @override
  Future<List<Sheet>> getSheets() => _inner.getSheets();

  @override
  Future<Sheet> createSheet({required String name}) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.sheets.createSheet(name: name));
    }
    final sheet = await _inner.createSheet(name: name);
    if (_journal.isRecording) _journal.keep(_deleteSheet(sheet.id));
    return sheet;
  }

  @override
  Future<void> renameSheet(SheetId id, String name) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.sheets.renameSheet(id, name));
    }
    if (!_journal.isRecording) return _inner.renameSheet(id, name);
    final before = (await _inner.getSheets())
        .where((sheet) => sheet.id == id)
        .firstOrNull;
    await _inner.renameSheet(id, name);
    if (before == null || before.name == name) return;
    _journal.keep(
      (store, {required laterChangesKept}) =>
          store.sheets.renameSheet(id, before.name),
    );
  }

  @override
  Future<void> reorderSheets(List<SheetId> orderedIds) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.sheets.reorderSheets(orderedIds));
    }
    if (!_journal.isRecording) return _inner.reorderSheets(orderedIds);
    final before = [for (final sheet in await _inner.getSheets()) sheet.id];
    await _inner.reorderSheets(orderedIds);
    if (const ListEquality<SheetId>().equals(before, orderedIds)) return;
    _journal.keep((store, {required laterChangesKept}) async {
      final current = [
        for (final sheet in await store.sheets.getSheets()) sheet.id,
      ];
      await store.sheets.reorderSheets(_reorderedLike(current, before));
    });
  }

  @override
  Future<void> deleteSheet(SheetId id) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.sheets.deleteSheet(id));
    }
    if (!_journal.isRecording) return _inner.deleteSheet(id);
    final sheet = (await _inner.getSheets())
        .where((sheet) => sheet.id == id)
        .firstOrNull;
    if (sheet == null) return _inner.deleteSheet(id);
    final columns = await _store._inner.columns.getColumns(id);
    final rows = await _store._inner.rows.getRows(id);
    final views = await _store._inner.views.getViews(id);
    await _inner.deleteSheet(id);
    _journal.keep((store, {required laterChangesKept}) async {
      if (laterChangesKept && await _sheetExists(store, id)) return;
      await store.sheets.insertSheet(sheet);
      for (final column in columns) {
        await store.columns.insertColumn(column);
      }
      await store.rows.insertRows(rows);
      for (final view in views) {
        await _insertView(store, view);
      }
    });
  }

  @override
  Future<void> insertSheet(Sheet sheet) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.sheets.insertSheet(sheet));
    }
    await _inner.insertSheet(sheet);
    if (_journal.isRecording) _journal.keep(_deleteSheet(sheet.id));
  }
}

final class _RecordingColumns implements ColumnRepository {
  _RecordingColumns(this._inner, this._store);

  final ColumnRepository _inner;
  final RecordingStore _store;

  InverseWriteJournal get _journal => _store._journal;

  @override
  Stream<List<ColumnDef>> watchColumns(SheetId sheetId) =>
      _inner.watchColumns(sheetId);

  @override
  Future<List<ColumnDef>> getColumns(SheetId sheetId) =>
      _inner.getColumns(sheetId);

  @override
  Future<ColumnDef?> getColumn(ColumnId id) => _inner.getColumn(id);

  @override
  Future<ColumnDef> addColumn(
    SheetId sheetId, {
    String name = '',
    ColumnType type = ColumnType.text,
  }) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.columns.addColumn(sheetId, name: name, type: type),
      );
    }
    final column = await _inner.addColumn(sheetId, name: name, type: type);
    if (_journal.isRecording) _journal.keep(_deleteColumn(column.id));
    return column;
  }

  @override
  Future<void> updateColumn(ColumnDef column) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.columns.updateColumn(column));
    }
    if (!_journal.isRecording) return _inner.updateColumn(column);
    final before = await _inner.getColumn(column.id);
    await _inner.updateColumn(column);
    if (before == null) return;
    final after = column.copyWith(position: before.position);
    if (after == before) return;
    _journal.keep((store, {required laterChangesKept}) async {
      final current = await store.columns.getColumn(column.id);
      if (current == null) return;
      final restored = _withChangeUndone(current, before: before, after: after);
      if (restored != current) await store.columns.updateColumn(restored);
    });
  }

  /// [current] with each field that went from [before] to [after] given back
  /// its value in [before].
  static ColumnDef _withChangeUndone(
    ColumnDef current, {
    required ColumnDef before,
    required ColumnDef after,
  }) {
    T restored<T>(T Function(ColumnDef column) field) =>
        _same(field(before), field(after)) ? field(current) : field(before);
    return ColumnDef(
      id: current.id,
      sheetId: current.sheetId,
      position: current.position,
      name: restored((column) => column.name),
      type: restored((column) => column.type),
      width: restored((column) => column.width),
      reference: restored((column) => column.reference),
      quantityUnit: restored((column) => column.quantityUnit),
      style: restored((column) => column.style),
      categories: _categoriesWithChangeUndone(
        current.categories,
        before: before.categories,
        after: after.categories,
      ),
      pillColors: restored((column) => column.pillColors),
      formula: restored((column) => column.formula),
      groupCalc: restored((column) => column.groupCalc),
      calcCells: restored((column) => column.calcCells),
      constraints: restored((column) => column.constraints),
    );
  }

  /// The categories of [before], in their order, then those defined since
  /// [after]: a category defined later than the change that is undone has
  /// cells that hold it, and must not go away with it. What happened since to
  /// a category that the change left alone stays: deleted, it is not back;
  /// renamed, it keeps its name.
  static List<Category> _categoriesWithChangeUndone(
    List<Category> current, {
    required List<Category> before,
    required List<Category> after,
  }) {
    if (_same(before, after)) return current;
    final idsBefore = {for (final category in before) category.id};
    final afterById = {for (final category in after) category.id: category};
    final currentById = {for (final category in current) category.id: category};
    return [
      for (final category in before)
        if (afterById[category.id] != category)
          category
        else
          ?currentById[category.id],
      for (final category in current)
        if (!idsBefore.contains(category.id) &&
            !afterById.containsKey(category.id))
          category,
    ];
  }

  @override
  Future<void> reorderColumns(
    SheetId sheetId,
    List<ColumnId> orderedIds,
  ) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.columns.reorderColumns(sheetId, orderedIds),
      );
    }
    if (!_journal.isRecording) {
      return _inner.reorderColumns(sheetId, orderedIds);
    }
    final before = [
      for (final column in await _inner.getColumns(sheetId)) column.id,
    ];
    await _inner.reorderColumns(sheetId, orderedIds);
    if (const ListEquality<ColumnId>().equals(before, orderedIds)) return;
    _journal.keep((store, {required laterChangesKept}) async {
      final current = [
        for (final column in await store.columns.getColumns(sheetId)) column.id,
      ];
      await store.columns.reorderColumns(
        sheetId,
        _reorderedLike(current, before),
      );
    });
  }

  @override
  Future<void> deleteColumn(ColumnId id) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.columns.deleteColumn(id));
    }
    if (!_journal.isRecording) return _inner.deleteColumn(id);
    final column = await _inner.getColumn(id);
    if (column == null) return _inner.deleteColumn(id);
    final cells = await _store._inner.rows.getCellsOfColumn(id);
    final styles = await _store._inner.rows.getCellStylesOfColumn(id);
    await _inner.deleteColumn(id);
    _journal.keep((store, {required laterChangesKept}) async {
      if (!laterChangesKept) {
        return store.columns.insertColumn(column, cells: cells, styles: styles);
      }
      if (await store.columns.getColumn(id) != null ||
          !await _sheetExists(store, column.sheetId)) {
        return;
      }
      final rowIds = (await store.rows.getRowIds(column.sheetId)).toSet();
      await store.columns.insertColumn(
        column,
        cells: {
          for (final MapEntry(:key, :value) in cells.entries)
            if (rowIds.contains(key)) key: value,
        },
        styles: {
          for (final MapEntry(:key, :value) in styles.entries)
            if (rowIds.contains(key)) key: value,
        },
      );
    });
  }

  @override
  Future<void> insertColumn(
    ColumnDef column, {
    Map<RowId, CellValue> cells = const {},
    Map<RowId, CellStyle> styles = const {},
  }) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.columns.insertColumn(column, cells: cells, styles: styles),
      );
    }
    await _inner.insertColumn(column, cells: cells, styles: styles);
    if (_journal.isRecording) _journal.keep(_deleteColumn(column.id));
  }
}

final class _RecordingRows implements RowRepository {
  _RecordingRows(this._inner, this._store);

  final RowRepository _inner;
  final RecordingStore _store;

  InverseWriteJournal get _journal => _store._journal;

  @override
  Stream<List<SheetRow>> watchRows(SheetId sheetId) =>
      _inner.watchRows(sheetId);

  @override
  Future<List<SheetRow>> getRows(SheetId sheetId) => _inner.getRows(sheetId);

  @override
  Future<List<RowId>> getRowIds(SheetId sheetId) => _inner.getRowIds(sheetId);

  @override
  Future<SheetRow?> getRow(RowId id) => _inner.getRow(id);

  @override
  Future<List<SheetRow>> getRowsById(Iterable<RowId> ids) =>
      _inner.getRowsById(ids);

  @override
  Future<Map<RowId, CellValue>> getCellsOfColumn(ColumnId columnId) =>
      _inner.getCellsOfColumn(columnId);

  @override
  Future<Map<RowId, CellStyle>> getCellStylesOfColumn(ColumnId columnId) =>
      _inner.getCellStylesOfColumn(columnId);

  @override
  Future<SheetRow> addRow(SheetId sheetId) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.rows.addRow(sheetId));
    }
    final row = await _inner.addRow(sheetId);
    if (_journal.isRecording) _journal.keep(_deleteRows([row.id]));
    return row;
  }

  @override
  Future<void> addRows(SheetId sheetId, List<SheetRow> rows) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.rows.addRows(sheetId, rows));
    }
    await _inner.addRows(sheetId, rows);
    if (_journal.isRecording && rows.isNotEmpty) {
      _journal.keep(_deleteRows([for (final row in rows) row.id]));
    }
  }

  @override
  Future<void> setCell(RowId rowId, ColumnId columnId, CellValue? value) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.rows.setCell(rowId, columnId, value),
      );
    }
    if (!_journal.isRecording) return _inner.setCell(rowId, columnId, value);
    final row = await _inner.getRow(rowId);
    await _inner.setCell(rowId, columnId, value);
    if (row == null) return;
    final before = row[columnId];
    if (before == value) return;
    _journal.keep((store, {required laterChangesKept}) async {
      if (laterChangesKept &&
          !await _rowAndColumnExist(store, rowId, columnId)) {
        return;
      }
      await store.rows.setCell(rowId, columnId, before);
    });
  }

  @override
  Future<void> setCellsOfColumn(
    ColumnId columnId,
    Map<RowId, CellValue?> values,
  ) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.rows.setCellsOfColumn(columnId, values),
      );
    }
    if (!_journal.isRecording) {
      return _inner.setCellsOfColumn(columnId, values);
    }
    final stored = await _inner.getCellsOfColumn(columnId);
    await _inner.setCellsOfColumn(columnId, values);
    final before = {
      for (final MapEntry(key: rowId, :value) in values.entries)
        if (stored[rowId] != value) rowId: stored[rowId],
    };
    if (before.isEmpty) return;
    _journal.keep((store, {required laterChangesKept}) async {
      if (!laterChangesKept) {
        return store.rows.setCellsOfColumn(columnId, before);
      }
      final column = await store.columns.getColumn(columnId);
      if (column == null) return;
      final rowIds = (await store.rows.getRowIds(column.sheetId)).toSet();
      await store.rows.setCellsOfColumn(columnId, {
        for (final MapEntry(key: rowId, :value) in before.entries)
          if (rowIds.contains(rowId)) rowId: value,
      });
    });
  }

  @override
  Future<void> setCellStyle(
    RowId rowId,
    ColumnId columnId,
    CellStyle? style,
  ) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.rows.setCellStyle(rowId, columnId, style),
      );
    }
    if (!_journal.isRecording) {
      return _inner.setCellStyle(rowId, columnId, style);
    }
    final row = await _inner.getRow(rowId);
    await _inner.setCellStyle(rowId, columnId, style);
    if (row == null) return;
    final before = row.styles[columnId];
    if (before == (style == null || style.isEmpty ? null : style)) return;
    _journal.keep((store, {required laterChangesKept}) async {
      if (laterChangesKept &&
          !await _rowAndColumnExist(store, rowId, columnId)) {
        return;
      }
      await store.rows.setCellStyle(rowId, columnId, before);
    });
  }

  @override
  Future<void> setRowHeight(RowId rowId, double? height) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.rows.setRowHeight(rowId, height));
    }
    if (!_journal.isRecording) return _inner.setRowHeight(rowId, height);
    final row = await _inner.getRow(rowId);
    await _inner.setRowHeight(rowId, height);
    if (row == null || row.height == height) return;
    _journal.keep(
      (store, {required laterChangesKept}) =>
          store.rows.setRowHeight(rowId, row.height),
    );
  }

  /// Moving the rows back to the positions they left puts the others back in
  /// theirs: those keep their order either way. Only the moved rows are read,
  /// not the order of the whole sheet.
  @override
  Future<void> moveRowsTo(SheetId sheetId, Map<RowId, int> positions) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.rows.moveRowsTo(sheetId, positions),
      );
    }
    if (!_journal.isRecording) return _inner.moveRowsTo(sheetId, positions);
    final previousPositions = {
      for (final row in await _inner.getRowsById(positions.keys))
        if (row.sheetId == sheetId) row.id: row.position,
    };
    await _inner.moveRowsTo(sheetId, positions);
    if (previousPositions.keys.every(
      (id) => previousPositions[id] == positions[id],
    )) {
      return;
    }
    _journal.keep((store, {required laterChangesKept}) async {
      if (!laterChangesKept) {
        return store.rows.moveRowsTo(sheetId, previousPositions);
      }
      // Rows deleted since may leave a position past the end: as when a
      // deletion is undone, the row then goes last.
      final rowIds = await store.rows.getRowIds(sheetId);
      final stillInTheSheet = rowIds.toSet();
      final movedBack = previousPositions.keys
          .where(stillInTheSheet.contains)
          .sortedBy<num>((id) => previousPositions[id]!);
      await store.rows.moveRowsTo(sheetId, {
        for (final (index, id) in movedBack.indexed)
          id: min(
            previousPositions[id]!,
            rowIds.length - movedBack.length + index,
          ),
      });
    });
  }

  @override
  Future<void> deleteRow(RowId id) => deleteRows([id]);

  @override
  Future<void> deleteRows(Iterable<RowId> ids) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.rows.deleteRows(ids));
    }
    if (!_journal.isRecording) return _inner.deleteRows(ids);
    final deleted = await _rowsOf(ids);
    await _inner.deleteRows(ids);
    if (deleted.isEmpty) return;
    _journal.keep((store, {required laterChangesKept}) async {
      if (!laterChangesKept) return store.rows.insertRows(deleted);
      final kept = <SheetRow>[];
      final columnIdsBySheet = <SheetId, Set<ColumnId>?>{};
      for (final row in deleted) {
        if (await store.rows.getRow(row.id) != null) continue;
        final columnIds = columnIdsBySheet.containsKey(row.sheetId)
            ? columnIdsBySheet[row.sheetId]
            : columnIdsBySheet[row.sheetId] =
                  await _sheetExists(store, row.sheetId)
                  ? {
                      for (final column in await store.columns.getColumns(
                        row.sheetId,
                      ))
                        column.id,
                    }
                  : null;
        if (columnIds == null) continue;
        kept.add(
          row.copyWith(
            cells: {
              for (final MapEntry(:key, :value) in row.cells.entries)
                if (columnIds.contains(key)) key: value,
            },
            styles: {
              for (final MapEntry(:key, :value) in row.styles.entries)
                if (columnIds.contains(key)) key: value,
            },
          ),
        );
      }
      await store.rows.insertRows(kept);
    });
  }

  /// The rows of [ids] that exist, by sheet and by increasing position, as
  /// [insertRows] puts them back.
  Future<List<SheetRow>> _rowsOf(Iterable<RowId> ids) async =>
      (await _inner.getRowsById(ids)).toList()..sort(
        (one, other) => one.sheetId == other.sheetId
            ? one.position.compareTo(other.position)
            : one.sheetId.value.compareTo(other.sheetId.value),
      );

  @override
  Future<void> insertRows(List<SheetRow> rows) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.rows.insertRows(rows));
    }
    await _inner.insertRows(rows);
    if (_journal.isRecording && rows.isNotEmpty) {
      _journal.keep(_deleteRows([for (final row in rows) row.id]));
    }
  }
}

final class _RecordingViews implements ViewRepository {
  _RecordingViews(this._inner, this._store);

  final ViewRepository _inner;
  final RecordingStore _store;

  InverseWriteJournal get _journal => _store._journal;

  @override
  Stream<List<SavedView>> watchViews(SheetId sheetId) =>
      _inner.watchViews(sheetId);

  @override
  Future<List<SavedView>> getViews(SheetId sheetId) => _inner.getViews(sheetId);

  @override
  Future<SavedView?> getView(ViewId id) => _inner.getView(id);

  @override
  Future<SavedView> createView(
    SheetId sheetId, {
    required String name,
    required ViewSpec spec,
  }) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.views.createView(sheetId, name: name, spec: spec),
      );
    }
    final view = await _inner.createView(sheetId, name: name, spec: spec);
    if (_journal.isRecording) _journal.keep(_deleteView(view.id));
    return view;
  }

  @override
  Future<void> updateView(SavedView view) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.views.updateView(view));
    }
    if (!_journal.isRecording) return _inner.updateView(view);
    final before = await _inner.getView(view.id);
    await _inner.updateView(view);
    if (before == null) return;
    final nameChanged = before.name != view.name;
    final specChanged = before.spec != view.spec;
    if (!nameChanged && !specChanged) return;
    _journal.keep((store, {required laterChangesKept}) async {
      final current = await store.views.getView(view.id);
      if (current == null) return;
      await store.views.updateView(
        current.copyWith(
          name: nameChanged ? before.name : null,
          spec: specChanged ? before.spec : null,
        ),
      );
    });
  }

  @override
  Future<void> setDefaultView(SheetId sheetId, ViewId? viewId) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(
        () => _store.views.setDefaultView(sheetId, viewId),
      );
    }
    if (!_journal.isRecording) return _inner.setDefaultView(sheetId, viewId);
    final before = (await _inner.getViews(sheetId))
        .where((view) => view.isDefault)
        .firstOrNull
        ?.id;
    await _inner.setDefaultView(sheetId, viewId);
    if (before == viewId) return;
    _journal.keep((store, {required laterChangesKept}) async {
      if (laterChangesKept &&
          before != null &&
          await store.views.getView(before) == null) {
        return;
      }
      await store.views.setDefaultView(sheetId, before);
    });
  }

  @override
  Future<void> deleteView(ViewId id) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.views.deleteView(id));
    }
    if (!_journal.isRecording) return _inner.deleteView(id);
    final view = await _inner.getView(id);
    await _inner.deleteView(id);
    if (view == null) return;
    _journal.keep((store, {required laterChangesKept}) async {
      if (laterChangesKept &&
          (await store.views.getView(id) != null ||
              !await _sheetExists(store, view.sheetId))) {
        return;
      }
      await _insertView(store, view);
    });
  }

  @override
  Future<void> insertView(SavedView view) async {
    if (_store._writeNeedsItsOwnTransaction) {
      return _store.transaction(() => _store.views.insertView(view));
    }
    await _inner.insertView(view);
    if (_journal.isRecording) _journal.keep(_deleteView(view.id));
  }
}
