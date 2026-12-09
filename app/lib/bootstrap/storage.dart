import 'package:drift_flutter/drift_flutter.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_storage_drift/excellium_storage_drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'storage_deletion_native.dart'
    if (dart.library.js_interop) 'storage_deletion_web.dart';

/// With the deletion of a database (`storage_deletion_*.dart`), this is the
/// only file of the application that knows Drift. To change the storage
/// engine, replace these functions with others that open an [ExcelliumStore]
/// and delete its data; nothing else has to change in the application. This
/// rule is enforced by `architecture_test.dart`.
///
/// The database lives in the data folder of the application (not in
/// "Documents"). In a browser, it lives in the storage that the browser
/// reserves for the site: SQLite runs there in WebAssembly, from the two files
/// of `web/` named below (see `tool/web_storage.dart`).
///
/// Each workbook has its own database, named after its identifier, which is
/// also the name of its lock (see `workbook_lock.dart`): `excellium.sqlite` for
/// the workbook of the versions that had only one.
///
/// The workbook is read once here, so that any opening error surfaces at
/// startup rather than leaving the screen waiting forever.
Future<ExcelliumStore> openStore(String workbookId) async {
  // Filled in by Drift in a browser, once the database is open.
  WasmDatabaseResult? web;
  final store = DriftStore(
    driftDatabase(
      name: workbookId,
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
      web: DriftWebOptions(
        sqlite3Wasm: _sqlite3Wasm,
        driftWorker: _driftWorker,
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

final _sqlite3Wasm = Uri.parse('sqlite3.wasm');
final _driftWorker = Uri.parse('drift_worker.js');

/// For good. The database must not be open, here or elsewhere.
Future<void> deleteStore(String workbookId) => deleteDatabaseFiles(
  workbookId,
  sqlite3Wasm: _sqlite3Wasm,
  driftWorker: _driftWorker,
);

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
