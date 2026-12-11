import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:excellium_core/excellium_core.dart';

import 'cell_codec.dart';

part 'database.g.dart';

/// Nothing in this file is exported from the package: the rest of the
/// application only sees the interfaces of `excellium_core`.

@DataClassName('SheetRecord')
class SheetRecords extends Table {
  @override
  String get tableName => 'sheets';

  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get position => integer()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('ColumnRecord')
class ColumnRecords extends Table {
  @override
  String get tableName => 'columns';

  TextColumn get id => text()();
  TextColumn get sheetId =>
      text().references(SheetRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get type => text()();
  IntColumn get position => integer()();
  RealColumn get width => real()();

  /// In JSON; `null` unless it is a Reference column.
  TextColumn get reference => text().nullable()();

  /// In JSON; `null` without a style.
  TextColumn get style => text().nullable()();

  /// Defined categories (identifier and name of each), in JSON; `null` without
  /// any.
  TextColumn get options => text().nullable()();

  /// In JSON (category identifier or row id → 32-bit ARGB); `null` without
  /// any.
  TextColumn get pillColors => text().nullable()();

  /// `null` without a formula, or if it is not a Formula column.
  TextColumn get formula => text().nullable()();

  /// Content of the column's cell on group rows.
  TextColumn get groupCalc => text().nullable()();

  /// In JSON (line number → content).
  TextColumn get calcCells => text().nullable()();

  /// Name of the unit (`kilometer`); `null` until a unit is chosen. A column
  /// that is no longer a Quantity column keeps it.
  TextColumn get quantityUnit => text().nullable()();

  /// In JSON; `null` without any constraint.
  TextColumn get constraints => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('ViewRecord')
class ViewRecords extends Table {
  @override
  String get tableName => 'views';

  TextColumn get id => text()();
  TextColumn get sheetId =>
      text().references(SheetRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  IntColumn get position => integer()();

  /// In JSON.
  TextColumn get spec => text()();

  /// At most one view of a sheet is its default view.
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Kept beside the workbook: the snapshots of the store leave this table
/// alone.
@DataClassName('AssistantConversationRecord')
class AssistantConversationRecords extends Table {
  @override
  String get tableName => 'assistant_conversations';

  TextColumn get id => text()();
  TextColumn get title => text()();

  /// In milliseconds since the Unix epoch.
  IntColumn get lastMessageAt => integer()();
  TextColumn get modelId => text()();

  /// Written and read back by the interface.
  TextColumn get transcript => text()();

  /// Written and read back by the engine of the assistant.
  TextColumn get modelMemory => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A single row, kept beside the workbook like the conversations.
@DataClassName('AssistantChoiceRecord')
class AssistantChoiceRecords extends Table {
  @override
  String get tableName => 'assistant_choice';

  /// Always 0: there is one choice.
  IntColumn get id => integer()();
  TextColumn get modelId => text()();

  /// Written and read back by the interface.
  TextColumn get effort => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    SheetRecords,
    ColumnRecords,
    ViewRecords,
    AssistantConversationRecords,
    AssistantChoiceRecords,
  ],
)
class ExcelliumDatabase extends _$ExcelliumDatabase {
  ExcelliumDatabase(super.executor);

  /// Set when [migration] refuses the database. Kept here because the error
  /// thrown by the migration reaches the caller only as text when the database
  /// runs in another isolate or in a web worker.
  int? storedSchemaVersionNewerThanThisOne;

  /// Version 2: column and cell styles, defined categories, row height, saved
  /// views.
  ///
  /// Version 3: column formula, group cell, calc cells.
  ///
  /// Version 4: conversations with the assistant.
  ///
  /// Version 5: every category a cell holds is one of those of its column.
  ///
  /// Version 6: the model and the effort last chosen for the assistant.
  ///
  /// Version 7: unit of the Quantity columns.
  ///
  /// Version 8: an index on the rows of each sheet, in order.
  ///
  /// Version 9: constraints of the columns.
  ///
  /// Version 10: colors of the pills of the columns.
  ///
  /// Version 11: the default view of each sheet.
  ///
  /// Version 12: a category has an identifier, which cells, filters and pill
  /// colors cite instead of its name.
  ///
  /// Version 13: the cells and their styles are stored by their key, without
  /// a separate index of it.
  ///
  /// Version 14: each sheet has its table, with a column per column of the
  /// sheet (see `sheet_tables.dart`), in place of the `rows`, `cells` and
  /// `cell_styles` tables.
  @override
  int get schemaVersion => 14;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      // Drift also calls onUpgrade on a downgrade, and then lowers the version
      // without undoing anything: the next upgrade would replay migrations on
      // a database that already has their changes.
      if (from > to) {
        storedSchemaVersionNewerThanThisOne = from;
        throw StoreFromNewerVersionException(
          storedVersion: from,
          supportedVersion: to,
        );
      }
      if (from < 2) {
        await m.addColumn(columnRecords, columnRecords.style);
        await m.addColumn(columnRecords, columnRecords.options);
        // In SQL: Drift no longer describes these tables, gone in version 14.
        await customStatement('ALTER TABLE "rows" ADD COLUMN height REAL');
        await customStatement(
          'CREATE TABLE cell_styles (row_id TEXT NOT NULL '
          'REFERENCES "rows" (id) ON DELETE CASCADE, column_id TEXT NOT NULL '
          'REFERENCES "columns" (id) ON DELETE CASCADE, style TEXT NOT NULL, '
          'PRIMARY KEY (row_id, column_id))',
        );
        await m.createTable(viewRecords);
      }
      if (from < 3) {
        await m.addColumn(columnRecords, columnRecords.formula);
        await m.addColumn(columnRecords, columnRecords.groupCalc);
        await m.addColumn(columnRecords, columnRecords.calcCells);
      }
      if (from < 4) {
        await m.createTable(assistantConversationRecords);
      }
      if (from < 5) {
        await _addToColumnsTheCategoriesOnlyCellsHold();
      }
      if (from < 6) {
        await m.createTable(assistantChoiceRecords);
      }
      if (from < 7) {
        await m.addColumn(columnRecords, columnRecords.quantityUnit);
      }
      if (from < 8) {
        // IF NOT EXISTS: a version 7 build, which predates the refusal of
        // newer databases above, may have lowered a version 8 database to 7
        // and left the index in place.
        await customStatement(
          'CREATE INDEX IF NOT EXISTS rows_by_sheet '
          'ON "rows" (sheet_id, position)',
        );
      }
      if (from < 9) {
        await m.addColumn(columnRecords, columnRecords.constraints);
      }
      if (from < 10) {
        await m.addColumn(columnRecords, columnRecords.pillColors);
      }
      // Before version 2, the views table was just created above, with this
      // column already.
      if (from >= 2 && from < 11) {
        await m.addColumn(viewRecords, viewRecords.isDefault);
      }
      if (from < 12) {
        await _giveCategoriesTheirNameAsIdentifier();
      }
      // Version 13 changed how the cells and their styles were stored, in
      // tables that version 14 replaces: nothing is left to do for it.
      //
      // The space of the tables dropped is reused by later writes rather than
      // given back.
      if (from < 14) {
        await _moveCellsIntoOneTablePerSheet();
      }
    },
    beforeOpen: (details) async {
      // Without this line, SQLite ignores cascading deletions.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// Until version 5, a category could exist in cells without being among
  /// those of its column (after a change of type, for example), and vanished
  /// from the choices with the last cell that held it. Written with the names
  /// of the tables as they were then: a migration must not follow the later
  /// changes of the schema.
  Future<void> _addToColumnsTheCategoriesOnlyCellsHold() async {
    final columns = await customSelect(
      'SELECT id, options FROM "columns" '
      "WHERE type IN ('singleCategory', 'multiCategory')",
    ).get();
    for (final column in columns) {
      final id = column.read<String>('id');
      final cells = await customSelect(
        'SELECT cells.value FROM cells '
        'JOIN "rows" ON "rows".id = cells.row_id '
        'WHERE cells.column_id = ? ORDER BY "rows".position',
        variables: [Variable.withString(id)],
      ).get();
      final known = _categoryNamesUntilVersion11(
        column.readNullable<String>('options'),
      );
      if (known == null) continue;
      final names = {...known};
      for (final cell in cells) {
        // Cells held the names of their categories then.
        if (decodeCellValue(cell.read<String>('value')) case CategoryValue(
          categoryIds: final held,
        )) {
          names.addAll([
            for (final name in held)
              if (name.trim().isNotEmpty) name.trim(),
          ]);
        }
      }
      if (names.length == known.length) continue;
      await customStatement('UPDATE "columns" SET options = ? WHERE id = ?', [
        jsonEncode(names.toList()),
        id,
      ]);
    }
  }

  /// Until version 12, a column listed the names of its categories, and
  /// cells, filters and pill colors cited a category by its name. Each
  /// category takes its name as its identifier: what cites it stays as it is.
  Future<void> _giveCategoriesTheirNameAsIdentifier() async {
    final columns = await customSelect(
      'SELECT id, options FROM "columns" WHERE options IS NOT NULL',
    ).get();
    for (final column in columns) {
      final names = _categoryNamesUntilVersion11(
        column.read<String>('options'),
      );
      if (names == null) continue;
      await customStatement('UPDATE "columns" SET options = ? WHERE id = ?', [
        jsonEncode([
          for (final name in names) {'id': name, 'name': name},
        ]),
        column.read<String>('id'),
      ]);
    }
  }

  /// Until version 13, the `rows`, `cells` and `cell_styles` tables held the
  /// rows and the cells of every sheet. Each sheet gets its table, a value
  /// taking the form that fits the type of its column, and going among the
  /// stray cells of its row otherwise. Written with the names and the forms of
  /// version 14: a migration must not follow the later changes of the schema.
  Future<void> _moveCellsIntoOneTablePerSheet() async {
    final columnsBySheet = <String, List<({String id, String storage})>>{
      for (final sheet in await customSelect('SELECT id FROM sheets').get())
        sheet.read<String>('id'): [],
    };
    final columns = await customSelect(
      'SELECT id, sheet_id, type, reference FROM "columns" ORDER BY position',
    ).get();
    for (final column in columns) {
      columnsBySheet[column.read<String>('sheet_id')]?.add((
        id: column.read<String>('id'),
        storage: _storageInVersion14(
          column.read<String>('type'),
          column.readNullable<String>('reference'),
        ),
      ));
    }
    for (final MapEntry(key: sheetId, value: columns)
        in columnsBySheet.entries) {
      await _createTableOfSheetInVersion14(sheetId, columns);
      final sqlColumns = <String>[];
      final sqlValues = <String>[];
      for (final (:id, :storage) in columns) {
        final values = _cellValuesInVersion14(storage);
        for (final (index, value) in values.indexed) {
          sqlColumns.add(
            _quoted(_sqlColumnNamesInVersion14(id, storage)[index]),
          );
          sqlValues.add(
            '(SELECT $value FROM cells c WHERE c.row_id = r.id '
            'AND c.column_id = ${_sqlText(id)} '
            'AND ${_cellFitsInVersion14(storage)})',
          );
        }
      }
      final fitsItsColumn = columns.isEmpty
          ? '0'
          : 'CASE c.column_id ${[for (final (:id, :storage) in columns) 'WHEN ${_sqlText(id)} THEN ${_cellFitsInVersion14(storage)}'].join(' ')} ELSE 0 END';
      await customStatement(
        'INSERT INTO ${_quoted('sheet_$sheetId')} '
        '(id, position, height, styles, stray_cells'
        '${[for (final column in sqlColumns) ', $column'].join()}) '
        'SELECT r.id, r.position, r.height, '
        '(SELECT nullif(json_group_object(s.column_id, json(s.style)), '
        "'{}') FROM cell_styles s WHERE s.row_id = r.id "
        'AND json_valid(s.style)), '
        '(SELECT nullif(json_group_object(c.column_id, json(c.value)), '
        "'{}') FROM cells c WHERE c.row_id = r.id "
        'AND json_valid(c.value) AND NOT ($fitsItsColumn))'
        '${[for (final value in sqlValues) ', $value'].join()} '
        'FROM "rows" r WHERE r.sheet_id = ?',
        [sheetId],
      );
      for (final (:id, :storage) in columns) {
        if (storage != 'manyReferences') continue;
        await customStatement(
          'INSERT OR IGNORE INTO ${_quoted('link_$id')} (row_id, target_id) '
          'SELECT c.row_id, j.value FROM cells c '
          'JOIN "rows" r ON r.id = c.row_id, '
          "json_each(CASE WHEN ${_cellFitsInVersion14(storage)} "
          r"THEN c.value END, '$.v') j "
          "WHERE c.column_id = ? AND r.sheet_id = ? AND j.type = 'text'",
          [id, sheetId],
        );
      }
    }
    await customStatement('DROP TABLE cell_styles');
    await customStatement('DROP TABLE cells');
    await customStatement('DROP TABLE "rows"');
  }

  Future<void> _createTableOfSheetInVersion14(
    String sheetId,
    List<({String id, String storage})> columns,
  ) async {
    final table = _quoted('sheet_$sheetId');
    await customStatement(
      'CREATE TABLE $table (id TEXT NOT NULL PRIMARY KEY, '
      'position INTEGER NOT NULL, height REAL, styles TEXT, stray_cells TEXT'
      '${[for (final (:id, :storage) in columns)
        for (final name in _sqlColumnNamesInVersion14(id, storage)) ', ${_quoted(name)}'].join()})',
    );
    await customStatement(
      'CREATE INDEX ${_quoted('sheet_${sheetId}_position')} '
      'ON $table (position)',
    );
    for (final (:id, :storage) in columns) {
      if (storage == 'oneReference') {
        await customStatement(
          'CREATE INDEX ${_quoted('c_${id}_index')} '
          'ON $table (${_quoted('c_$id')})',
        );
      } else if (storage == 'manyReferences') {
        final links = _quoted('link_$id');
        await customStatement(
          'CREATE TABLE $links (row_id TEXT NOT NULL, target_id TEXT NOT NULL, '
          'PRIMARY KEY (row_id, target_id)) WITHOUT ROWID',
        );
        await customStatement(
          'CREATE INDEX ${_quoted('link_${id}_target')} ON $links (target_id)',
        );
      }
    }
  }

  /// An unknown type, written by a newer version, is read as Text.
  static String _storageInVersion14(String type, String? reference) =>
      switch (type) {
        'number' || 'percent' || 'quantity' => 'number',
        'date' ||
        'event' ||
        'duration' ||
        'boolean' ||
        'singleCategory' ||
        'multiCategory' ||
        'formula' => type,
        'reference' =>
          _referenceCardinalityInVersion14(reference) == 'many'
              ? 'manyReferences'
              : 'oneReference',
        _ => 'text',
      };

  static String? _referenceCardinalityInVersion14(String? reference) {
    if (reference == null) return null;
    try {
      return switch (jsonDecode(reference)) {
        {'cardinality': final String cardinality} => cardinality,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  static List<String> _sqlColumnNamesInVersion14(String id, String storage) =>
      switch (storage) {
        'event' => ['c_${id}_start', 'c_${id}_end'],
        'manyReferences' || 'formula' => const [],
        _ => ['c_$id'],
      };

  /// True when the cell `c` of the `cells` table, its value encoded by
  /// `cell_codec.dart`, fits a column of [storage] in version 14.
  static String _cellFitsInVersion14(String storage) {
    String tagged(String tag, String condition) =>
        "CASE WHEN json_valid(c.value) THEN json_extract(c.value, '\$.t') = "
        "'$tag' AND $condition ELSE 0 END";
    const valueType = r"json_type(c.value, '$.v')";
    const holdsAText =
        "$valueType = 'array' AND EXISTS (SELECT 1 FROM "
        r"json_each(c.value, '$.v') WHERE type = 'text')";
    const holdsOneText =
        "$valueType = 'array' AND json_array_length(c.value, '\$.v') = 1 "
        r"AND json_type(c.value, '$.v[0]') = 'text'";
    return switch (storage) {
      'text' => tagged('text', "$valueType = 'text'"),
      'number' => tagged('number', "$valueType IN ('integer', 'real')"),
      'date' => tagged('date', "$valueType = 'text'"),
      'event' => tagged(
        'event',
        "$valueType = 'text' AND instr(json_extract(c.value, '\$.v'), '/') > 0",
      ),
      'duration' => tagged('duration', "$valueType = 'integer'"),
      'boolean' => tagged('bool', "$valueType IN ('true', 'false')"),
      'singleCategory' => tagged('category', holdsOneText),
      'multiCategory' => tagged('category', holdsAText),
      'oneReference' => tagged('reference', holdsOneText),
      'manyReferences' => tagged('reference', holdsAText),
      _ => '0',
    };
  }

  /// What the columns of [storage] hold in version 14, read from the cell `c`
  /// of the `cells` table, which fits them.
  static List<String> _cellValuesInVersion14(String storage) {
    const value = r"json_extract(c.value, '$.v')";
    return switch (storage) {
      'number' => ['CAST($value AS REAL)'],
      'text' || 'date' || 'duration' || 'boolean' => [value],
      'event' => [
        "substr($value, 1, instr($value, '/') - 1)",
        "substr($value, instr($value, '/') + 1)",
      ],
      'singleCategory' ||
      'oneReference' => [r"json_extract(c.value, '$.v[0]')"],
      'multiCategory' => [
        '(SELECT json_group_array(value) FROM (SELECT DISTINCT value '
            r"FROM json_each(c.value, '$.v') WHERE type = 'text' "
            'ORDER BY value))',
      ],
      _ => const [],
    };
  }

  static String _quoted(String identifier) =>
      '"${identifier.replaceAll('"', '""')}"';

  static String _sqlText(String text) => "'${text.replaceAll("'", "''")}'";

  /// `null` when [options] are not a list of names: nothing to migrate from.
  static List<String>? _categoryNamesUntilVersion11(String? options) {
    if (options == null) return const [];
    try {
      final decoded = jsonDecode(options);
      return decoded is List<Object?> && decoded.every((name) => name is String)
          ? decoded.cast<String>()
          : null;
    } on FormatException {
      return null;
    }
  }
}
