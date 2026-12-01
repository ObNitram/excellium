import 'package:drift/drift.dart';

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

  /// Defined categories, in JSON; `null` without any.
  TextColumn get options => text().nullable()();

  /// `null` without a formula, or if it is not a Formula column.
  TextColumn get formula => text().nullable()();

  /// Content of the column's cell on group rows.
  TextColumn get groupCalc => text().nullable()();

  /// In JSON (line number → content).
  TextColumn get calcCells => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('RowRecord')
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

@DriftDatabase(
  tables: [
    SheetRecords,
    ColumnRecords,
    RowRecords,
    CellRecords,
    CellStyleRecords,
    ViewRecords,
    AssistantConversationRecords,
  ],
)
class ExcelliumDatabase extends _$ExcelliumDatabase {
  ExcelliumDatabase(super.executor);

  /// Version 2: column and cell styles, defined categories, row height, saved
  /// views.
  ///
  /// Version 3: column formula, group cell, calc cells.
  ///
  /// Version 4: conversations with the assistant.
  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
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
    },
    beforeOpen: (details) async {
      // Without this line, SQLite ignores cascading deletions.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
