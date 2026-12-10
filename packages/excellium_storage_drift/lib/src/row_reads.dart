import 'package:drift/drift.dart';
import 'package:excellium_core/excellium_core.dart';

import 'cell_codec.dart';
import 'database.dart';

/// The rows come back sorted by position, each with its cells and styles.
final class RowReads {
  RowReads(this._db);

  final ExcelliumDatabase _db;

  /// SQLite limits the number of parameters of a statement.
  static const rowIdsPerStatement = 500;

  /// Each row with each of its cells, in order, then each style: joined in a
  /// single list, a row with several cells and several styles would come back
  /// once per pair. A row without cell comes back once, with a null value.
  /// [rowFilter] narrows the rows of the sheet, which is the parameter `?1`.
  Future<List<SheetRow>> _rowsOfSheet(
    SheetId sheetId, {
    String rowFilter = '',
    List<Variable<Object>> rowFilterVariables = const [],
  }) async => _assemble(
    sheetId,
    await _db
        .customSelect(
          'SELECT 0 AS kind, "rows".id AS row_id, "rows".position, '
          '"rows".height, cells.column_id, cells.value AS content '
          'FROM "rows" LEFT JOIN cells ON cells.row_id = "rows".id '
          'WHERE "rows".sheet_id = ?1 $rowFilter '
          'UNION ALL '
          'SELECT 1, cell_styles.row_id, NULL, NULL, cell_styles.column_id, '
          'cell_styles.style '
          'FROM cell_styles JOIN "rows" ON "rows".id = cell_styles.row_id '
          'WHERE "rows".sheet_id = ?1 $rowFilter '
          'ORDER BY kind, position',
          variables: [
            Variable.withString(sheetId.value),
            ...rowFilterVariables,
          ],
          readsFrom: {_db.rowRecords, _db.cellRecords, _db.cellStyleRecords},
        )
        .get(),
  );

  List<SheetRow> _assemble(SheetId sheetId, List<QueryRow> results) {
    final rows = <String, ({int position, double? height})>{};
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
          sheetId: sheetId,
          position: row.position,
          height: row.height,
          cells: cells[id]!,
          styles: styles[id]!,
        ),
    ];
  }

  Future<List<SheetRow>> everyRowOf(SheetId sheetId) => _rowsOfSheet(sheetId);

  /// Those of [rowIds] that are rows of the sheet; the others are left out.
  Future<List<SheetRow>> rowsOfSheetAmong(
    SheetId sheetId,
    Iterable<RowId> rowIds,
  ) async {
    final found = <SheetRow>[];
    final remaining = rowIds.toList();
    for (var start = 0; start < remaining.length; start += rowIdsPerStatement) {
      final queried = remaining.skip(start).take(rowIdsPerStatement).toList();
      found.addAll(
        await _rowsOfSheet(
          sheetId,
          rowFilter:
              'AND "rows".id IN (${[for (var index = 0; index < queried.length; index++) '?${index + 2}'].join(', ')})',
          rowFilterVariables: [
            for (final rowId in queried) Variable.withString(rowId.value),
          ],
        ),
      );
    }
    if (remaining.length > rowIdsPerStatement) {
      found.sort((one, other) => one.position.compareTo(other.position));
    }
    return found;
  }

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

  /// `null` if it does not exist.
  Future<SheetRow?> row(RowId id) async {
    // A single query, like the rows of a sheet: the history reads the row
    // before every cell it records.
    final results = await _db
        .customSelect(
          'SELECT 0 AS kind, "rows".id AS row_id, "rows".sheet_id, '
          '"rows".position, "rows".height, cells.column_id, '
          'cells.value AS content '
          'FROM "rows" LEFT JOIN cells ON cells.row_id = "rows".id '
          'WHERE "rows".id = ?1 '
          'UNION ALL '
          'SELECT 1, row_id, NULL, NULL, NULL, column_id, style '
          'FROM cell_styles WHERE row_id = ?1 '
          'ORDER BY kind',
          variables: [Variable.withString(id.value)],
          readsFrom: {_db.rowRecords, _db.cellRecords, _db.cellStyleRecords},
        )
        .get();
    if (results.isEmpty || results.first.read<int>('kind') != 0) return null;
    return _assemble(
      SheetId(results.first.read<String>('sheet_id')),
      results,
    ).single;
  }
}
