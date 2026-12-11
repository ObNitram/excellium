import 'dart:async';

import 'package:collection/collection.dart';

import '../model/assistant_choice.dart';
import '../model/assistant_conversation.dart';
import '../model/cell_value.dart';
import '../model/column.dart';
import '../model/ids.dart';
import '../model/row.dart';
import '../model/sheet.dart';
import '../model/style.dart';
import '../model/view.dart';
import '../ports/store.dart';

/// Without persistence. Also proves that the core and the interface do not
/// depend on any particular storage engine.
final class InMemoryStore implements ExcelliumStore {
  InMemoryStore() {
    sheets = _Sheets(this);
    columns = _Columns(this);
    rows = _Rows(this);
    views = _Views(this);
    assistantConversations = _AssistantConversations(this);
    assistantChoice = _AssistantChoice();
  }

  @override
  late final SheetRepository sheets;

  @override
  late final ColumnRepository columns;

  @override
  late final RowRepository rows;

  @override
  late final ViewRepository views;

  @override
  late final AssistantConversationRepository assistantConversations;

  @override
  late final AssistantChoiceRepository assistantChoice;

  /// Not in the [_Tables] of a transaction, so that undoing leaves the
  /// conversations alone.
  final Map<AssistantConversationId, SavedAssistantConversation>
  _assistantConversations = {};

  final Map<ViewId, SavedView> _views = {};
  final Map<SheetId, Sheet> _sheets = {};
  final Map<ColumnId, ColumnDef> _columns = {};
  final Map<RowId, SheetRow> _rows = {};

  final StreamController<void> _changes = StreamController.broadcast();
  bool _inTransaction = false;
  bool _dirty = false;

  void _notify() {
    if (_inTransaction) {
      _dirty = true;
    } else if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  /// Emits the current state on subscription, then again on every change.
  Stream<T> _watch<T>(T Function() read) => Stream<T>.multi((controller) {
    controller.add(read());
    final subscription = _changes.stream.listen(
      (_) => controller.add(read()),
      onDone: controller.close,
    );
    controller.onCancel = subscription.cancel;
  });

  /// Models are immutable, so copying the tables is enough.
  _Tables _copy() =>
      _Tables(Map.of(_sheets), Map.of(_columns), Map.of(_rows), Map.of(_views));

  void _put(_Tables tables) {
    _sheets
      ..clear()
      ..addAll(tables.sheets);
    _columns
      ..clear()
      ..addAll(tables.columns);
    _rows
      ..clear()
      ..addAll(tables.rows);
    _views
      ..clear()
      ..addAll(tables.views);
  }

  /// End of the last started or pending transaction, if any.
  Future<void>? _lastTransaction;

  @override
  Future<T> transaction<T>(Future<T> Function() action) {
    // A transaction opened within another one is part of it. The zone tells so:
    // it follows the action across its awaits, unlike a counter, which an
    // unrelated action started in the meantime would also see.
    if (Zone.current[this] != null) return action();

    final previous = _lastTransaction;
    final done = Completer<void>();
    _lastTransaction = done.future;
    Future<T> run() async {
      try {
        return await runZoned(
          () => _isolated(action),
          zoneValues: {this: true},
        );
      } finally {
        if (identical(_lastTransaction, done.future)) _lastTransaction = null;
        done.complete();
      }
    }

    return previous == null ? run() : previous.then((_) => run());
  }

  Future<T> _isolated<T>(Future<T> Function() action) async {
    final before = _copy();
    _inTransaction = true;
    try {
      return await action();
    } catch (_) {
      _put(before);
      _dirty = false;
      rethrow;
    } finally {
      _inTransaction = false;
      if (_dirty) {
        _dirty = false;
        _notify();
      }
    }
  }

  @override
  Future<void> close() => _changes.close();

  List<Sheet> _sortedSheets() =>
      _sheets.values.sortedBy<num>((sheet) => sheet.position);

  List<ColumnDef> _sortedColumns(SheetId sheetId) => _columns.values
      .where((column) => column.sheetId == sheetId)
      .sortedBy<num>((column) => column.position);

  List<SheetRow> _sortedRows(SheetId sheetId) => _rows.values
      .where((row) => row.sheetId == sheetId)
      .sortedBy<num>((row) => row.position);

  List<SavedView> _sortedViews(SheetId sheetId) => _views.values
      .where((view) => view.sheetId == sheetId)
      .sortedBy<num>((view) => view.position);

  /// [ordered] with [item] inserted at [position], or last past the end.
  static List<T> _withInserted<T>(List<T> ordered, T item, int position) =>
      [...ordered]..insert(position.clamp(0, ordered.length), item);
}

final class _Sheets implements SheetRepository {
  _Sheets(this._store);

  final InMemoryStore _store;

  @override
  Stream<List<Sheet>> watchSheets() => _store._watch(_store._sortedSheets);

  @override
  Future<List<Sheet>> getSheets() async => _store._sortedSheets();

  @override
  Future<Sheet> createSheet({required String name}) async {
    final sheet = Sheet(
      id: SheetId(newId()),
      name: name,
      position: _store._sheets.length,
    );
    _store._sheets[sheet.id] = sheet;
    _store._notify();
    return sheet;
  }

  @override
  Future<void> renameSheet(SheetId id, String name) async {
    final sheet = _store._sheets[id];
    if (sheet == null) return;
    _store._sheets[id] = sheet.copyWith(name: name);
    _store._notify();
  }

  @override
  Future<void> reorderSheets(List<SheetId> orderedIds) async {
    for (final (index, id) in orderedIds.indexed) {
      final sheet = _store._sheets[id];
      if (sheet != null) _store._sheets[id] = sheet.copyWith(position: index);
    }
    _store._notify();
  }

  @override
  Future<void> deleteSheet(SheetId id) async {
    if (_store._sheets.remove(id) == null) return;
    _store._columns.removeWhere((_, column) => column.sheetId == id);
    _store._rows.removeWhere((_, row) => row.sheetId == id);
    _store._views.removeWhere((_, view) => view.sheetId == id);
    for (final (index, sheet) in _store._sortedSheets().indexed) {
      _store._sheets[sheet.id] = sheet.copyWith(position: index);
    }
    _store._notify();
  }

  @override
  Future<void> insertSheet(Sheet sheet) async {
    final ordered = InMemoryStore._withInserted(
      _store._sortedSheets(),
      sheet,
      sheet.position,
    );
    for (final (index, each) in ordered.indexed) {
      _store._sheets[each.id] = each.copyWith(position: index);
    }
    _store._notify();
  }
}

final class _Columns implements ColumnRepository {
  _Columns(this._store);

  final InMemoryStore _store;

  @override
  Stream<List<ColumnDef>> watchColumns(SheetId sheetId) =>
      _store._watch(() => _store._sortedColumns(sheetId));

  @override
  Future<List<ColumnDef>> getColumns(SheetId sheetId) async =>
      _store._sortedColumns(sheetId);

  @override
  Future<ColumnDef?> getColumn(ColumnId id) async => _store._columns[id];

  @override
  Future<ColumnDef> addColumn(
    SheetId sheetId, {
    String name = '',
    ColumnType type = ColumnType.text,
  }) async {
    final column = ColumnDef(
      id: ColumnId(newId()),
      sheetId: sheetId,
      position: _store._sortedColumns(sheetId).length,
      name: name,
      type: type,
      reference: type == ColumnType.reference ? const ReferenceConfig() : null,
    );
    _store._columns[column.id] = column;
    _store._notify();
    return column;
  }

  @override
  Future<void> updateColumn(ColumnDef column) async {
    final current = _store._columns[column.id];
    if (current == null) return;
    _store._columns[column.id] = column.copyWith(position: current.position);
    _store._notify();
  }

  @override
  Future<void> reorderColumns(
    SheetId sheetId,
    List<ColumnId> orderedIds,
  ) async {
    for (final (index, id) in orderedIds.indexed) {
      final column = _store._columns[id];
      if (column != null && column.sheetId == sheetId) {
        _store._columns[id] = column.copyWith(position: index);
      }
    }
    _store._notify();
  }

  @override
  Future<void> deleteColumn(ColumnId id) async {
    final column = _store._columns.remove(id);
    if (column == null) return;
    for (final row in _store._sortedRows(column.sheetId)) {
      if (row[id] != null || row.styles[id] != null) {
        _store._rows[row.id] = row.withCell(id, null).withStyle(id, null);
      }
    }
    for (final (index, other)
        in _store._sortedColumns(column.sheetId).indexed) {
      _store._columns[other.id] = other.copyWith(position: index);
    }
    _store._notify();
  }

  @override
  Future<void> insertColumn(
    ColumnDef column, {
    Map<RowId, CellValue> cells = const {},
    Map<RowId, CellStyle> styles = const {},
  }) async {
    final ordered = InMemoryStore._withInserted(
      _store._sortedColumns(column.sheetId),
      column,
      column.position,
    );
    for (final (index, each) in ordered.indexed) {
      _store._columns[each.id] = each.copyWith(position: index);
    }
    for (final MapEntry(key: rowId, :value) in cells.entries) {
      final row = _store._rows[rowId];
      if (row != null) _store._rows[rowId] = row.withCell(column.id, value);
    }
    for (final MapEntry(key: rowId, value: style) in styles.entries) {
      final row = _store._rows[rowId];
      if (row != null) _store._rows[rowId] = row.withStyle(column.id, style);
    }
    _store._notify();
  }
}

final class _Rows implements RowRepository {
  _Rows(this._store);

  final InMemoryStore _store;

  @override
  Stream<List<SheetRow>> watchRows(SheetId sheetId) =>
      _store._watch(() => _store._sortedRows(sheetId));

  @override
  Future<List<SheetRow>> getRows(SheetId sheetId) async =>
      _store._sortedRows(sheetId);

  @override
  Future<List<RowId>> getRowIds(SheetId sheetId) async => [
    for (final row in _store._sortedRows(sheetId)) row.id,
  ];

  @override
  Future<SheetRow?> getRow(RowId id) async => _store._rows[id];

  @override
  Future<List<SheetRow>> getRowsById(Iterable<RowId> ids) async => [
    for (final id in ids.toSet()) ?_store._rows[id],
  ];

  @override
  Future<Map<RowId, CellValue>> getCellsOfColumn(ColumnId columnId) async => {
    for (final row in _store._rows.values) row.id: ?row[columnId],
  };

  @override
  Future<Map<RowId, CellStyle>> getCellStylesOfColumn(
    ColumnId columnId,
  ) async => {
    for (final row in _store._rows.values) row.id: ?row.styles[columnId],
  };

  @override
  Future<SheetRow> addRow(SheetId sheetId) async {
    final row = SheetRow(
      id: RowId(newId()),
      sheetId: sheetId,
      position: _store._sortedRows(sheetId).length,
    );
    _store._rows[row.id] = row;
    _store._notify();
    return row;
  }

  @override
  Future<void> addRows(SheetId sheetId, List<SheetRow> rows) async {
    final first = _store._sortedRows(sheetId).length;
    for (final (index, row) in rows.indexed) {
      _store._rows[row.id] = SheetRow(
        id: row.id,
        sheetId: sheetId,
        position: first + index,
        height: row.height,
        cells: row.cells,
        styles: {
          for (final MapEntry(key: columnId, value: style)
              in row.styles.entries)
            if (!style.isEmpty) columnId: style,
        },
      );
    }
    _store._notify();
  }

  @override
  Future<void> setCell(RowId rowId, ColumnId columnId, CellValue? value) async {
    final row = _store._rows[rowId];
    if (row == null) return;
    _store._rows[rowId] = row.withCell(columnId, value);
    _store._notify();
  }

  @override
  Future<void> setCellsOfColumn(
    ColumnId columnId,
    Map<RowId, CellValue?> values,
  ) async {
    for (final MapEntry(key: rowId, :value) in values.entries) {
      final row = _store._rows[rowId];
      if (row != null) _store._rows[rowId] = row.withCell(columnId, value);
    }
    _store._notify();
  }

  @override
  Future<void> setCellStyle(
    RowId rowId,
    ColumnId columnId,
    CellStyle? style,
  ) async {
    final row = _store._rows[rowId];
    if (row == null) return;
    _store._rows[rowId] = row.withStyle(columnId, style);
    _store._notify();
  }

  @override
  Future<void> setRowHeight(RowId rowId, double? height) async {
    final row = _store._rows[rowId];
    if (row == null) return;
    _store._rows[rowId] = row.copyWith(
      height: height,
      clearHeight: height == null,
    );
    _store._notify();
  }

  @override
  Future<void> moveRowsTo(SheetId sheetId, Map<RowId, int> positions) async {
    final rows = _store._sortedRows(sheetId);
    final movedByPosition = {for (final row in rows) ?positions[row.id]: row};
    final othersInOrder = rows
        .where((row) => !positions.containsKey(row.id))
        .iterator;
    for (var position = 0; position < rows.length; position++) {
      final row =
          movedByPosition[position] ?? (othersInOrder..moveNext()).current;
      _store._rows[row.id] = row.copyWith(position: position);
    }
    _store._notify();
  }

  @override
  Future<void> deleteRow(RowId id) => deleteRows([id]);

  @override
  Future<void> deleteRows(Iterable<RowId> ids) async {
    final sheetIdsToRenumber = <SheetId>{};
    for (final id in ids) {
      final row = _store._rows.remove(id);
      if (row != null) sheetIdsToRenumber.add(row.sheetId);
    }
    if (sheetIdsToRenumber.isEmpty) return;
    for (final sheetId in sheetIdsToRenumber) {
      for (final (index, other) in _store._sortedRows(sheetId).indexed) {
        _store._rows[other.id] = other.copyWith(position: index);
      }
    }
    _store._notify();
  }

  @override
  Future<void> insertRows(List<SheetRow> rows) async {
    for (final row in rows) {
      final ordered = InMemoryStore._withInserted(
        _store._sortedRows(row.sheetId),
        row.copyWith(
          styles: {
            for (final MapEntry(key: columnId, value: style)
                in row.styles.entries)
              if (!style.isEmpty) columnId: style,
          },
        ),
        row.position,
      );
      for (final (index, each) in ordered.indexed) {
        _store._rows[each.id] = each.copyWith(position: index);
      }
    }
    _store._notify();
  }
}

final class _Views implements ViewRepository {
  _Views(this._store);

  final InMemoryStore _store;

  @override
  Stream<List<SavedView>> watchViews(SheetId sheetId) =>
      _store._watch(() => _store._sortedViews(sheetId));

  @override
  Future<List<SavedView>> getViews(SheetId sheetId) async =>
      _store._sortedViews(sheetId);

  @override
  Future<SavedView?> getView(ViewId id) async => _store._views[id];

  @override
  Future<SavedView> createView(
    SheetId sheetId, {
    required String name,
    required ViewSpec spec,
  }) async {
    final view = SavedView(
      id: ViewId(newId()),
      sheetId: sheetId,
      name: name,
      position: _store._sortedViews(sheetId).length,
      spec: spec,
    );
    _store._views[view.id] = view;
    _store._notify();
    return view;
  }

  @override
  Future<void> updateView(SavedView view) async {
    final current = _store._views[view.id];
    if (current == null) return;
    _store._views[view.id] = current.copyWith(name: view.name, spec: view.spec);
    _store._notify();
  }

  @override
  Future<void> setDefaultView(SheetId sheetId, ViewId? viewId) async {
    for (final view in _store._sortedViews(sheetId)) {
      _store._views[view.id] = view.copyWith(isDefault: view.id == viewId);
    }
    _store._notify();
  }

  @override
  Future<void> deleteView(ViewId id) async {
    final view = _store._views.remove(id);
    if (view == null) return;
    for (final (index, other) in _store._sortedViews(view.sheetId).indexed) {
      _store._views[other.id] = other.copyWith(position: index);
    }
    _store._notify();
  }

  @override
  Future<void> insertView(SavedView view) async {
    final ordered = InMemoryStore._withInserted(
      _store._sortedViews(view.sheetId),
      view.copyWith(isDefault: false),
      view.position,
    );
    for (final (index, each) in ordered.indexed) {
      _store._views[each.id] = each.copyWith(position: index);
    }
    _store._notify();
  }
}

final class _AssistantConversations implements AssistantConversationRepository {
  _AssistantConversations(this._store);

  final InMemoryStore _store;

  List<AssistantConversationSummary> _summaries() => [
    for (final conversation in _store._assistantConversations.values)
      conversation.summary,
  ]..sort((one, other) => other.lastMessageAt.compareTo(one.lastMessageAt));

  @override
  Stream<List<AssistantConversationSummary>> watchConversations() =>
      _store._watch(_summaries);

  @override
  Future<List<AssistantConversationSummary>> getConversations() async =>
      _summaries();

  @override
  Future<SavedAssistantConversation?> getConversation(
    AssistantConversationId id,
  ) async => _store._assistantConversations[id];

  @override
  Future<void> saveConversation(SavedAssistantConversation conversation) async {
    _store._assistantConversations[conversation.summary.id] = conversation;
    _store._notify();
  }

  @override
  Future<void> deleteConversation(AssistantConversationId id) async {
    if (_store._assistantConversations.remove(id) != null) _store._notify();
  }
}

/// Not in the [_Tables] of a transaction, like the conversations.
final class _AssistantChoice implements AssistantChoiceRepository {
  AssistantChoice? _choice;

  @override
  Future<AssistantChoice?> getChoice() async => _choice;

  @override
  Future<void> saveChoice(AssistantChoice choice) async => _choice = choice;
}

final class _Tables {
  _Tables(this.sheets, this.columns, this.rows, this.views);

  final Map<SheetId, Sheet> sheets;
  final Map<ColumnId, ColumnDef> columns;
  final Map<RowId, SheetRow> rows;
  final Map<ViewId, SavedView> views;
}
