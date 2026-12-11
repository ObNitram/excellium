import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:excellium_core/excellium_core.dart';

import 'cell_codec.dart';
import 'database.dart';
import 'sheet_tables.dart';

/// Each row comes back with its cells and styles, read from the table of its
/// sheet.
final class RowReads {
  RowReads(this._db, this._tables);

  final ExcelliumDatabase _db;
  final SheetTables _tables;

  /// What [_rowFrom] reads, in a query on the table of the sheet named `t`:
  /// the values of [columns] come as `v0`, `v1`… [width] pads them with
  /// `NULL` up to the values of the widest sheet, for a `UNION ALL`.
  static String _selectedOf(List<StoredColumn> columns, {int? width}) {
    final expressions = [
      for (final column in columns) ...column.readExpressions,
    ];
    return [
      't.id AS id',
      't.position AS position',
      't.height AS height',
      't.styles AS styles',
      't.stray_cells AS stray_cells',
      for (var index = 0; index < (width ?? expressions.length); index++)
        '${index < expressions.length ? expressions[index] : 'NULL'} '
            'AS v$index',
    ].join(', ');
  }

  static int _widthOf(List<StoredColumn> columns) =>
      [for (final column in columns) ...column.readExpressions].length;

  /// A value or a style that cannot be read counts as missing, rather than
  /// failing the reading of the whole sheet.
  static SheetRow _rowFrom(
    QueryRow result,
    SheetId sheetId,
    List<StoredColumn> columns,
  ) {
    final data = result.data;
    final cells = <ColumnId, CellValue>{
      for (final MapEntry(key: columnId, :value) in _decodedObject(
        data['stray_cells'],
      ).entries)
        ColumnId(columnId): ?cellValueFromDecodedJson(value),
    };
    var index = 0;
    for (final column in columns) {
      final read = [
        for (final _ in column.readExpressions) data['v${index++}'],
      ];
      if (column.valueFrom(read) case final value?) cells[column.id] = value;
    }
    return SheetRow(
      id: RowId(result.read<String>('id')),
      sheetId: sheetId,
      position: result.read<int>('position'),
      height: result.readNullable<double>('height'),
      cells: cells,
      styles: {
        for (final MapEntry(key: columnId, :value) in _decodedObject(
          data['styles'],
        ).entries)
          if (cellStyleFromDecodedJson(value) case final style
              when !style.isEmpty)
            ColumnId(columnId): style,
      },
    );
  }

  static Map<String, Object?> _decodedObject(Object? json) {
    if (json is! String) return const {};
    try {
      return switch (jsonDecode(json)) {
        final Map<String, Object?> object => object,
        _ => const {},
      };
    } on FormatException {
      return const {};
    }
  }

  static String _jsonOf(Iterable<RowId> rowIds) =>
      jsonEncode([for (final rowId in rowIds.toSet()) rowId.value]);

  Future<List<SheetRow>> _rowsOfSheetWhere(
    SheetId sheetId,
    String rowFilter,
    List<Variable<Object>> variables,
  ) async {
    final columns = await _tables.columnsOf(sheetId);
    if (columns == null) return const [];
    final results = await _db
        .customSelect(
          'SELECT ${_selectedOf(columns)} FROM ${sheetTableOf(sheetId)} AS t '
          '$rowFilter ORDER BY t.position',
          variables: variables,
        )
        .get();
    return [for (final result in results) _rowFrom(result, sheetId, columns)];
  }

  /// Sorted by position; none for a sheet that does not exist.
  Future<List<SheetRow>> everyRowOf(SheetId sheetId) =>
      _rowsOfSheetWhere(sheetId, '', const []);

  /// Those of [rowIds] that are rows of the sheet, sorted by position; the
  /// others are left out.
  Future<List<SheetRow>> rowsOfSheetAmong(
    SheetId sheetId,
    Iterable<RowId> rowIds,
  ) => _rowsOfSheetWhere(
    sheetId,
    'WHERE t.id IN (SELECT value FROM json_each(?1))',
    [Variable.withString(_jsonOf(rowIds))],
  );

  /// Those of [rowIds] that exist, whatever their sheet, in no particular
  /// order. A single query, whatever the number of sheets: the history reads
  /// the row before every cell it records.
  Future<List<SheetRow>> rowsAmong(Iterable<RowId> rowIds) async {
    if (rowIds.isEmpty) return const [];
    final columnsBySheet = await _tables.columnsOfEverySheet();
    if (columnsBySheet.isEmpty) return const [];
    final sheetIds = columnsBySheet.keys.toList();
    final width = [
      for (final columns in columnsBySheet.values) _widthOf(columns),
    ].reduce((one, other) => one > other ? one : other);
    final results = await _db
        .customSelect(
          [
            for (final (index, sheetId) in sheetIds.indexed)
              'SELECT ?${index + 2} AS sheet_id, '
                  '${_selectedOf(columnsBySheet[sheetId]!, width: width)} '
                  'FROM ${sheetTableOf(sheetId)} AS t '
                  'WHERE t.id IN (SELECT value FROM json_each(?1))',
          ].join(' UNION ALL '),
          variables: [
            Variable.withString(_jsonOf(rowIds)),
            for (final sheetId in sheetIds) Variable.withString(sheetId.value),
          ],
        )
        .get();
    SheetRow rowOf(QueryRow result) {
      final sheetId = SheetId(result.read<String>('sheet_id'));
      return _rowFrom(result, sheetId, columnsBySheet[sheetId]!);
    }

    return [for (final result in results) rowOf(result)];
  }

  /// `null` if it does not exist.
  Future<SheetRow?> row(RowId id) async => (await rowsAmong([id])).firstOrNull;

  /// Without the cells nor the styles: far lighter than the rows themselves.
  /// Empty for a sheet that does not exist.
  Future<List<({RowId id, int position})>> rowOrderOf(SheetId sheetId) async {
    final sheetExists = await _db
        .customSelect(
          'SELECT 1 FROM sheets WHERE id = ?1',
          variables: [Variable.withString(sheetId.value)],
          readsFrom: {_db.sheetRecords},
        )
        .getSingleOrNull();
    if (sheetExists == null) return const [];
    final results = await _db
        .customSelect(
          'SELECT id, position FROM ${sheetTableOf(sheetId)} '
          'ORDER BY position',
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
