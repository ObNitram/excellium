import 'package:drift/drift.dart';

/// Before its version 3.32, SQLite refuses a statement with more parameters.
const _parametersPerStatement = 999;

extension BulkInserts on Batch {
  /// Each statement inserts as many [records] as SQLite allows, each record
  /// giving the values of [columns] in their order.
  ///
  /// [Batch.insertAll] writes the SQL of each record again, which took longer
  /// than SQLite storing the cells of a large workbook: here the SQL is written
  /// once per call.
  ///
  /// With [conflictKey], the columns of a unique key, a record whose key is
  /// already stored replaces the stored values.
  void insertRecords(
    TableInfo<Table, Object?> table,
    List<GeneratedColumn<Object>> columns,
    Iterable<List<Object?>> records, {
    List<GeneratedColumn<Object>> conflictKey = const [],
  }) {
    final recordsPerStatement = _parametersPerStatement ~/ columns.length;
    final columnNames = [for (final column in columns) '"${column.name}"'];
    final oneRecord = '(${List.filled(columns.length, '?').join(', ')})';
    final keyNames = [for (final column in conflictKey) '"${column.name}"'];
    final replacedValues = [
      for (final name in columnNames)
        if (!keyNames.contains(name)) '$name = excluded.$name',
    ];
    final onConflict = conflictKey.isEmpty
        ? ''
        : ' ON CONFLICT (${keyNames.join(', ')}) '
              'DO UPDATE SET ${replacedValues.join(', ')}';
    String statementFor(int recordCount) =>
        'INSERT INTO "${table.actualTableName}" (${columnNames.join(', ')}) '
        'VALUES ${List.filled(recordCount, oneRecord).join(', ')}$onConflict';
    final fullStatement = statementFor(recordsPerStatement);
    final updates = {TableUpdate.onTable(table, kind: UpdateKind.insert)};

    var values = <Object?>[];
    var recordCount = 0;
    for (final record in records) {
      assert(record.length == columns.length);
      values.addAll(record);
      recordCount++;
      if (recordCount == recordsPerStatement) {
        customStatement(fullStatement, values, updates);
        values = [];
        recordCount = 0;
      }
    }
    if (recordCount > 0) {
      customStatement(statementFor(recordCount), values, updates);
    }
  }
}
