@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:excellium_app/bootstrap/file_replacement_native.dart';
import 'package:flutter_test/flutter_test.dart';

/// « Enregistrer » rewrites the file of the workbook in place.
void main() {
  late Directory directory;

  setUp(() => directory = Directory.systemTemp.createTempSync('replace_test_'));
  tearDown(() => directory.deleteSync(recursive: true));

  List<String> fileNames() =>
      [for (final entry in directory.listSync()) entry.path.split('/').last]
        ..sort();

  Uint8List bytes(String text) => Uint8List.fromList(text.codeUnits);

  test(
    'remplace le contenu du fichier, sans laisser de fichier à côté',
    () async {
      final file = File('${directory.path}/budget.excellium')
        ..writeAsStringSync('ancien contenu, plus long que le nouveau');

      await replaceFileContent(file.path, bytes('nouveau'));

      expect(file.readAsStringSync(), 'nouveau');
      expect(fileNames(), ['budget.excellium']);
    },
  );

  test('crée le fichier s\'il a disparu', () async {
    final location = '${directory.path}/budget.excellium';

    await replaceFileContent(location, bytes('nouveau'));

    expect(File(location).readAsStringSync(), 'nouveau');
  });

  test('un dossier disparu est une erreur, qui ne laisse rien', () async {
    final location = '${directory.path}/clé retirée/budget.excellium';

    await expectLater(
      replaceFileContent(location, bytes('nouveau')),
      throwsA(isA<FileSystemException>()),
    );
    expect(fileNames(), isEmpty);
  });

  test('un échec au dernier moment laisse la place comme elle était', () async {
    // A folder cannot be replaced by a file: the rename fails, once the new
    // content is written beside it.
    final location = '${directory.path}/budget.excellium';
    Directory(location).createSync();

    await expectLater(
      replaceFileContent(location, bytes('nouveau')),
      throwsA(isA<FileSystemException>()),
    );
    expect(Directory(location).existsSync(), isTrue);
    expect(fileNames(), ['budget.excellium']);
  });
}
