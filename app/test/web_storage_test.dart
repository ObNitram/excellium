import 'dart:convert';
import 'dart:io';

import 'package:drift_flutter/drift_flutter.dart';
import 'package:excellium_app/bootstrap/storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/web_storage.dart';

/// Dans un navigateur, Drift charge deux fichiers de `web/` que rien ne
/// vérifie à la compilation. S'ils manquent ou datent d'une autre version des
/// paquets, l'application web ne s'en aperçoit qu'au démarrage.
void main() {
  const update = 'Lancer : cd app && dart run tool/web_storage.dart';

  test(
    'les fichiers web de Drift sont présents et nommés dans storage.dart',
    () {
      final storage = File('lib/bootstrap/storage.dart').readAsStringSync();
      for (final file in webStorageFiles) {
        final onDisk = File('web/${file.name}');
        expect(onDisk.existsSync(), isTrue, reason: '${onDisk.path}. $update');
        expect(
          file.looksValid(onDisk.readAsBytesSync()),
          isTrue,
          reason: '${onDisk.path} n\'est pas le fichier attendu. $update',
        );
        expect(storage, contains("'${file.name}'"));
      }
    },
  );

  test('ils sont à la version de drift et de sqlite3 de pubspec.lock', () {
    final downloaded = jsonDecode(File(versionsPath).readAsStringSync());
    expect(downloaded, lockedVersions(), reason: update);
  });

  test('une base gardée seulement en mémoire est refusée', () {
    expect(
      () => requirePersistentStorage(WasmStorageImplementation.inMemory, {
        MissingBrowserFeature.workerError,
      }),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('workerError'),
        ),
      ),
    );
  });

  test('tout stockage durable est accepté', () {
    final durable = WasmStorageImplementation.values.where(
      (implementation) => implementation.storageApi != null,
    );
    expect(durable, hasLength(4));
    for (final implementation in durable) {
      requirePersistentStorage(implementation, const {});
    }
  });
}
