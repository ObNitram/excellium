import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:excellium_core/excellium_core.dart';

import 'bulk_inserts.dart';
import 'cell_codec.dart';
import 'database.dart';
import 'row_reads.dart';
import 'watched_rows.dart';

final class DriftStore implements ExcelliumStore {
  /// [executor] is a file on the device in production, an in-memory database in
  /// tests.
  DriftStore(QueryExecutor executor) : _db = ExcelliumDatabase(executor) {
    final rowReads = RowReads(_db);
    _watchedRows = WatchedRows(rowReads);
    sheets = _Sheets(_db, _watchedRows);
    columns = _Columns(_db, _watchedRows);
    rows = _Rows(_db, rowReads, _watchedRows);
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
  _Sheets(this._db, this._watchedRows);

  final ExcelliumDatabase _db;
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
    });
  }
}

final class _Columns implements ColumnRepository {
  _Columns(this._db, this._watchedRows);

  final ExcelliumDatabase _db;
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

  @override
  Future<void> updateColumn(ColumnDef column) => (_db.update(
    _db.columnRecords,
  )..where((t) => t.id.equals(column.id.value))).write(_savedFields(column));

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
        final record = await (_db.select(
          _db.columnRecords,
        )..where((t) => t.id.equals(id.value))).getSingleOrNull();
        if (record == null) return;
        // Its cells and styles go with it, in rows that nothing names.
        changes.columnCellsChanges.add(
          ColumnDeleted(SheetId(record.sheetId), id),
        );
        await (_db.delete(
          _db.columnRecords,
        )..where((t) => t.id.equals(id.value))).go();
        final remaining = await _ordered(SheetId(record.sheetId)).get();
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
      final storedValues = {
        for (final MapEntry(key: rowId, :value) in cells.entries)
          rowId: encodeCellValue(value),
      };
      final storedStyles = {
        for (final MapEntry(key: rowId, value: style) in styles.entries)
          rowId: ?encodeCellStyle(style),
      };
      changes.columnCellsChanges.add(
        ColumnCellsWritten(
          column.sheetId,
          column.id,
          storedValues: storedValues,
          storedStyles: storedStyles,
        ),
      );
      return _insertColumn(
        column,
        storedValues: storedValues,
        storedStyles: storedStyles,
      );
    });
  }

  Future<void> _insertColumn(
    ColumnDef column, {
    required Map<RowId, String> storedValues,
    required Map<RowId, String> storedStyles,
  }) {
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
      await _db.batch((batch) {
        final cells = _db.cellRecords;
        batch.insertRecords(
          cells,
          [cells.rowId, cells.columnId, cells.value],
          [
            for (final MapEntry(key: rowId, :value) in storedValues.entries)
              [rowId.value, column.id.value, value],
          ],
        );
        final styles = _db.cellStyleRecords;
        batch.insertRecords(
          styles,
          [styles.rowId, styles.columnId, styles.style],
          [
            for (final MapEntry(key: rowId, value: style)
                in storedStyles.entries)
              [rowId.value, column.id.value, style],
          ],
        );
      });
    });
  }
}

final class _Rows implements RowRepository {
  _Rows(this._db, this._reads, this._watchedRows);

  final ExcelliumDatabase _db;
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
    final records = await (_db.select(
      _db.cellRecords,
    )..where((t) => t.columnId.equals(columnId.value))).get();
    return {
      for (final record in records)
        RowId(record.rowId): ?decodeCellValue(record.value),
    };
  }

  @override
  Future<Map<RowId, CellStyle>> getCellStylesOfColumn(ColumnId columnId) async {
    final records = await (_db.select(
      _db.cellStyleRecords,
    )..where((t) => t.columnId.equals(columnId.value))).get();
    return {
      for (final record in records)
        if (decodeCellStyle(record.style) case final style when !style.isEmpty)
          RowId(record.rowId): style,
    };
  }

  @override
  Future<SheetRow> addRow(SheetId sheetId) {
    return _watchedRows.written((changes) {
      return _db.transaction(() async {
        final row = SheetRow(
          id: RowId(newId()),
          sheetId: sheetId,
          position: await _nextPosition(sheetId),
        );
        changes.rowIds.add(row.id);
        await _db
            .into(_db.rowRecords)
            .insert(
              RowRecordsCompanion.insert(
                id: row.id.value,
                sheetId: sheetId.value,
                position: row.position,
              ),
            );
        return row;
      });
    });
  }

  /// Read from the index on the rows of the sheet, where a count would go
  /// through all of them: adding the rows of a workbook one by one would take a
  /// time that grows with the square of their number.
  Future<int> _nextPosition(SheetId sheetId) async {
    final lastPosition = _db.rowRecords.position.max();
    final last =
        await (_db.selectOnly(_db.rowRecords)
              ..addColumns([lastPosition])
              ..where(_db.rowRecords.sheetId.equals(sheetId.value)))
            .map((result) => result.read(lastPosition))
            .getSingle();
    return (last ?? -1) + 1;
  }

  @override
  Future<void> addRows(SheetId sheetId, List<SheetRow> rows) {
    return _watchedRows.written((changes) {
      changes.rowIds.addAll([for (final row in rows) row.id]);
      return _db.transaction(() async {
        final first = await _nextPosition(sheetId);
        await _db.batch((batch) {
          _insertRowRecords(batch, [
            for (final (index, row) in rows.indexed)
              (row: row, sheetId: sheetId, position: first + index),
          ]);
          _insertCellsAndStylesOf(batch, rows);
        });
      });
    });
  }

  @override
  Future<void> setCell(RowId rowId, ColumnId columnId, CellValue? value) {
    return _watchedRows.written((changes) async {
      changes.rowIds.add(rowId);
      if (value == null) {
        await (_db.delete(_db.cellRecords)..where(
              (t) =>
                  t.rowId.equals(rowId.value) &
                  t.columnId.equals(columnId.value),
            ))
            .go();
        return;
      }
      await _db
          .into(_db.cellRecords)
          .insertOnConflictUpdate(
            CellRecordsCompanion.insert(
              rowId: rowId.value,
              columnId: columnId.value,
              value: encodeCellValue(value),
            ),
          );
    });
  }

  @override
  Future<void> setCellsOfColumn(
    ColumnId columnId,
    Map<RowId, CellValue?> values,
  ) {
    return _watchedRows.written((changes) async {
      final storedValues = {
        for (final MapEntry(key: rowId, :value) in values.entries)
          rowId: value == null ? null : encodeCellValue(value),
      };
      final column = await (_db.select(
        _db.columnRecords,
      )..where((t) => t.id.equals(columnId.value))).getSingleOrNull();
      if (column == null) {
        changes.rowIds.addAll(values.keys);
      } else {
        changes.columnCellsChanges.add(
          ColumnCellsWritten(
            SheetId(column.sheetId),
            columnId,
            storedValues: storedValues,
          ),
        );
      }
      await _db.batch((batch) {
        for (final MapEntry(key: rowId, :value) in storedValues.entries) {
          if (value != null) continue;
          batch.deleteWhere(
            _db.cellRecords,
            (t) =>
                t.rowId.equals(rowId.value) & t.columnId.equals(columnId.value),
          );
        }
        final cells = _db.cellRecords;
        batch.insertRecords(
          cells,
          [cells.rowId, cells.columnId, cells.value],
          [
            for (final MapEntry(key: rowId, :value) in storedValues.entries)
              if (value != null) [rowId.value, columnId.value, value],
          ],
          conflictKey: [cells.rowId, cells.columnId],
        );
      });
    });
  }

  @override
  Future<void> setCellStyle(RowId rowId, ColumnId columnId, CellStyle? style) {
    return _watchedRows.written((changes) async {
      changes.rowIds.add(rowId);
      final encoded = style == null ? null : encodeCellStyle(style);
      if (encoded == null) {
        await (_db.delete(_db.cellStyleRecords)..where(
              (t) =>
                  t.rowId.equals(rowId.value) &
                  t.columnId.equals(columnId.value),
            ))
            .go();
        return;
      }
      await _db
          .into(_db.cellStyleRecords)
          .insertOnConflictUpdate(
            CellStyleRecordsCompanion.insert(
              rowId: rowId.value,
              columnId: columnId.value,
              style: encoded,
            ),
          );
    });
  }

  @override
  Future<void> setRowHeight(RowId rowId, double? height) {
    return _watchedRows.written((changes) async {
      changes.rowIds.add(rowId);
      await (_db.update(_db.rowRecords)..where((t) => t.id.equals(rowId.value)))
          .write(RowRecordsCompanion(height: Value(height)));
    });
  }

  @override
  Future<void> moveRowsTo(SheetId sheetId, Map<RowId, int> positions) {
    return _watchedRows.written((changes) {
      return _db.transaction(() async {
        final previousPositions = {
          for (final result
              in await _db
                  .customSelect(
                    'SELECT id, position FROM "rows" WHERE sheet_id = ?1 '
                    'AND id IN (SELECT value FROM json_each(?2))',
                    variables: [
                      Variable.withString(sheetId.value),
                      Variable.withString(
                        jsonEncode([for (final id in positions.keys) id.value]),
                      ),
                    ],
                    readsFrom: {_db.rowRecords},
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
          '(SELECT ?2 UNION ALL SELECT position + 1 FROM range_position '
          'WHERE position < ?3), '
          'free_position(position, rank) AS '
          '(SELECT position, ROW_NUMBER() OVER (ORDER BY position) '
          'FROM range_position '
          'WHERE position NOT IN (SELECT value FROM json_each(?4))), '
          'staying_row(id, rank) AS '
          '(SELECT id, ROW_NUMBER() OVER (ORDER BY position) FROM "rows" '
          'WHERE sheet_id = ?1 AND position BETWEEN ?2 AND ?3 '
          'AND id NOT IN (SELECT key FROM json_each(?4))) '
          'UPDATE "rows" SET position = free_position.position '
          'FROM staying_row JOIN free_position USING (rank) '
          'WHERE "rows".id = staying_row.id '
          'AND "rows".position <> free_position.position',
          variables: [
            Variable.withString(sheetId.value),
            Variable.withInt(positionsLeftOrTaken.reduce(min)),
            Variable.withInt(positionsLeftOrTaken.reduce(max)),
            movedAsJson,
          ],
          updates: {_db.rowRecords},
          updateKind: UpdateKind.update,
        );
        await _db.customUpdate(
          'UPDATE "rows" SET position = moved.value '
          'FROM json_each(?1) AS moved WHERE "rows".id = moved.key',
          variables: [movedAsJson],
          updates: {_db.rowRecords},
          updateKind: UpdateKind.update,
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
        final idsToDelete = [for (final id in ids) id.value];
        final sheetIdsToRenumber = <String>{};
        for (
          var start = 0;
          start < idsToDelete.length;
          start += RowReads.rowIdsPerStatement
        ) {
          final deleted =
              await (_db.delete(_db.rowRecords)..where(
                    (t) => t.id.isIn(
                      idsToDelete.skip(start).take(RowReads.rowIdsPerStatement),
                    ),
                  ))
                  .goAndReturn();
          sheetIdsToRenumber.addAll([
            for (final record in deleted) record.sheetId,
          ]);
        }
        for (final sheetId in sheetIdsToRenumber) {
          changes.sheetIdsWithAnotherRowOrder.add(SheetId(sheetId));
          // A single statement, whatever the number of rows that follow the
          // deleted ones: one statement per row to move takes minutes in a
          // large sheet.
          await _db.customUpdate(
            'UPDATE "rows" SET position = renumbered.new_position '
            'FROM (SELECT id, ROW_NUMBER() OVER (ORDER BY position) - 1 '
            'AS new_position FROM "rows" WHERE sheet_id = ?1) AS renumbered '
            'WHERE "rows".id = renumbered.id '
            'AND "rows".position <> renumbered.new_position',
            variables: [Variable.withString(sheetId)],
            updates: {_db.rowRecords},
            updateKind: UpdateKind.update,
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
        // The new order is worked out here, then only the rows whose position
        // changes are written: shifting the following rows once per inserted
        // row would take a time that grows with the square of their number.
        final existing =
            await (_db.select(_db.rowRecords)
                  ..where((t) => t.sheetId.equals(sheetId.value))
                  ..orderBy([(t) => OrderingTerm.asc(t.position)]))
                .get();
        final ordered = <String>[for (final record in existing) record.id];
        for (final row in inserted) {
          ordered.insert(row.position.clamp(0, ordered.length), row.id.value);
        }
        final positions = {
          for (final (index, id) in ordered.indexed) id: index,
        };
        await _db.batch((batch) {
          for (final record in existing) {
            final position = positions[record.id]!;
            if (position == record.position) continue;
            batch.update(
              _db.rowRecords,
              RowRecordsCompanion(position: Value(position)),
              where: (t) => t.id.equals(record.id),
            );
          }
          _insertRowRecords(batch, [
            for (final row in inserted)
              (row: row, sheetId: sheetId, position: positions[row.id.value]!),
          ]);
          _insertCellsAndStylesOf(batch, inserted);
        });
      }
    });
  }

  void _insertRowRecords(
    Batch batch,
    List<({SheetRow row, SheetId sheetId, int position})> placedRows,
  ) {
    final records = _db.rowRecords;
    batch.insertRecords(
      records,
      [records.id, records.sheetId, records.position, records.height],
      [
        for (final (:row, :sheetId, :position) in placedRows)
          [row.id.value, sheetId.value, position, row.height],
      ],
    );
  }

  void _insertCellsAndStylesOf(Batch batch, List<SheetRow> rows) {
    final cells = _db.cellRecords;
    batch.insertRecords(
      cells,
      [cells.rowId, cells.columnId, cells.value],
      [
        for (final row in rows)
          for (final MapEntry(key: columnId, :value) in row.cells.entries)
            [row.id.value, columnId.value, encodeCellValue(value)],
      ],
    );
    final styles = _db.cellStyleRecords;
    batch.insertRecords(
      styles,
      [styles.rowId, styles.columnId, styles.style],
      [
        for (final row in rows)
          for (final MapEntry(key: columnId, value: style)
              in row.styles.entries)
            if (encodeCellStyle(style) case final encoded?)
              [row.id.value, columnId.value, encoded],
      ],
    );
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
