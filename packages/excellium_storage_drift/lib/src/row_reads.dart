import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:excellium_core/excellium_core.dart';

import 'cell_codec.dart';
import 'database.dart';

/// Each row comes back with its cells and styles.
final class RowReads {
  RowReads(this._db);

  final ExcelliumDatabase _db;

  /// SQLite limits the number of parameters of a statement.
  static const rowIdsPerStatement = 500;

  /// The rows that [rowFilter] keeps, sorted by position.
  ///
  /// One result per row: SQLite gathers its cells, then its styles, in a JSON
  /// object by column. With one result per cell, a sheet of thirteen columns
  /// gave ten times as many results to read, and to bring back from the
  /// background isolate or the web worker where the database runs.
  ///
  /// A value or a style that is not JSON counts as missing, rather than failing
  /// the reading of the whole sheet.
  ///
  /// [sheetIdOfEveryRow] is given when [rowFilter] only keeps rows of that
  /// sheet, whose identifier is then not read once per row.
  Future<List<SheetRow>> _rowsWhere(
    String rowFilter,
    List<Variable<Object>> variables, {
    SheetId? sheetIdOfEveryRow,
  }) async {
    final results = await _db
        .customSelect(
          'SELECT "rows".id AS row_id, '
          '${sheetIdOfEveryRow == null ? '"rows".sheet_id' : 'NULL'} '
          'AS sheet_id, "rows".position, "rows".height, '
          '(SELECT json_group_object(cells.column_id, '
          'CASE WHEN json_valid(cells.value) THEN json(cells.value) END) '
          'FROM cells WHERE cells.row_id = "rows".id) AS cells, '
          '(SELECT json_group_object(cell_styles.column_id, '
          'CASE WHEN json_valid(cell_styles.style) '
          'THEN json(cell_styles.style) END) '
          'FROM cell_styles WHERE cell_styles.row_id = "rows".id) AS styles '
          'FROM "rows" WHERE $rowFilter ORDER BY "rows".position',
          variables: variables,
          readsFrom: {_db.rowRecords, _db.cellRecords, _db.cellStyleRecords},
        )
        .get();
    return [
      for (final result in results)
        SheetRow(
          id: RowId(result.read<String>('row_id')),
          sheetId:
              sheetIdOfEveryRow ?? SheetId(result.read<String>('sheet_id')),
          position: result.read<int>('position'),
          height: result.readNullable<double>('height'),
          cells: {
            for (final MapEntry(key: columnId, :value) in _decodedObject(
              result.readNullable<String>('cells'),
            ).entries)
              ColumnId(columnId): ?cellValueFromDecodedJson(value),
          },
          styles: {
            for (final MapEntry(key: columnId, :value) in _decodedObject(
              result.readNullable<String>('styles'),
            ).entries)
              if (cellStyleFromDecodedJson(value) case final style
                  when !style.isEmpty)
                ColumnId(columnId): style,
          },
        ),
    ];
  }

  static Map<String, Object?> _decodedObject(String? json) =>
      json == null ? const {} : jsonDecode(json) as Map<String, Object?>;

  static Iterable<List<RowId>> _byGroupsOfOneStatement(
    Iterable<RowId> rowIds,
  ) sync* {
    final distinct = rowIds.toSet().toList();
    for (var start = 0; start < distinct.length; start += rowIdsPerStatement) {
      yield distinct.skip(start).take(rowIdsPerStatement).toList();
    }
  }

  /// `?3, ?4, ?5` for three parameters from the third one.
  static String _parameters(int count, {required int from}) =>
      [for (var index = 0; index < count; index++) '?${from + index}']
          .join(', ');

  /// Sorted by position.
  Future<List<SheetRow>> everyRowOf(SheetId sheetId) => _rowsWhere(
    '"rows".sheet_id = ?1',
    [Variable.withString(sheetId.value)],
    sheetIdOfEveryRow: sheetId,
  );

  /// Those of [rowIds] that are rows of the sheet, sorted by position; the
  /// others are left out.
  Future<List<SheetRow>> rowsOfSheetAmong(
    SheetId sheetId,
    Iterable<RowId> rowIds,
  ) async {
    final found = <SheetRow>[];
    var statements = 0;
    for (final group in _byGroupsOfOneStatement(rowIds)) {
      statements++;
      found.addAll(
        await _rowsWhere(
          '"rows".sheet_id = ?1 '
          'AND "rows".id IN (${_parameters(group.length, from: 2)})',
          [
            Variable.withString(sheetId.value),
            for (final rowId in group) Variable.withString(rowId.value),
          ],
          sheetIdOfEveryRow: sheetId,
        ),
      );
    }
    if (statements > 1) {
      found.sort((one, other) => one.position.compareTo(other.position));
    }
    return found;
  }

  /// Those of [rowIds] that exist, whatever their sheet, in no particular
  /// order.
  Future<List<SheetRow>> rowsAmong(Iterable<RowId> rowIds) async => [
    for (final group in _byGroupsOfOneStatement(rowIds))
      ...await _rowsWhere(
        '"rows".id IN (${_parameters(group.length, from: 1)})',
        [for (final rowId in group) Variable.withString(rowId.value)],
      ),
  ];

  /// `null` if it does not exist. A single query: the history reads the row
  /// before every cell it records.
  Future<SheetRow?> row(RowId id) async => (await rowsAmong([id])).firstOrNull;

  /// Without the cells nor the styles: far lighter than the rows themselves.
  Future<List<({RowId id, int position})>> rowOrderOf(SheetId sheetId) async {
    final results = await _db
        .customSelect(
          'SELECT id, position FROM "rows" WHERE sheet_id = ?1 '
          'ORDER BY position',
          variables: [Variable.withString(sheetId.value)],
          readsFrom: {_db.rowRecords},
        )
        .get();
    return [
      for (final result in results)
        (
          id: RowId(result.read<String>('id')),
          position: result.read<int>('position'),
        ),
    ];
  }
}
