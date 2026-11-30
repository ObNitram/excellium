import 'package:drift_flutter/drift_flutter.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_storage_drift/excellium_storage_drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Ouvre le stockage de l'application.
///
/// C'est le seul fichier de l'application qui connaît Drift. Pour changer de
/// moteur de stockage, on remplace cette fonction par une autre qui renvoie
/// un [ExcelliumStore] ; rien d'autre n'est à modifier dans l'application.
/// Le test `architecture_test.dart` vérifie cette règle.
///
/// La base est rangée dans le dossier de données de l'application (et non
/// dans « Documents »). Dans un navigateur, elle est rangée dans le stockage
/// que le navigateur réserve au site : SQLite y tourne en WebAssembly, à
/// partir des deux fichiers de `web/` nommés ci-dessous (voir
/// `tool/web_storage.dart`).
///
/// La fonction lit une première fois le classeur pour que toute erreur
/// d'ouverture remonte ici, au démarrage, plutôt que de laisser l'écran
/// attendre indéfiniment.
Future<ExcelliumStore> openStore() async {
  // Rempli par Drift dans un navigateur, une fois la base ouverte.
  WasmDatabaseResult? web;
  final store = DriftStore(
    driftDatabase(
      name: 'excellium',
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

/// Refuse une base que le navigateur ne garderait qu'en mémoire.
///
/// C'est ce que Drift choisit quand aucun stockage durable n'est utilisable :
/// navigateur qui les bloque, ou `drift_worker.js` qui ne s'est pas chargé.
/// L'application s'ouvrirait alors sur un classeur vide et perdrait toute
/// saisie à la fermeture de la page ; mieux vaut l'écran d'erreur de
/// démarrage. [missing] dit ce qui a manqué.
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
