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
  /// A single query: each row comes with each of its cells, in order, then
  /// each style. Joined in a single list, a row with several cells and several
  /// styles would come back once per pair. A row without cell comes back once,
  /// with a null value.
  ///
  /// [sheetIdOfEveryRow] is given when [rowFilter] only keeps rows of that
  /// sheet, whose identifier is then not read once per cell.
  Future<List<SheetRow>> _rowsWhere(
    String rowFilter,
    List<Variable<Object>> variables, {
    SheetId? sheetIdOfEveryRow,
  }) async {
    final results = await _db
        .customSelect(
          'SELECT 0 AS kind, "rows".id AS row_id, '
          '${sheetIdOfEveryRow == null ? '"rows".sheet_id' : 'NULL'} '
          'AS sheet_id, "rows".position, "rows".height, cells.column_id, '
          'cells.value AS content '
          'FROM "rows" LEFT JOIN cells ON cells.row_id = "rows".id '
          'WHERE $rowFilter '
          'UNION ALL '
          'SELECT 1, cell_styles.row_id, NULL, NULL, NULL, '
          'cell_styles.column_id, cell_styles.style '
          'FROM cell_styles JOIN "rows" ON "rows".id = cell_styles.row_id '
          'WHERE $rowFilter '
          'ORDER BY kind, position',
          variables: variables,
          readsFrom: {_db.rowRecords, _db.cellRecords, _db.cellStyleRecords},
        )
        .get();
    final rows = <String, ({SheetId sheetId, int position, double? height})>{};
    final cells = <String, Map<ColumnId, CellValue>>{};
    final styles = <String, Map<ColumnId, CellStyle>>{};
    for (final result in results) {
      final rowId = result.read<String>('row_id');
      final columnId = result.readNullable<String>('column_id');
      final content = result.readNullable<String>('content');
      if (result.read<int>('kind') == 1) {
        final style = decodeCellStyle(content);
        if (!style.isEmpty) styles[rowId]?[ColumnId(columnId!)] = style;
        continue;
      }
      if (!rows.containsKey(rowId)) {
        rows[rowId] = (
          sheetId:
              sheetIdOfEveryRow ?? SheetId(result.read<String>('sheet_id')),
          position: result.read<int>('position'),
          height: result.readNullable<double>('height'),
        );
        cells[rowId] = {};
        styles[rowId] = {};
      }
      if (columnId == null || content == null) continue;
      final value = decodeCellValue(content);
      if (value != null) cells[rowId]![ColumnId(columnId)] = value;
    }
    return [
      for (final MapEntry(key: id, value: row) in rows.entries)
        SheetRow(
          id: RowId(id),
          sheetId: row.sheetId,
          position: row.position,
          height: row.height,
          cells: cells[id]!,
          styles: styles[id]!,
        ),
    ];
  }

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
