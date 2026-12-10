import 'dart:async';

import 'package:excellium_core/excellium_core.dart';

import 'row_reads.dart';

/// What writes changed in the rows of the sheets, so that a watched sheet only
/// reads that again. Recording more than what changed costs a read; recording
/// less leaves the watched rows out of date.
final class RowChanges {
  /// New, or whose values, styles or height may have changed.
  final Set<RowId> rowIds = {};

  /// Where rows may have been deleted, inserted or moved.
  final Set<SheetId> sheetIdsWithAnotherRowOrder = {};

  final Set<SheetId> sheetIdsWhereAnyRowMayHaveChanged = {};

  bool get isEmpty =>
      rowIds.isEmpty &&
      sheetIdsWithAnotherRowOrder.isEmpty &&
      sheetIdsWhereAnyRowMayHaveChanged.isEmpty;
}

/// Keeps the rows of each watched sheet, and after a write reads again only
/// what the write recorded in its [RowChanges].
///
/// This relies on the store being the only one to write in its database while
/// a sheet is watched, which the lock of the workbook ensures.
final class WatchedRows {
  WatchedRows(this._reads);

  final RowReads _reads;
  final Map<SheetId, _WatchedSheet> _watchedSheets = {};

  /// The reads of a watched sheet outlive the call that starts them: they run
  /// in the zone of the store, not in the zone of that call, which may be a
  /// transaction about to end.
  final Zone _zoneOfTheStore = Zone.current;

  bool _isClosed = false;

  Stream<List<SheetRow>> watch(SheetId sheetId) => Stream.multi((listener) {
    if (_isClosed) {
      listener.close();
      return;
    }
    final watched = _watchedSheets[sheetId] ??= _WatchedSheet(
      sheetId,
      _reads,
      _zoneOfTheStore,
    );
    watched.addListener(listener);
    listener.onCancel = () {
      watched.removeListener(listener);
      if (watched.hasListeners) return;
      watched.stop();
      if (identical(_watchedSheets[sheetId], watched)) {
        _watchedSheets.remove(sheetId);
      }
    };
  });

  /// Runs [write], which records what it changes in the rows; the watched
  /// sheets read it again once it is saved. A write run within another one is
  /// part of it, like a transaction: they are read again together, and not at
  /// all if the outer one fails.
  Future<T> written<T>(Future<T> Function(RowChanges changes) write) async {
    if (Zone.current[this] case final RowChanges changesOfTheOuterWrite) {
      return write(changesOfTheOuterWrite);
    }
    final changes = RowChanges();
    final result = await runZoned(
      () => write(changes),
      zoneValues: {this: changes},
    );
    if (!changes.isEmpty && !_isClosed) {
      // Before the write completes for its caller: from then on, no watched
      // sheet emits rows without what was written.
      for (final watched in _watchedSheets.values.toList()) {
        watched.readAgain(changes);
      }
    }
    return result;
  }

  void close() {
    _isClosed = true;
    for (final watched in _watchedSheets.values.toList()) {
      watched.stop(closingListeners: true);
    }
    _watchedSheets.clear();
  }
}

final class _WatchedSheet {
  _WatchedSheet(this._sheetId, this._reads, this._zoneOfTheStore);

  final SheetId _sheetId;
  final RowReads _reads;
  final Zone _zoneOfTheStore;

  final Set<MultiStreamController<List<SheetRow>>> _listeners = {};

  /// Unmodifiable, and replaced rather than changed: the listeners keep it.
  /// `null` until read once, and after a read that failed.
  List<SheetRow>? _rows;

  bool _everyRowIsToRead = true;
  bool _rowOrderIsToRead = false;
  Set<RowId> _rowIdsToRead = {};

  bool _isReading = false;
  bool _isStopped = false;

  /// It came during a read, and is given the rows once read, even unchanged:
  /// those kept until then may lack what was just written.
  bool _aListenerWaitsForRows = false;

  bool get hasListeners => _listeners.isNotEmpty;

  void addListener(MultiStreamController<List<SheetRow>> listener) {
    _listeners.add(listener);
    final rows = _rows;
    if (rows != null && !_isReading) {
      listener.add(rows);
    } else {
      _aListenerWaitsForRows = true;
    }
    _readWhatIsToRead();
  }

  void removeListener(MultiStreamController<List<SheetRow>> listener) =>
      _listeners.remove(listener);

  void stop({bool closingListeners = false}) {
    _isStopped = true;
    if (closingListeners) {
      for (final listener in _listeners.toList()) {
        listener.close();
      }
    }
    _listeners.clear();
  }

  void readAgain(RowChanges changes) {
    if (changes.sheetIdsWhereAnyRowMayHaveChanged.contains(_sheetId)) {
      _everyRowIsToRead = true;
    }
    if (changes.sheetIdsWithAnotherRowOrder.contains(_sheetId)) {
      _rowOrderIsToRead = true;
    }
    // A row identifier does not tell its sheet: the read does.
    if (!_everyRowIsToRead) _rowIdsToRead.addAll(changes.rowIds);
    _readWhatIsToRead();
  }

  bool get _hasSomethingToRead =>
      _everyRowIsToRead || _rowOrderIsToRead || _rowIdsToRead.isNotEmpty;

  void _readWhatIsToRead() {
    if (_isReading || _isStopped || !_hasSomethingToRead) return;
    _isReading = true;
    _zoneOfTheStore.run(() => unawaited(_readUntilNothingIsLeftToRead()));
  }

  /// Emits once, when nothing is left to read: rows emitted while a later
  /// write waits to be read would show the sheet without it.
  Future<void> _readUntilNothingIsLeftToRead() async {
    var hasRowsToEmit = false;
    try {
      while (_hasSomethingToRead && !_isStopped) {
        final rows = _rows;
        final rowOrderIsToRead = _rowOrderIsToRead;
        final rowIdsToRead = _rowIdsToRead;
        final everyRowIsToRead =
            _everyRowIsToRead ||
            rows == null ||
            // Reading that many rows one query after the other would take
            // longer than reading the sheet.
            rowIdsToRead.length * 2 > rows.length;
        final everyRowWasAsked = _everyRowIsToRead;
        _everyRowIsToRead = false;
        _rowOrderIsToRead = false;
        _rowIdsToRead = {};

        if (everyRowIsToRead) {
          final read = await _reads.everyRowOf(_sheetId);
          _rows = List.unmodifiable(read);
          hasRowsToEmit |=
              everyRowWasAsked ||
              rowOrderIsToRead ||
              rows == null ||
              read.any((row) => rowIdsToRead.contains(row.id));
          continue;
        }

        var next = rows;
        final rowIdsToReadInTheNewOrder = <RowId>{...rowIdsToRead};
        if (rowOrderIsToRead) {
          final knownRows = {for (final row in rows) row.id: row};
          next = [];
          for (final (:id, :position) in await _reads.rowOrderOf(_sheetId)) {
            final known = knownRows[id];
            if (known == null) {
              rowIdsToReadInTheNewOrder.add(id);
            } else {
              next.add(
                known.position == position
                    ? known
                    : known.copyWith(position: position),
              );
            }
          }
        }
        final read = rowIdsToReadInTheNewOrder.isEmpty
            ? const <SheetRow>[]
            : await _reads.rowsOfSheetAmong(
                _sheetId,
                rowIdsToReadInTheNewOrder,
              );
        // Rows of other sheets were asked for nothing: this one has not
        // changed, and its listeners are left alone.
        if (!rowOrderIsToRead && read.isEmpty) continue;
        _rows = List.unmodifiable(_withRowsReadAgain(next, read));
        hasRowsToEmit = true;
      }
    } catch (error, stackTrace) {
      // Everything is read again at the next change, or for the next listener.
      _rows = null;
      _everyRowIsToRead = true;
      _isReading = false;
      if (_isStopped) return;
      for (final listener in _listeners.toList()) {
        listener.addError(error, stackTrace);
      }
      return;
    }
    _isReading = false;
    hasRowsToEmit |= _aListenerWaitsForRows;
    _aListenerWaitsForRows = false;
    if (_isStopped || !hasRowsToEmit) return;
    final rows = _rows!;
    for (final listener in _listeners.toList()) {
      listener.add(rows);
    }
  }

  /// [rows] with each row of [readAgain] in place of the one it had, or at its
  /// position if it is new. Both are sorted by position.
  static List<SheetRow> _withRowsReadAgain(
    List<SheetRow> rows,
    List<SheetRow> readAgain,
  ) {
    if (readAgain.isEmpty) return rows;
    final next = List.of(rows);
    // Positions have no gap in a sheet, so a row is nearly always found at the
    // index of its position, without going through the others.
    final notFoundAtTheirPosition = <RowId, SheetRow>{};
    for (final row in readAgain) {
      final index = row.position;
      if (index >= 0 && index < next.length && next[index].id == row.id) {
        next[index] = row;
      } else {
        notFoundAtTheirPosition[row.id] = row;
      }
    }
    for (
      var index = 0;
      index < next.length && notFoundAtTheirPosition.isNotEmpty;
      index++
    ) {
      final again = notFoundAtTheirPosition.remove(next[index].id);
      if (again != null) next[index] = again;
    }
    if (notFoundAtTheirPosition.isEmpty) return next;
    final newRows = notFoundAtTheirPosition.values;
    final newRowsComeLast =
        next.isEmpty || newRows.first.position > next.last.position;
    next.addAll(newRows);
    if (!newRowsComeLast) {
      next.sort((one, other) => one.position.compareTo(other.position));
    }
    return next;
  }
}
