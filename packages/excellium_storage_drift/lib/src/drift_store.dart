import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:excellium_core/excellium_core.dart';

import 'cell_codec.dart';
import 'database.dart';
import 'row_reads.dart';
import 'sheet_tables.dart';
import 'watched_rows.dart';

final class DriftStore implements ExcelliumStore {
  /// [executor] is a file on the device in production, an in-memory database in
  /// tests.
  DriftStore(QueryExecutor executor) : _db = ExcelliumDatabase(executor) {
    final tables = SheetTables(_db);
    final rowReads = RowReads(_db, tables);
    _watchedRows = WatchedRows(rowReads);
    sheets = _Sheets(_db, tables, _watchedRows);
    columns = _Columns(_db, tables, _watchedRows);
    rows = _Rows(_db, tables, rowReads, _watchedRows);
    views = _Views(_db);
    assistantConversations = _AssistantConversations(_db);
    assistantChoice = _AssistantChoice(_db);
  }

  final ExcelliumDatabase _db;
  late final WatchedRows _watchedRows;

  /// Opens the database now rather than at the first query, so that an opening
  /// error surfaces here. Throws a [StoreFromNewerVersionException], wherever
  /// the database runs, if a newer version of the application opened it last.
  Future<void> open() async {
    try {
      await _db.doWhenOpened((_) {});
    } catch (_) {
      if (_db.storedSchemaVersionNewerThanThisOne case final storedVersion?) {
        throw StoreFromNewerVersionException(
          storedVersion: storedVersion,
          supportedVersion: _db.schemaVersion,
        );
      }
      rethrow;
    }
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

  @override
  Future<T> transaction<T>(Future<T> Function() action) =>
      _watchedRows.written((_) => _db.transaction(action));

  @override
  Future<void> close() {
    _watchedRows.close();
    return _db.close();
  }
}

final class _Sheets implements SheetRepository {
  _Sheets(this._db, this._tables, this._watchedRows);

  final ExcelliumDatabase _db;
  final SheetTables _tables;
  final WatchedRows _watchedRows;

  SimpleSelectStatement<$SheetRecordsTable, SheetRecord> get _ordered =>
      _db.select(_db.sheetRecords)
        ..orderBy([(t) => OrderingTerm.asc(t.position)]);

  static Sheet _toSheet(SheetRecord record) => Sheet(
    id: SheetId(record.id),
    name: record.name,
    position: record.position,
  );

  @override
  Stream<List<Sheet>> watchSheets() =>
      _ordered.watch().map((records) => records.map(_toSheet).toList());

  @override
  Future<List<Sheet>> getSheets() async =>
      (await _ordered.get()).map(_toSheet).toList();

  @override
  Future<Sheet> createSheet({required String name}) {
    return _db.transaction(() async {
      final count = await _db.sheetRecords.count().getSingle();
      final sheet = Sheet(id: SheetId(newId()), name: name, position: count);
      await _db
          .into(_db.sheetRecords)
          .insert(
            SheetRecordsCompanion.insert(
              id: sheet.id.value,
              name: sheet.name,
              position: sheet.position,
            ),
          );
      await _tables.createTableOf(sheet.id);
      return sheet;
    });
  }

  @override
  Future<void> renameSheet(SheetId id, String name) =>
      (_db.update(_db.sheetRecords)..where((t) => t.id.equals(id.value))).write(
        SheetRecordsCompanion(name: Value(name)),
      );

  @override
  Future<void> reorderSheets(List<SheetId> orderedIds) {
    return _db.transaction(() async {
      for (final (index, id) in orderedIds.indexed) {
        await (_db.update(_db.sheetRecords)
              ..where((t) => t.id.equals(id.value)))
            .write(SheetRecordsCompanion(position: Value(index)));
      }
    });
  }

  @override
  Future<void> deleteSheet(SheetId id) {
    return _watchedRows.written((changes) {
      changes.sheetIdsWhereAnyRowMayHaveChanged.add(id);
      return _db.transaction(() async {
        await _tables.dropTableOf(id);
        await (_db.delete(
          _db.sheetRecords,
        )..where((t) => t.id.equals(id.value))).go();
        final remaining = await _ordered.get();
        for (final (index, record) in remaining.indexed) {
          if (record.position == index) continue;
          await (_db.update(_db.sheetRecords)
                ..where((t) => t.id.equals(record.id)))
              .write(SheetRecordsCompanion(position: Value(index)));
        }
      });
    });
  }

  @override
  Future<void> insertSheet(Sheet sheet) {
    return _db.transaction(() async {
      final count = await _db.sheetRecords.count().getSingle();
      final position = sheet.position.clamp(0, count);
      await (_db.update(
        _db.sheetRecords,
      )..where((t) => t.position.isBiggerOrEqualValue(position))).write(
        SheetRecordsCompanion.custom(
          position: _db.sheetRecords.position + const Constant(1),
        ),
      );
      await _db
          .into(_db.sheetRecords)
          .insert(
            SheetRecordsCompanion.insert(
              id: sheet.id.value,
              name: sheet.name,
              position: position,
            ),
          );
      await _tables.createTableOf(sheet.id);
    });
  }
}

final class _Columns implements ColumnRepository {
  _Columns(this._db, this._tables, this._watchedRows);

  final ExcelliumDatabase _db;
  final SheetTables _tables;
  final WatchedRows _watchedRows;

  SimpleSelectStatement<$ColumnRecordsTable, ColumnRecord> _ordered(
    SheetId sheetId,
  ) => _db.select(_db.columnRecords)
    ..where((t) => t.sheetId.equals(sheetId.value))
    ..orderBy([(t) => OrderingTerm.asc(t.position)]);

  static ColumnDef _toColumn(ColumnRecord record) {
    final type = decodeColumnType(record.type);
    final reference = record.reference;
    return ColumnDef(
      id: ColumnId(record.id),
      sheetId: SheetId(record.sheetId),
      position: record.position,
      name: record.name,
      type: type,
      width: record.width,
      reference: type == ColumnType.reference
          ? (reference == null
                ? const ReferenceConfig()
                : decodeReferenceConfig(reference))
          : null,
      style: decodeCellStyle(record.style),
      categories: decodeCategories(record.options),
      pillColors: decodePillColors(record.pillColors),
      formula: record.formula ?? '',
      groupCalc: record.groupCalc ?? '',
      calcCells: decodeCalcCells(record.calcCells),
      // An unknown unit (database written by a newer version) is left out.
      quantityUnit: switch (record.quantityUnit) {
        final name? => QuantityUnit.values.asNameMap()[name],
        null => null,
      },
      constraints: decodeColumnConstraints(record.constraints),
    );
  }

  static String? _encodeReference(ColumnDef column) {
    if (column.type != ColumnType.reference) return null;
    return encodeReferenceConfig(column.reference ?? const ReferenceConfig());
  }

  @override
  Stream<List<ColumnDef>> watchColumns(SheetId sheetId) =>
      _ordered(sheetId)
          .watch()
          .map((records) => records.map(_toColumn).toList());

  @override
  Future<List<ColumnDef>> getColumns(SheetId sheetId) async =>
      (await _ordered(sheetId).get()).map(_toColumn).toList();

  @override
  Future<ColumnDef?> getColumn(ColumnId id) async {
    final record = await (_db.select(
      _db.columnRecords,
    )..where((t) => t.id.equals(id.value))).getSingleOrNull();
    return record == null ? null : _toColumn(record);
  }

  @override
  Future<ColumnDef> addColumn(
    SheetId sheetId, {
    String name = '',
    ColumnType type = ColumnType.text,
  }) {
    return _db.transaction(() async {
      final count = await _db.columnRecords
          .count(where: (t) => t.sheetId.equals(sheetId.value))
          .getSingle();
      final column = ColumnDef(
        id: ColumnId(newId()),
        sheetId: sheetId,
        position: count,
        name: name,
        type: type,
        reference: type == ColumnType.reference
            ? const ReferenceConfig()
            : null,
      );
      await _db
          .into(_db.columnRecords)
          .insert(
            ColumnRecordsCompanion.insert(
              id: column.id.value,
              sheetId: sheetId.value,
              name: column.name,
              type: column.type.name,
              position: column.position,
              width: column.width,
              reference: Value(_encodeReference(column)),
            ),
          );
      await _tables.addStorageOf(StoredColumn.of(column));
      return column;
    });
  }

  /// Everything but the identifiers and the position.
  static ColumnRecordsCompanion _savedFields(ColumnDef column) =>
      ColumnRecordsCompanion(
        name: Value(column.name),
        type: Value(column.type.name),
        width: Value(column.width),
        reference: Value(_encodeReference(column)),
        style: Value(encodeCellStyle(column.style)),
        options: Value(encodeCategories(column.categories)),
        pillColors: Value(encodePillColors(column.pillColors)),
        formula: Value(column.formula.isEmpty ? null : column.formula),
        groupCalc: Value(column.groupCalc.isEmpty ? null : column.groupCalc),
        calcCells: Value(encodeCalcCells(column.calcCells)),
        quantityUnit: Value(column.quantityUnit?.name),
        constraints: Value(encodeColumnConstraints(column.constraints)),
      );

  /// A column whose type or cardinality changes how its cells are kept moves
  /// them to their new form: their values stay as they are, and the workbook
  /// converts them afterwards. A value that does not fit the new form goes
  /// among the stray cells of its row.
  @override
  Future<void> updateColumn(ColumnDef column) {
    return _db.transaction(() async {
      final before = await _tables.column(column.id);
      await (_db.update(_db.columnRecords)
            ..where((t) => t.id.equals(column.id.value)))
          .write(_savedFields(column));
      if (before == null) return;
      final after = StoredColumn(
        before.id,
        before.sheetId,
        StoredColumn.of(column).storage,
      );
      if (after.storage == before.storage) return;
      final cells = await _tables.cellsOf(before);
      await _tables.changeStorage(before, after);
      await _tables.writeCells(after, cells);
    });
  }

  @override
  Future<void> reorderColumns(SheetId sheetId, List<ColumnId> orderedIds) {
    return _db.transaction(() async {
      for (final (index, id) in orderedIds.indexed) {
        await (_db.update(_db.columnRecords)..where(
              (t) => t.id.equals(id.value) & t.sheetId.equals(sheetId.value),
            ))
            .write(ColumnRecordsCompanion(position: Value(index)));
      }
    });
  }

  @override
  Future<void> deleteColumn(ColumnId id) {
    return _watchedRows.written((changes) {
      return _db.transaction(() async {
        final column = await _tables.column(id);
        if (column == null) return;
        // Its cells and styles go with it, in rows that nothing names.
        changes.columnCellsChanges.add(ColumnDeleted(column.sheetId, id));
        await _tables.dropStorageOf(column);
        changes.rowIds.addAll(
          await _tables.forgetStrayCellsAndStylesOf(
            id,
            sheetIdOfTheColumn: column.sheetId,
          ),
        );
        await (_db.delete(
          _db.columnRecords,
        )..where((t) => t.id.equals(id.value))).go();
        final remaining = await _ordered(column.sheetId).get();
        for (final (index, other) in remaining.indexed) {
          if (other.position == index) continue;
          await (_db.update(_db.columnRecords)
                ..where((t) => t.id.equals(other.id)))
              .write(ColumnRecordsCompanion(position: Value(index)));
        }
      });
    });
  }

  @override
  Future<void> insertColumn(
    ColumnDef column, {
    Map<RowId, CellValue> cells = const {},
    Map<RowId, CellStyle> styles = const {},
  }) {
    return _watchedRows.written((changes) {
      final storedStyles = {
        for (final MapEntry(key: rowId, value: style) in styles.entries)
          rowId: ?encodeCellStyle(style),
      };
      changes.columnCellsChanges.add(
        ColumnCellsWritten(
          column.sheetId,
          column.id,
          storedValues: {
            for (final MapEntry(key: rowId, :value) in cells.entries)
              rowId: encodeCellValue(value),
          },
          storedStyles: storedStyles,
        ),
      );
      return _db.transaction(() async {
        final sheetId = column.sheetId.value;
        final count = await _db.columnRecords
            .count(where: (t) => t.sheetId.equals(sheetId))
            .getSingle();
        final position = column.position.clamp(0, count);
        await (_db.update(_db.columnRecords)..where(
              (t) =>
                  t.sheetId.equals(sheetId) &
                  t.position.isBiggerOrEqualValue(position),
            ))
            .write(
              ColumnRecordsCompanion.custom(
                position: _db.columnRecords.position + const Constant(1),
              ),
            );
        await _db
            .into(_db.columnRecords)
            .insert(
              _savedFields(column).copyWith(
                id: Value(column.id.value),
                sheetId: Value(sheetId),
                position: Value(position),
              ),
            );
        final stored = StoredColumn.of(column);
        await _tables.addStorageOf(stored);
        changes.rowIds
          ..addAll(await _tables.writeCells(stored, cells))
          ..addAll(
            await _tables.writeStyles(
              column.id,
              storedStyles,
              sheetIdOfTheColumn: column.sheetId,
            ),
          );
      });
    });
  }
}

final class _Rows implements RowRepository {
  _Rows(this._db, this._tables, this._reads, this._watchedRows);

  final ExcelliumDatabase _db;
  final SheetTables _tables;
  final RowReads _reads;
  final WatchedRows _watchedRows;

  @override
  Stream<List<SheetRow>> watchRows(SheetId sheetId) =>
      _watchedRows.watch(sheetId);

  @override
  Future<List<SheetRow>> getRows(SheetId sheetId) => _reads.everyRowOf(sheetId);

  @override
  Future<List<RowId>> getRowIds(SheetId sheetId) async => [
    for (final (:id, position: _) in await _reads.rowOrderOf(sheetId)) id,
  ];

  @override
  Future<SheetRow?> getRow(RowId id) => _reads.row(id);

  @override
  Future<List<SheetRow>> getRowsById(Iterable<RowId> ids) =>
      _reads.rowsAmong(ids);

  @override
  Future<Map<RowId, CellValue>> getCellsOfColumn(ColumnId columnId) async {
    final column = await _tables.column(columnId);
    return column == null ? const {} : _tables.cellsOf(column);
  }

  @override
  Future<Map<RowId, CellStyle>> getCellStylesOfColumn(ColumnId columnId) async {
    final column = await _tables.column(columnId);
    return column == null ? const {} : _tables.stylesOf(column);
  }

  @override
  Future<SheetRow> addRow(SheetId sheetId) {
    return _watchedRows.written((changes) {
      return _db.transaction(() async {
        final row = SheetRow(
          id: RowId(newId()),
          sheetId: sheetId,
          position: await _tables.nextPositionIn(sheetId),
        );
        changes.rowIds.add(row.id);
        await _db.customStatement(
          'INSERT INTO ${sheetTableOf(sheetId)} (id, position) VALUES (?, ?)',
          [row.id.value, row.position],
        );
        return row;
      });
    });
  }

  /// The columns of the sheet; throws if it does not exist.
  Future<List<StoredColumn>> _columnsOf(SheetId sheetId) async =>
      await _tables.columnsOf(sheetId) ??
      (throw StateError('The sheet ${sheetId.value} does not exist.'));

  @override
  Future<void> addRows(SheetId sheetId, List<SheetRow> rows) {
    return _watchedRows.written((changes) {
      changes.rowIds.addAll([for (final row in rows) row.id]);
      return _db.transaction(() async {
        final first = await _tables.nextPositionIn(sheetId);
        await _tables.insertRows(sheetId, [
          for (final (index, row) in rows.indexed)
            (row: row, position: first + index),
        ], await _columnsOf(sheetId));
      });
    });
  }

  @override
  Future<void> setCell(RowId rowId, ColumnId columnId, CellValue? value) {
    return _watchedRows.written((changes) {
      changes.rowIds.add(rowId);
      return _db.transaction(() async {
        final column = await _tables.column(columnId);
        if (column == null) {
          await _tables.writeStrayCells(columnId, {rowId: value});
        } else {
          await _tables.writeCells(column, {rowId: value});
        }
      });
    });
  }

  @override
  Future<void> setCellsOfColumn(
    ColumnId columnId,
    Map<RowId, CellValue?> values,
  ) {
    return _watchedRows.written((changes) {
      return _db.transaction(() async {
        final column = await _tables.column(columnId);
        if (column == null) {
          changes.rowIds.addAll(values.keys);
          await _tables.writeStrayCells(columnId, values);
          return;
        }
        changes.columnCellsChanges.add(
          ColumnCellsWritten(
            column.sheetId,
            columnId,
            storedValues: {
              for (final MapEntry(key: rowId, :value) in values.entries)
                rowId: value == null ? null : encodeCellValue(value),
            },
          ),
        );
        changes.rowIds.addAll(await _tables.writeCells(column, values));
      });
    });
  }

  @override
  Future<void> setCellStyle(RowId rowId, ColumnId columnId, CellStyle? style) {
    return _watchedRows.written((changes) {
      changes.rowIds.add(rowId);
      return _db.transaction(() async {
        final column = await _tables.column(columnId);
        await _tables.writeStyles(columnId, {
          rowId: style == null ? null : encodeCellStyle(style),
        }, sheetIdOfTheColumn: column?.sheetId);
      });
    });
  }

  @override
  Future<void> setRowHeight(RowId rowId, double? height) {
    return _watchedRows.written((changes) {
      changes.rowIds.add(rowId);
      return _db.transaction(() async {
        final sheetId = (await _tables.sheetIdsOf([rowId]))[rowId];
        if (sheetId == null) return;
        await _db.customStatement(
          'UPDATE ${sheetTableOf(sheetId)} SET height = ? WHERE id = ?',
          [height, rowId.value],
        );
      });
    });
  }

  @override
  Future<void> moveRowsTo(SheetId sheetId, Map<RowId, int> positions) {
    return _watchedRows.written((changes) {
      return _db.transaction(() async {
        if (await _tables.columnsOf(sheetId) == null) return;
        final table = sheetTableOf(sheetId);
        final previousPositions = {
          for (final result
              in await _db
                  .customSelect(
                    'SELECT id, position FROM $table '
                    'WHERE id IN (SELECT value FROM json_each(?1))',
                    variables: [
                      Variable.withString(
                        jsonEncode([for (final id in positions.keys) id.value]),
                      ),
                    ],
                  )
                  .get())
            RowId(result.read<String>('id')): result.read<int>('position'),
        };
        final moved = {
          for (final id in previousPositions.keys) id: positions[id]!,
        };
        if (moved.keys.every((id) => moved[id] == previousPositions[id])) {
          return;
        }
        final positionsLeftOrTaken = [
          ...previousPositions.values,
          ...moved.values,
        ];
        final movedAsJson = Variable.withString(
          jsonEncode({
            for (final MapEntry(key: id, value: position) in moved.entries)
              id.value: position,
          }),
        );
        // The rows of the sheet before the lowest of these positions or after
        // the highest keep theirs. Those in between that do not move take,
        // in their order, the positions the moved rows leave free there.
        await _db.customUpdate(
          'WITH RECURSIVE range_position(position) AS '
          '(SELECT ?1 UNION ALL SELECT position + 1 FROM range_position '
          'WHERE position < ?2), '
          'free_position(position, rank) AS '
          '(SELECT position, ROW_NUMBER() OVER (ORDER BY position) '
          'FROM range_position '
          'WHERE position NOT IN (SELECT value FROM json_each(?3))), '
          'staying_row(id, rank) AS '
          '(SELECT id, ROW_NUMBER() OVER (ORDER BY position) FROM $table '
          'WHERE position BETWEEN ?1 AND ?2 '
          'AND id NOT IN (SELECT key FROM json_each(?3))) '
          'UPDATE $table AS t SET position = free_position.position '
          'FROM staying_row JOIN free_position USING (rank) '
          'WHERE t.id = staying_row.id '
          'AND t.position <> free_position.position',
          variables: [
            Variable.withInt(positionsLeftOrTaken.reduce(min)),
            Variable.withInt(positionsLeftOrTaken.reduce(max)),
            movedAsJson,
          ],
        );
        await _db.customUpdate(
          'UPDATE $table AS t SET position = moved.value '
          'FROM json_each(?1) AS moved WHERE t.id = moved.key',
          variables: [movedAsJson],
        );
        changes.rowMoves.add((sheetId: sheetId, positions: moved));
      });
    });
  }

  @override
  Future<void> deleteRow(RowId id) => deleteRows([id]);

  @override
  Future<void> deleteRows(Iterable<RowId> ids) {
    return _watchedRows.written((changes) {
      return _db.transaction(() async {
        final idsToDelete = ids.toSet();
        if (idsToDelete.isEmpty) return;
        for (final MapEntry(key: sheetId, value: columns)
            in (await _tables.columnsOfEverySheet()).entries) {
          final deleted = await _tables.deleteRowsOfSheet(
            sheetId,
            columns,
            idsToDelete,
          );
          if (deleted == 0) continue;
          changes.sheetIdsWithAnotherRowOrder.add(sheetId);
          final table = sheetTableOf(sheetId);
          // A single statement, whatever the number of rows that follow the
          // deleted ones: one statement per row to move takes minutes in a
          // large sheet.
          await _db.customUpdate(
            'UPDATE $table AS t SET position = renumbered.new_position '
            'FROM (SELECT id, ROW_NUMBER() OVER (ORDER BY position) - 1 '
            'AS new_position FROM $table) AS renumbered '
            'WHERE t.id = renumbered.id '
            'AND t.position <> renumbered.new_position',
          );
        }
      });
    });
  }

  @override
  Future<void> insertRows(List<SheetRow> rows) {
    return _watchedRows.written((changes) {
      final insertedBySheet = <SheetId, List<SheetRow>>{};
      for (final row in rows) {
        (insertedBySheet[row.sheetId] ??= []).add(row);
      }
      // The rows that come back are those the new order holds and the watched
      // sheet did not have.
      changes.sheetIdsWithAnotherRowOrder.addAll(insertedBySheet.keys);
      return _insertRows(insertedBySheet);
    });
  }

  Future<void> _insertRows(Map<SheetId, List<SheetRow>> insertedBySheet) {
    return _db.transaction(() async {
      for (final MapEntry(key: sheetId, value: inserted)
          in insertedBySheet.entries) {
        final columns = await _columnsOf(sheetId);
        // The new order is worked out here, then only the rows whose position
        // changes are written: shifting the following rows once per inserted
        // row would take a time that grows with the square of their number.
        final existing = await _reads.rowOrderOf(sheetId);
        final ordered = <RowId>[for (final (:id, position: _) in existing) id];
        for (final row in inserted) {
          ordered.insert(row.position.clamp(0, ordered.length), row.id);
        }
        final positions = {
          for (final (index, id) in ordered.indexed) id: index,
        };
        await _tables.setPositions(sheetId, {
          for (final (:id, :position) in existing)
            if (positions[id]! case final newPosition
                when newPosition != position)
              id: newPosition,
        });
        await _tables.insertRows(sheetId, [
          for (final row in inserted) (row: row, position: positions[row.id]!),
        ], columns);
      }
    });
  }
}

final class _Views implements ViewRepository {
  _Views(this._db);

  final ExcelliumDatabase _db;

  SimpleSelectStatement<$ViewRecordsTable, ViewRecord> _ordered(
    SheetId sheetId,
  ) => _db.select(_db.viewRecords)
    ..where((t) => t.sheetId.equals(sheetId.value))
    ..orderBy([(t) => OrderingTerm.asc(t.position)]);

  static SavedView _toView(ViewRecord record) => SavedView(
    id: ViewId(record.id),
    sheetId: SheetId(record.sheetId),
    name: record.name,
    position: record.position,
    spec: decodeViewSpec(record.spec),
    isDefault: record.isDefault,
  );

  @override
  Stream<List<SavedView>> watchViews(SheetId sheetId) =>
      _ordered(sheetId).watch().map((records) => records.map(_toView).toList());

  @override
  Future<List<SavedView>> getViews(SheetId sheetId) async =>
      (await _ordered(sheetId).get()).map(_toView).toList();

  @override
  Future<SavedView?> getView(ViewId id) async {
    final record = await (_db.select(
      _db.viewRecords,
    )..where((t) => t.id.equals(id.value))).getSingleOrNull();
    return record == null ? null : _toView(record);
  }

  @override
  Future<SavedView> createView(
    SheetId sheetId, {
    required String name,
    required ViewSpec spec,
  }) {
    return _db.transaction(() async {
      final count = await _db.viewRecords
          .count(where: (t) => t.sheetId.equals(sheetId.value))
          .getSingle();
      final view = SavedView(
        id: ViewId(newId()),
        sheetId: sheetId,
        name: name,
        position: count,
        spec: spec,
      );
      await _db
          .into(_db.viewRecords)
          .insert(
            ViewRecordsCompanion.insert(
              id: view.id.value,
              sheetId: sheetId.value,
              name: name,
              position: count,
              spec: encodeViewSpec(spec),
            ),
          );
      return view;
    });
  }

  @override
  Future<void> updateView(SavedView view) =>
      (_db.update(
        _db.viewRecords,
      )..where((t) => t.id.equals(view.id.value))).write(
        ViewRecordsCompanion(
          name: Value(view.name),
          spec: Value(encodeViewSpec(view.spec)),
        ),
      );

  @override
  Future<void> setDefaultView(SheetId sheetId, ViewId? viewId) =>
      (_db.update(
        _db.viewRecords,
      )..where((t) => t.sheetId.equals(sheetId.value))).write(
        ViewRecordsCompanion.custom(
          isDefault: viewId == null
              ? const Constant(false)
              : _db.viewRecords.id.equals(viewId.value),
        ),
      );

  @override
  Future<void> deleteView(ViewId id) {
    return _db.transaction(() async {
      final record = await (_db.select(
        _db.viewRecords,
      )..where((t) => t.id.equals(id.value))).getSingleOrNull();
      if (record == null) return;
      await (_db.delete(
        _db.viewRecords,
      )..where((t) => t.id.equals(id.value))).go();
      final remaining = await _ordered(SheetId(record.sheetId)).get();
      for (final (index, other) in remaining.indexed) {
        if (other.position == index) continue;
        await (_db.update(_db.viewRecords)..where((t) => t.id.equals(other.id)))
            .write(ViewRecordsCompanion(position: Value(index)));
      }
    });
  }

  @override
  Future<void> insertView(SavedView view) {
    return _db.transaction(() async {
      final sheetId = view.sheetId.value;
      final count = await _db.viewRecords
          .count(where: (t) => t.sheetId.equals(sheetId))
          .getSingle();
      final position = view.position.clamp(0, count);
      await (_db.update(_db.viewRecords)..where(
            (t) =>
                t.sheetId.equals(sheetId) &
                t.position.isBiggerOrEqualValue(position),
          ))
          .write(
            ViewRecordsCompanion.custom(
              position: _db.viewRecords.position + const Constant(1),
            ),
          );
      await _db
          .into(_db.viewRecords)
          .insert(
            ViewRecordsCompanion.insert(
              id: view.id.value,
              sheetId: sheetId,
              name: view.name,
              position: position,
              spec: encodeViewSpec(view.spec),
            ),
          );
    });
  }
}

final class _AssistantConversations implements AssistantConversationRepository {
  _AssistantConversations(this._db);

  final ExcelliumDatabase _db;

  /// Without the transcript nor the memory, which may be long.
  JoinedSelectStatement<
    $AssistantConversationRecordsTable,
    AssistantConversationRecord
  >
  _summaries() {
    final conversations = _db.assistantConversationRecords;
    return _db.selectOnly(conversations)
      ..addColumns([
        conversations.id,
        conversations.title,
        conversations.lastMessageAt,
        conversations.modelId,
      ])
      ..orderBy([OrderingTerm.desc(conversations.lastMessageAt)]);
  }

  List<AssistantConversationSummary> _toSummaries(List<TypedResult> rows) {
    final conversations = _db.assistantConversationRecords;
    return [
      for (final row in rows)
        _toSummary(
          id: row.read(conversations.id)!,
          title: row.read(conversations.title)!,
          lastMessageAt: row.read(conversations.lastMessageAt)!,
          modelId: row.read(conversations.modelId)!,
        ),
    ];
  }

  @override
  Stream<List<AssistantConversationSummary>> watchConversations() =>
      _summaries().watch().map(_toSummaries);

  @override
  Future<List<AssistantConversationSummary>> getConversations() async =>
      _toSummaries(await _summaries().get());

  static AssistantConversationSummary _toSummary({
    required String id,
    required String title,
    required int lastMessageAt,
    required String modelId,
  }) => AssistantConversationSummary(
    id: AssistantConversationId(id),
    title: title,
    lastMessageAt: DateTime.fromMillisecondsSinceEpoch(lastMessageAt),
    modelId: modelId,
  );

  @override
  Future<SavedAssistantConversation?> getConversation(
    AssistantConversationId id,
  ) async {
    final record = await (_db.select(
      _db.assistantConversationRecords,
    )..where((t) => t.id.equals(id.value))).getSingleOrNull();
    if (record == null) return null;
    return SavedAssistantConversation(
      summary: _toSummary(
        id: record.id,
        title: record.title,
        lastMessageAt: record.lastMessageAt,
        modelId: record.modelId,
      ),
      transcript: record.transcript,
      modelMemory: record.modelMemory,
    );
  }

  @override
  Future<void> saveConversation(SavedAssistantConversation conversation) => _db
      .into(_db.assistantConversationRecords)
      .insertOnConflictUpdate(
        AssistantConversationRecordsCompanion.insert(
          id: conversation.summary.id.value,
          title: conversation.summary.title,
          lastMessageAt:
              conversation.summary.lastMessageAt.millisecondsSinceEpoch,
          modelId: conversation.summary.modelId,
          transcript: conversation.transcript,
          modelMemory: conversation.modelMemory,
        ),
      );

  @override
  Future<void> deleteConversation(AssistantConversationId id) => (_db.delete(
    _db.assistantConversationRecords,
  )..where((t) => t.id.equals(id.value))).go();
}

final class _AssistantChoice implements AssistantChoiceRepository {
  _AssistantChoice(this._db);

  final ExcelliumDatabase _db;

  static const _onlyRowId = 0;

  @override
  Future<AssistantChoice?> getChoice() async {
    final record = await (_db.select(
      _db.assistantChoiceRecords,
    )..where((t) => t.id.equals(_onlyRowId))).getSingleOrNull();
    if (record == null) return null;
    return AssistantChoice(modelId: record.modelId, effort: record.effort);
  }

  @override
  Future<void> saveChoice(AssistantChoice choice) => _db
      .into(_db.assistantChoiceRecords)
      .insertOnConflictUpdate(
        AssistantChoiceRecordsCompanion.insert(
          id: const Value(_onlyRowId),
          modelId: choice.modelId,
          effort: Value(choice.effort),
        ),
      );
}
