import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:excellium_core/excellium_core.dart';

import 'cell_codec.dart';
import 'database.dart';

/// Each sheet has its table, `sheet_<sheet id>`: a row of the table per row of
/// the sheet, and a column of the table per column of the sheet, named after
/// the identifier of the column, so that renaming a column writes nothing. See
/// `docs/spec/stockage-une-table-par-feuille.md`.
///
/// A cell keeps its value in the form SQLite holds natively, which
/// [ColumnStorage] describes. The store also accepts a value that does not fit
/// the type of its column, or a cell whose column belongs to another sheet:
/// such a value is kept in the `stray_cells` of its row, a JSON object (column
/// identifier → value encoded by `cell_codec.dart`).
///
/// The styles of the cells of a row are in its `styles`, a JSON object (column
/// identifier → style encoded by `cell_codec.dart`).
///
/// The tables are created and changed in SQL, outside the description of the
/// database by Drift, and without foreign keys: the history of the workbook
/// undoes deletions, which cascading deletions would bypass.

/// SQLite takes up to this many parameters in a statement from its version
/// 3.32; `DROP COLUMN` needs its version 3.35 anyway.
const _parametersPerStatement = 32766;

String quoted(String identifier) => '"${identifier.replaceAll('"', '""')}"';

String sheetTableOf(SheetId sheetId) => quoted('sheet_${sheetId.value}');

/// The JSON path of the entry of the column in the `styles` and the
/// `stray_cells` of a row.
String jsonPathOf(ColumnId columnId) => '\$."${columnId.value}"';

/// How the cells of a column are kept in the table of their sheet.
enum ColumnStorage {
  text,

  /// Also Percent and Quantity columns.
  number,

  /// `YYYY-MM-DD`.
  date,

  /// Two columns, `_start` and `_end`: `YYYY-MM-DD` without time,
  /// `YYYY-MM-DDTHH:MM` with.
  event,

  /// In microseconds.
  duration,

  /// 1 for checked, 0 for unchecked.
  boolean,

  /// The identifier of the category.
  singleCategory,

  /// A JSON array of the identifiers of the categories, sorted.
  multiCategory,

  /// The identifier of the row, indexed.
  oneReference,

  /// No column in the table of the sheet: a link table, `link_<column id>`,
  /// holds a row per row the cell points to.
  manyReferences,

  /// Computed: nothing is kept.
  formula;

  static ColumnStorage of(ColumnType type, Cardinality cardinality) =>
      switch (type) {
        ColumnType.text => text,
        ColumnType.number ||
        ColumnType.percent ||
        ColumnType.quantity => number,
        ColumnType.date => date,
        ColumnType.event => event,
        ColumnType.duration => duration,
        ColumnType.boolean => boolean,
        ColumnType.singleCategory => singleCategory,
        ColumnType.multiCategory => multiCategory,
        ColumnType.reference =>
          cardinality == Cardinality.many ? manyReferences : oneReference,
        ColumnType.formula => formula,
      };
}

/// What the table of a sheet keeps of one of its columns.
final class StoredColumn {
  const StoredColumn(this.id, this.sheetId, this.storage);

  StoredColumn.of(ColumnDef column)
    : this(
        column.id,
        column.sheetId,
        ColumnStorage.of(
          column.type,
          column.reference?.cardinality ?? Cardinality.one,
        ),
      );

  /// From the fields of the `columns` table.
  factory StoredColumn.fromRecord({
    required String id,
    required String sheetId,
    required String type,
    required String? reference,
  }) {
    final columnType = decodeColumnType(type);
    return StoredColumn(
      ColumnId(id),
      SheetId(sheetId),
      ColumnStorage.of(
        columnType,
        columnType == ColumnType.reference && reference != null
            ? decodeReferenceConfig(reference).cardinality
            : Cardinality.one,
      ),
    );
  }

  final ColumnId id;
  final SheetId sheetId;
  final ColumnStorage storage;

  String get sheetTable => sheetTableOf(sheetId);

  String get linkTable => quoted('link_${id.value}');

  /// Its columns in the table of its sheet, quoted.
  List<String> get sqlColumns => switch (storage) {
    ColumnStorage.event => [
      quoted('c_${id.value}_start'),
      quoted('c_${id.value}_end'),
    ],
    ColumnStorage.manyReferences || ColumnStorage.formula => const [],
    _ => [quoted('c_${id.value}')],
  };

  String get _referenceIndex => quoted('c_${id.value}_index');

  /// What reads the values [valueFrom] takes, in a query on the table of the
  /// sheet named `t`.
  List<String> get readExpressions => switch (storage) {
    ColumnStorage.manyReferences => [
      '(SELECT json_group_array(target_id) FROM $linkTable '
          'WHERE row_id = t.id)',
    ],
    _ => [for (final column in sqlColumns) 't.$column'],
  };

  /// True for a row of the table named `t` whose cell holds a value in its
  /// own form, rather than among the stray cells.
  String get holdsAValueInItsOwnForm => switch (storage) {
    ColumnStorage.manyReferences =>
      'EXISTS (SELECT 1 FROM $linkTable WHERE row_id = t.id)',
    ColumnStorage.formula => '0',
    _ => [
      for (final column in sqlColumns) 't.$column IS NOT NULL',
    ].join(' OR '),
  };

  List<String> get creatingStatements => [
    for (final column in sqlColumns)
      'ALTER TABLE $sheetTable ADD COLUMN $column',
    ..._creatingIndexOrLinkTable,
  ];

  /// The stray cells and the styles of its cells are left in place.
  List<String> get droppingStatements => [
    ..._droppingIndexOrLinkTable,
    for (final column in sqlColumns)
      'ALTER TABLE $sheetTable DROP COLUMN $column',
  ];

  /// Keeps the columns both storages have, with what they hold: dropping a
  /// column rewrites the whole table.
  List<String> storageChangingTo(StoredColumn changed) {
    final kept = {...sqlColumns}.intersection({...changed.sqlColumns});
    return [
      ..._droppingIndexOrLinkTable,
      for (final column in sqlColumns)
        if (!kept.contains(column))
          'ALTER TABLE $sheetTable DROP COLUMN $column',
      for (final column in changed.sqlColumns)
        if (!kept.contains(column))
          'ALTER TABLE ${changed.sheetTable} ADD COLUMN $column',
      ...changed._creatingIndexOrLinkTable,
    ];
  }

  List<String> get _creatingIndexOrLinkTable => switch (storage) {
    ColumnStorage.oneReference => [
      'CREATE INDEX $_referenceIndex ON $sheetTable (${sqlColumns.single})',
    ],
    ColumnStorage.manyReferences => [
      'CREATE TABLE $linkTable (row_id TEXT NOT NULL, '
          'target_id TEXT NOT NULL, PRIMARY KEY (row_id, target_id)) '
          'WITHOUT ROWID',
      'CREATE INDEX ${quoted('link_${id.value}_target')} '
          'ON $linkTable (target_id)',
    ],
    _ => const [],
  };

  /// First: SQLite refuses to drop an indexed column.
  List<String> get _droppingIndexOrLinkTable => switch (storage) {
    ColumnStorage.oneReference => ['DROP INDEX IF EXISTS $_referenceIndex'],
    ColumnStorage.manyReferences => ['DROP TABLE IF EXISTS $linkTable'],
    _ => const [],
  };

  /// The values of [sqlColumns] that keep [value], or for
  /// [ColumnStorage.manyReferences] the identifiers of the rows it points to.
  /// `null` when [value] does not fit: it is then one of the stray cells of
  /// its row.
  List<Object>? storedFormOf(CellValue value) => switch ((storage, value)) {
    (ColumnStorage.text, TextValue(:final text)) => [text],
    // SQLite would keep NaN as NULL, an empty cell.
    (ColumnStorage.number, NumberValue(:final number)) when !number.isNaN => [
      number,
    ],
    (ColumnStorage.date, DateValue(:final iso)) => [iso],
    (ColumnStorage.event, EventValue(:final iso)) => iso.split('/'),
    (ColumnStorage.duration, DurationValue(:final duration)) => [
      duration.inMicroseconds,
    ],
    (ColumnStorage.boolean, BoolValue(:final value)) => [if (value) 1 else 0],
    (ColumnStorage.singleCategory, CategoryValue(categoryIds: [final id])) => [
      id,
    ],
    (ColumnStorage.multiCategory, CategoryValue(:final categoryIds))
        when categoryIds.isNotEmpty =>
      [jsonEncode(categoryIds)],
    (ColumnStorage.oneReference, ReferenceValue(rowIds: [final id])) => [
      id.value,
    ],
    (ColumnStorage.manyReferences, ReferenceValue(:final rowIds))
        when rowIds.isNotEmpty =>
      [for (final id in rowIds) id.value],
    _ => null,
  };

  /// [read] holds what [readExpressions] read. A value of another form, which
  /// SQLite or another version may have left, counts as missing rather than
  /// failing the reading of the whole sheet.
  CellValue? valueFrom(List<Object?> read) => switch ((storage, read)) {
    (ColumnStorage.text, [final String text]) => TextValue(text),
    (ColumnStorage.number, [final num number]) => NumberValue(
      number.toDouble(),
    ),
    (ColumnStorage.date, [final String iso]) => DateValue.tryParseIso(iso),
    (ColumnStorage.event, [final String start, final String end]) =>
      EventValue.tryParseIso('$start/$end'),
    (ColumnStorage.duration, [final int microseconds]) => DurationValue(
      Duration(microseconds: microseconds),
    ),
    (ColumnStorage.boolean, [final int flag]) => BoolValue(flag != 0),
    (ColumnStorage.singleCategory, [final String id]) => CategoryValue.single(
      id,
    ),
    (ColumnStorage.multiCategory, [final String json]) => switch (_stringsIn(
      json,
    )) {
      final ids? => CategoryValue(ids),
      null => null,
    },
    (ColumnStorage.oneReference, [final String id]) => ReferenceValue([
      RowId(id),
    ]),
    (ColumnStorage.manyReferences, [final String json]) => switch (_stringsIn(
      json,
    )) {
      final ids? => ReferenceValue(ids.map(RowId.new)),
      null => null,
    },
    _ => null,
  };

  /// `null` unless [json] is an array that holds at least one string.
  static List<String>? _stringsIn(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is! List<Object?>) return null;
      final strings = decoded.whereType<String>().toList();
      return strings.isEmpty ? null : strings;
    } on FormatException {
      return null;
    }
  }
}

/// Creates, drops and writes the tables of the sheets.
final class SheetTables {
  SheetTables(this._db);

  final ExcelliumDatabase _db;

  Future<void> createTableOf(SheetId sheetId) async {
    final table = sheetTableOf(sheetId);
    await _db.customStatement(
      'CREATE TABLE $table (id TEXT NOT NULL PRIMARY KEY, '
      'position INTEGER NOT NULL, height REAL, styles TEXT, '
      'stray_cells TEXT)',
    );
    await _db.customStatement(
      'CREATE INDEX ${quoted('sheet_${sheetId.value}_position')} '
      'ON $table (position)',
    );
  }

  /// With the link tables of its columns. To call before the sheet is deleted
  /// from the `sheets` table, whose columns go with it.
  Future<void> dropTableOf(SheetId sheetId) async {
    for (final column in await columnsOf(sheetId) ?? const <StoredColumn>[]) {
      if (column.storage == ColumnStorage.manyReferences) {
        await _run(column.droppingStatements);
      }
    }
    await _db.customStatement('DROP TABLE IF EXISTS ${sheetTableOf(sheetId)}');
  }

  Future<void> addStorageOf(StoredColumn column) =>
      _run(column.creatingStatements);

  Future<void> dropStorageOf(StoredColumn column) =>
      _run(column.droppingStatements);

  /// The values the storage keeps are left as they were: the caller writes
  /// them again in their new form.
  Future<void> changeStorage(StoredColumn before, StoredColumn after) =>
      _run(before.storageChangingTo(after));

  Future<void> _run(List<String> statements) async {
    for (final statement in statements) {
      await _db.customStatement(statement);
    }
  }

  /// Removes its stray cells and the styles of its cells from every sheet.
  /// Returns the rows of the sheets other than [sheetIdOfTheColumn] that
  /// lost one.
  Future<Set<RowId>> forgetStrayCellsAndStylesOf(
    ColumnId columnId, {
    required SheetId sheetIdOfTheColumn,
  }) async {
    final rowIdsOfOtherSheets = <RowId>{};
    for (final sheetId in await _sheetIds()) {
      final changed = await _db
          .customWriteReturning(
            'UPDATE ${sheetTableOf(sheetId)} SET '
            "stray_cells = nullif(json_remove(stray_cells, ?1), '{}'), "
            "styles = nullif(json_remove(styles, ?1), '{}') "
            'WHERE json_type(stray_cells, ?1) IS NOT NULL '
            'OR json_type(styles, ?1) IS NOT NULL RETURNING id',
            variables: [Variable.withString(jsonPathOf(columnId))],
          )
          .then((rows) => [for (final row in rows) row.read<String>('id')]);
      if (sheetId != sheetIdOfTheColumn) {
        rowIdsOfOtherSheets.addAll(changed.map(RowId.new));
      }
    }
    return rowIdsOfOtherSheets;
  }

  Future<List<SheetId>> _sheetIds() async => [
    for (final result
        in await _db
            .customSelect(
              'SELECT id FROM sheets ORDER BY position',
              readsFrom: {_db.sheetRecords},
            )
            .get())
      SheetId(result.read<String>('id')),
  ];

  /// In their order; `null` if the sheet does not exist.
  Future<List<StoredColumn>?> columnsOf(SheetId sheetId) async {
    final results = await _db
        .customSelect(
          'SELECT c.id, c.type, c.reference FROM sheets s '
          'LEFT JOIN "columns" c ON c.sheet_id = s.id '
          'WHERE s.id = ?1 ORDER BY c.position',
          variables: [Variable.withString(sheetId.value)],
          readsFrom: {_db.sheetRecords, _db.columnRecords},
        )
        .get();
    if (results.isEmpty) return null;
    return [
      for (final result in results)
        if (result.readNullable<String>('id') case final id?)
          StoredColumn.fromRecord(
            id: id,
            sheetId: sheetId.value,
            type: result.read<String>('type'),
            reference: result.readNullable<String>('reference'),
          ),
    ];
  }

  /// Every sheet, even without any column.
  Future<Map<SheetId, List<StoredColumn>>> columnsOfEverySheet() async {
    final results = await _db
        .customSelect(
          'SELECT s.id AS sheet_id, c.id, c.type, c.reference FROM sheets s '
          'LEFT JOIN "columns" c ON c.sheet_id = s.id '
          'ORDER BY s.position, c.position',
          readsFrom: {_db.sheetRecords, _db.columnRecords},
        )
        .get();
    final columnsBySheet = <SheetId, List<StoredColumn>>{};
    for (final result in results) {
      final sheetId = result.read<String>('sheet_id');
      final columns = columnsBySheet[SheetId(sheetId)] ??= [];
      if (result.readNullable<String>('id') case final id?) {
        columns.add(
          StoredColumn.fromRecord(
            id: id,
            sheetId: sheetId,
            type: result.read<String>('type'),
            reference: result.readNullable<String>('reference'),
          ),
        );
      }
    }
    return columnsBySheet;
  }

  Future<StoredColumn?> column(ColumnId columnId) async {
    final result = await _db
        .customSelect(
          'SELECT id, sheet_id, type, reference FROM "columns" WHERE id = ?1',
          variables: [Variable.withString(columnId.value)],
          readsFrom: {_db.columnRecords},
        )
        .getSingleOrNull();
    if (result == null) return null;
    return StoredColumn.fromRecord(
      id: result.read<String>('id'),
      sheetId: result.read<String>('sheet_id'),
      type: result.read<String>('type'),
      reference: result.readNullable<String>('reference'),
    );
  }

  /// The sheet of each of [rowIds] that exists.
  Future<Map<RowId, SheetId>> sheetIdsOf(Iterable<RowId> rowIds) async {
    final sheetIds = await _sheetIds();
    if (sheetIds.isEmpty || rowIds.isEmpty) return const {};
    final results = await _db
        .customSelect(
          [
            for (final (index, sheetId) in sheetIds.indexed)
              'SELECT ?${index + 2} AS sheet_id, id '
                  'FROM ${sheetTableOf(sheetId)} '
                  'WHERE id IN (SELECT value FROM json_each(?1))',
          ].join(' UNION ALL '),
          variables: [
            Variable.withString(_jsonOf(rowIds)),
            for (final sheetId in sheetIds) Variable.withString(sheetId.value),
          ],
        )
        .get();
    return {
      for (final result in results)
        RowId(result.read<String>('id')): SheetId(
          result.read<String>('sheet_id'),
        ),
    };
  }

  /// Those of [rowIds] that are rows of the sheet.
  Future<Set<RowId>> _rowIdsOfSheetAmong(
    SheetId sheetId,
    Iterable<RowId> rowIds,
  ) async => {
    for (final result
        in await _db
            .customSelect(
              'SELECT id FROM ${sheetTableOf(sheetId)} '
              'WHERE id IN (SELECT value FROM json_each(?1))',
              variables: [Variable.withString(_jsonOf(rowIds))],
            )
            .get())
      RowId(result.read<String>('id')),
  };

  /// Writes [values] in the column, `null` emptying a cell. Returns the rows
  /// found in another sheet than that of the column, which keep the value
  /// among their stray cells. A row that does not exist is left out.
  Future<Set<RowId>> writeCells(
    StoredColumn column,
    Map<RowId, CellValue?> values,
  ) async {
    if (values.isEmpty) return const {};
    final storedForms = {
      for (final MapEntry(key: rowId, :value) in values.entries)
        rowId: value == null ? null : column.storedFormOf(value),
    };
    final linksAreKept = column.storage == ColumnStorage.manyReferences;
    if (linksAreKept) {
      await _db.customUpdate(
        'DELETE FROM ${column.linkTable} '
        'WHERE row_id IN (SELECT value FROM json_each(?1))',
        variables: [Variable.withString(_jsonOf(values.keys))],
      );
    }
    final width = column.sqlColumns.length;
    final settings = [
      for (final (index, sqlColumn) in column.sqlColumns.indexed)
        '$sqlColumn = written.v$index',
      'stray_cells = ${_mergedInto('t.stray_cells', 'written.stray')}',
    ];
    var rowsOfTheSheet = 0;
    for (final (:values, :arguments) in _inStatements([
      for (final MapEntry(key: rowId, :value) in values.entries)
        [
          rowId.value,
          if (storedForms[rowId] == null && value != null)
            encodeCellValue(value)
          else
            null,
          for (var index = 0; index < width; index++)
            storedForms[rowId]?[index],
        ],
    ], firstParameter: 2)) {
      rowsOfTheSheet += await _db.customUpdate(
        'WITH written(id, stray'
        '${[for (var index = 0; index < width; index++) ', v$index'].join()}) '
        'AS (VALUES $values) '
        'UPDATE ${column.sheetTable} AS t SET ${settings.join(', ')} '
        'FROM written WHERE t.id = written.id',
        variables: [
          Variable.withString(jsonPathOf(column.id)),
          ..._variablesOf(arguments),
        ],
      );
    }
    final rowIdsOfTheSheet = rowsOfTheSheet == values.length
        ? values.keys.toSet()
        : await _rowIdsOfSheetAmong(column.sheetId, values.keys);
    if (linksAreKept) {
      await _insertLinks(column, {
        for (final rowId in rowIdsOfTheSheet) rowId: ?storedForms[rowId],
      });
    }
    if (rowIdsOfTheSheet.length == values.length) return const {};
    return writeStrayCells(column.id, {
      for (final MapEntry(key: rowId, :value) in values.entries)
        if (!rowIdsOfTheSheet.contains(rowId)) rowId: value,
    });
  }

  Future<void> _insertLinks(
    StoredColumn column,
    Map<RowId, List<Object>> targetsByRow,
  ) async {
    for (final (:values, :arguments) in _inStatements([
      for (final MapEntry(key: rowId, value: targets) in targetsByRow.entries)
        for (final target in targets) [rowId.value, target],
    ])) {
      await _db.customStatement(
        'INSERT INTO ${column.linkTable} (row_id, target_id) VALUES $values',
        arguments,
      );
    }
  }

  /// Writes [values] among the stray cells of their rows, whatever their
  /// sheet: for a column that does not exist, or a row of another sheet than
  /// that of its column. Returns the rows that exist.
  Future<Set<RowId>> writeStrayCells(
    ColumnId columnId,
    Map<RowId, CellValue?> values,
  ) => _writeJsonEntries('stray_cells', columnId, {
    for (final MapEntry(key: rowId, :value) in values.entries)
      rowId: value == null ? null : encodeCellValue(value),
  });

  /// Writes the styles, already encoded, of the cells of the column; `null`
  /// removes the style of a cell. Returns the rows found in another sheet than
  /// [sheetIdOfTheColumn], or all of them when it is `null`.
  Future<Set<RowId>> writeStyles(
    ColumnId columnId,
    Map<RowId, String?> encodedStyles, {
    required SheetId? sheetIdOfTheColumn,
  }) async {
    if (encodedStyles.isEmpty) return const {};
    if (sheetIdOfTheColumn == null) {
      return _writeJsonEntries('styles', columnId, encodedStyles);
    }
    final written = await _writeJsonEntriesInSheet(
      sheetIdOfTheColumn,
      'styles',
      columnId,
      encodedStyles,
    );
    if (written == encodedStyles.length) return const {};
    final rowIdsOfTheSheet = await _rowIdsOfSheetAmong(
      sheetIdOfTheColumn,
      encodedStyles.keys,
    );
    return _writeJsonEntries('styles', columnId, {
      for (final MapEntry(key: rowId, value: style) in encodedStyles.entries)
        if (!rowIdsOfTheSheet.contains(rowId)) rowId: style,
    });
  }

  /// In the JSON object [jsonColumn] of each row, wherever it is.
  Future<Set<RowId>> _writeJsonEntries(
    String jsonColumn,
    ColumnId columnId,
    Map<RowId, String?> entries,
  ) async {
    if (entries.isEmpty) return const {};
    final sheetIds = await sheetIdsOf(entries.keys);
    final rowIdsBySheet = <SheetId, List<RowId>>{};
    for (final MapEntry(key: rowId, value: sheetId) in sheetIds.entries) {
      (rowIdsBySheet[sheetId] ??= []).add(rowId);
    }
    for (final MapEntry(key: sheetId, value: rowIds) in rowIdsBySheet.entries) {
      await _writeJsonEntriesInSheet(sheetId, jsonColumn, columnId, {
        for (final rowId in rowIds) rowId: entries[rowId],
      });
    }
    return sheetIds.keys.toSet();
  }

  /// Returns the number of rows of the sheet among those of [entries].
  Future<int> _writeJsonEntriesInSheet(
    SheetId sheetId,
    String jsonColumn,
    ColumnId columnId,
    Map<RowId, String?> entries,
  ) async {
    var rowsOfTheSheet = 0;
    for (final (:values, :arguments) in _inStatements([
      for (final MapEntry(key: rowId, value: entry) in entries.entries)
        [rowId.value, entry],
    ], firstParameter: 2)) {
      rowsOfTheSheet += await _db.customUpdate(
        'WITH written(id, entry) AS (VALUES $values) '
        'UPDATE ${sheetTableOf(sheetId)} AS t SET $jsonColumn = '
        '${_mergedInto('t.$jsonColumn', 'written.entry')} '
        'FROM written WHERE t.id = written.id',
        variables: [
          Variable.withString(jsonPathOf(columnId)),
          ..._variablesOf(arguments),
        ],
      );
    }
    return rowsOfTheSheet;
  }

  /// The JSON object [object] with [entry], a JSON text, at the path in the
  /// first parameter, or without anything there when [entry] is `NULL`; `NULL`
  /// rather than an empty object.
  static String _mergedInto(String object, String entry) =>
      'CASE WHEN $entry IS NULL '
      "THEN nullif(json_remove($object, ?1), '{}') "
      "ELSE json_set(coalesce($object, '{}'), ?1, json($entry)) END";

  /// Inserts [rows] at their position, with their cells and styles, in the
  /// table of their sheet. [columns] are those of the sheet.
  Future<void> insertRows(
    SheetId sheetId,
    List<({SheetRow row, int position})> rows,
    List<StoredColumn> columns,
  ) async {
    if (rows.isEmpty) return;
    final columnsById = {for (final column in columns) column.id: column};
    final sqlColumns = [for (final column in columns) ...column.sqlColumns];
    final links = <StoredColumn, Map<RowId, List<Object>>>{};
    final records = <List<Object?>>[];
    for (final (:row, :position) in rows) {
      final sqlValues = <ColumnId, List<Object>>{};
      final strayCells = <String, Object?>{};
      for (final MapEntry(key: columnId, :value) in row.cells.entries) {
        final column = columnsById[columnId];
        final storedForm = column?.storedFormOf(value);
        if (column == null || storedForm == null) {
          strayCells[columnId.value] = jsonDecode(encodeCellValue(value));
        } else if (column.storage == ColumnStorage.manyReferences) {
          (links[column] ??= {})[row.id] = storedForm;
        } else {
          sqlValues[columnId] = storedForm;
        }
      }
      final styles = {
        for (final MapEntry(key: columnId, value: style) in row.styles.entries)
          if (encodeCellStyle(style) case final encoded?)
            columnId.value: jsonDecode(encoded),
      };
      records.add([
        row.id.value,
        position,
        row.height,
        if (styles.isEmpty) null else jsonEncode(styles),
        if (strayCells.isEmpty) null else jsonEncode(strayCells),
        for (final column in columns)
          for (var index = 0; index < column.sqlColumns.length; index++)
            sqlValues[column.id]?[index],
      ]);
    }
    final insertedColumns = [
      'id',
      'position',
      'height',
      'styles',
      'stray_cells',
      ...sqlColumns,
    ].join(', ');
    for (final (:values, :arguments) in _inStatements(records)) {
      await _db.customStatement(
        'INSERT INTO ${sheetTableOf(sheetId)} ($insertedColumns) '
        'VALUES $values',
        arguments,
      );
    }
    for (final MapEntry(key: column, value: targetsByRow) in links.entries) {
      await _insertLinks(column, targetsByRow);
    }
  }

  /// Deletes those of [rowIds] that are rows of the sheet, and their links.
  /// Returns how many there were.
  Future<int> deleteRowsOfSheet(
    SheetId sheetId,
    List<StoredColumn> columns,
    Iterable<RowId> rowIds,
  ) async {
    final rowIdsAsJson = Variable.withString(_jsonOf(rowIds));
    final deleted = await _db.customUpdate(
      'DELETE FROM ${sheetTableOf(sheetId)} '
      'WHERE id IN (SELECT value FROM json_each(?1))',
      variables: [rowIdsAsJson],
    );
    if (deleted == 0) return 0;
    for (final column in columns) {
      if (column.storage != ColumnStorage.manyReferences) continue;
      await _db.customUpdate(
        'DELETE FROM ${column.linkTable} '
        'WHERE row_id IN (SELECT value FROM json_each(?1))',
        variables: [rowIdsAsJson],
      );
    }
    return deleted;
  }

  /// The filled cells of the column, in the rows of its sheet: a cell of a
  /// column of another sheet, which the workbook never writes, is left out.
  Future<Map<RowId, CellValue>> cellsOf(StoredColumn column) async {
    final results = await _db
        .customSelect(
          'SELECT t.id AS id, CASE WHEN json_valid(t.stray_cells) '
          'THEN json_extract(t.stray_cells, ?1) END AS stray'
          '${[for (final (index, expression) in column.readExpressions.indexed) ', $expression AS v$index'].join()} '
          'FROM ${column.sheetTable} AS t '
          'WHERE ${column.holdsAValueInItsOwnForm} '
          'OR (json_valid(t.stray_cells) '
          'AND json_type(t.stray_cells, ?1) IS NOT NULL)',
          variables: [Variable.withString(jsonPathOf(column.id))],
        )
        .get();
    return {
      for (final result in results)
        RowId(result.read<String>('id')):
            ?column.valueFrom([
              for (
                var index = 0;
                index < column.readExpressions.length;
                index++
              )
                result.data['v$index'],
            ]) ??
            switch (result.data['stray']) {
              final String stray => decodeCellValue(stray),
              _ => null,
            },
    };
  }

  /// The cells of the column that have a style, in the rows of its sheet.
  Future<Map<RowId, CellStyle>> stylesOf(StoredColumn column) async {
    final results = await _db
        .customSelect(
          'SELECT id, json_extract(styles, ?1) AS style '
          'FROM ${column.sheetTable} '
          'WHERE CASE WHEN json_valid(styles) '
          'THEN json_type(styles, ?1) IS NOT NULL END',
          variables: [Variable.withString(jsonPathOf(column.id))],
        )
        .get();
    return {
      for (final result in results)
        if (decodeCellStyle(result.data['style'] as String?) case final style
            when !style.isEmpty)
          RowId(result.read<String>('id')): style,
    };
  }

  /// Read from the index on the positions, where a count would go through
  /// every row: adding the rows of a workbook one by one would take a time
  /// that grows with the square of their number.
  Future<int> nextPositionIn(SheetId sheetId) async {
    final last = await _db
        .customSelect(
          'SELECT max(position) AS last FROM ${sheetTableOf(sheetId)}',
        )
        .getSingle();
    return (last.readNullable<int>('last') ?? -1) + 1;
  }

  Future<void> setPositions(SheetId sheetId, Map<RowId, int> positions) async {
    for (final (:values, :arguments) in _inStatements([
      for (final MapEntry(key: rowId, :value) in positions.entries)
        [rowId.value, value],
    ])) {
      await _db.customStatement(
        'WITH placed(id, position) AS (VALUES $values) '
        'UPDATE ${sheetTableOf(sheetId)} AS t SET position = placed.position '
        'FROM placed WHERE t.id = placed.id',
        arguments,
      );
    }
  }

  static String _jsonOf(Iterable<RowId> rowIds) =>
      jsonEncode([for (final rowId in rowIds) rowId.value]);

  /// [records] in groups that each fit a statement, with the parameters that
  /// give their values from [firstParameter]: `(?2, ?3), (?4, ?5)`.
  static Iterable<({String values, List<Object?> arguments})> _inStatements(
    List<List<Object?>> records, {
    int firstParameter = 1,
  }) sync* {
    if (records.isEmpty) return;
    final width = records.first.length;
    final recordsPerStatement =
        (_parametersPerStatement - firstParameter + 1) ~/ width;
    for (var start = 0; start < records.length; start += recordsPerStatement) {
      final group = records.skip(start).take(recordsPerStatement).toList();
      var parameter = firstParameter;
      yield (
        values: [
          for (final _ in group)
            '(${[for (var index = 0; index < width; index++) '?${parameter++}'].join(', ')})',
        ].join(', '),
        arguments: [for (final record in group) ...record],
      );
    }
  }

  static List<Variable<Object>> _variablesOf(List<Object?> arguments) => [
    for (final argument in arguments) Variable<Object>(argument),
  ];
}
