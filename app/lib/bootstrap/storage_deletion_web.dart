import 'package:drift/wasm.dart';

/// Wherever Drift put it: in OPFS or in IndexedDB.
Future<void> deleteDatabaseFiles(
  String name, {
  required Uri sqlite3Wasm,
  required Uri driftWorker,
}) async {
  // Drift only finds a database of IndexedDB by its name.
  final probed = await WasmDatabase.probe(
    sqlite3Uri: sqlite3Wasm,
    driftWorkerUri: driftWorker,
    databaseName: name,
  );
  for (final database in probed.existingDatabases) {
    final (_, databaseName) = database;
    if (databaseName == name) await probed.deleteDatabase(database);
  }
}
