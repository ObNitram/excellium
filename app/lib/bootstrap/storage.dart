import 'package:drift_flutter/drift_flutter.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_storage_drift/excellium_storage_drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// This is the only file of the application that knows Drift. To change the
/// storage engine, replace this function with another one that returns an
/// [ExcelliumStore]; nothing else has to change in the application. This rule
/// is enforced by `architecture_test.dart`.
///
/// The database lives in the data folder of the application (not in
/// "Documents"). In a browser, it lives in the storage that the browser
/// reserves for the site: SQLite runs there in WebAssembly, from the two files
/// of `web/` named below (see `tool/web_storage.dart`).
///
/// The workbook is read once here, so that any opening error surfaces at
/// startup rather than leaving the screen waiting forever.
/// The name of the database, which is also that of the lock that keeps the
/// workbook open in a single place (see `workbook_lock.dart`).
const String workbookName = 'excellium';

Future<ExcelliumStore> openStore() async {
  // Filled in by Drift in a browser, once the database is open.
  WasmDatabaseResult? web;
  final store = DriftStore(
    driftDatabase(
      name: workbookName,
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
        onResult: (result) => web = result,
      ),
    ),
  );
  try {
    await store.open();
    await store.sheets.getSheets();
    if (web case final result?) {
      requirePersistentStorage(
        result.chosenImplementation,
        result.missingFeatures,
      );
    }
  } catch (_) {
    await store.close();
    rethrow;
  }
  return store;
}

/// Rejects a database that the browser would only keep in memory.
///
/// That is what Drift picks when no durable storage is usable: a browser that
/// blocks it, or a `drift_worker.js` that did not load. The application would
/// then open on an empty workbook and lose all input when the page closes; the
/// startup error screen is preferable. [missing] tells what was lacking.
@visibleForTesting
void requirePersistentStorage(
  WasmStorageImplementation chosen,
  Set<MissingBrowserFeature> missing,
) {
  if (chosen != WasmStorageImplementation.inMemory) return;
  throw StateError(
    'le navigateur ne donne accès à aucun stockage durable '
    '(${missing.map((feature) => feature.name).join(', ')})',
  );
}
