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

@DataClassName('RowRecord')
@TableIndex(name: 'rows_by_sheet', columns: {#sheetId, #position})
class RowRecords extends Table {
  @override
  String get tableName => 'rows';

  TextColumn get id => text()();
  TextColumn get sheetId =>
      text().references(SheetRecords, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();

  /// `null` means the default height.
  RealColumn get height => real().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CellRecord')
class CellRecords extends Table {
  @override
  String get tableName => 'cells';

  TextColumn get rowId =>
      text().references(RowRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get columnId =>
      text().references(ColumnRecords, #id, onDelete: KeyAction.cascade)();

  /// In JSON (see `cell_codec.dart`).
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {rowId, columnId};

  /// Stored by its key: otherwise SQLite adds an index of the key, a second
  /// copy of both identifiers of every cell, nearly as large as the table.
  @override
  bool get withoutRowId => true;
}

/// Kept apart from the values: an empty cell may have a style.
@DataClassName('CellStyleRecord')
class CellStyleRecords extends Table {
  @override
  String get tableName => 'cell_styles';

  TextColumn get rowId =>
      text().references(RowRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get columnId =>
      text().references(ColumnRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get style => text()();

  @override
  Set<Column<Object>> get primaryKey => {rowId, columnId};

  /// Stored by its key, as [CellRecords].
  @override
  bool get withoutRowId => true;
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
    RowRecords,
    CellRecords,
    CellStyleRecords,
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
  @override
  int get schemaVersion => 13;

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
        await m.addColumn(rowRecords, rowRecords.height);
        await m.createTable(cellStyleRecords);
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
      // SQLite cannot change how a table is stored: Drift copies each one into
      // a new table. The space of the old one is reused by later writes rather
      // than given back.
      if (from < 13) {
        await m.alterTable(TableMigration(cellRecords));
        await m.alterTable(TableMigration(cellStyleRecords));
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
