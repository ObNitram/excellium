import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Garde-fou de la séparation des responsabilités : seule la racine de
/// composition (`lib/bootstrap/`) a le droit de connaître le moteur de
/// stockage. Si ce test échoue, c'est qu'un écran ou un provider s'est mis à
/// dépendre de Drift, ce qui rendrait le changement de backend coûteux.
void main() {
  const forbidden = [
    'package:drift/',
    'package:drift_flutter/',
    'package:excellium_storage_drift/',
    'package:sqlite3/',
    // Le moteur de formules se remplace de la même façon.
    'package:excellium_formula/',
    // Les boîtes de fichiers du système aussi : les écrans passent par
    // l'interface `FileDialogs`.
    'package:file_selector/',
  ];

  test('seul lib/bootstrap/ importe les moteurs concrets', () {
    final offenders = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.startsWith('lib/bootstrap/'));

    for (final file in files) {
      for (final line in file.readAsLinesSync()) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('import ') && !trimmed.startsWith('export ')) {
          continue;
        }
        if (forbidden.any(trimmed.contains)) {
          offenders.add('${file.path}: $trimmed');
        }
      }
    }

    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('les boutons passent par AppInkWell, pas par InkWell', () {
    // Sur ordinateur, un InkWell laisse la flèche là où on attend la main, et
    // aucun thème ne permet de le changer. AppInkWell le fait par défaut ;
    // ce qui n'est pas un bouton y choisit son curseur.
    const only = 'lib/shared/app_ink_well.dart';
    final direct = RegExp(r'(?<!\w)Ink(Well|Response)\b');
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(files.map((file) => file.path), contains(only));

    final offenders = <String>[];
    for (final file in files) {
      if (file.path == only) continue;
      for (final (index, line) in file.readAsLinesSync().indexed) {
        final code = line.split('//').first;
        if (direct.hasMatch(code)) {
          offenders.add('${file.path}:${index + 1}: ${line.trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('le garde-fou parcourt bien les fichiers de l\'application', () {
    final checked = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .where((file) => !file.path.startsWith('lib/bootstrap/'));
    expect(checked.length, greaterThan(5));
    expect(File('lib/bootstrap/storage.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/formulas.dart').existsSync(), isTrue);
    expect(File('lib/bootstrap/file_dialogs.dart').existsSync(), isTrue);
  });
}
