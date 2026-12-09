@TestOn('vm')
library;

import 'dart:io';

import 'package:excellium_app/bootstrap/workbook_catalog_native.dart';
import 'package:excellium_app/bootstrap/workbook_windows_native.dart';
import 'package:excellium_app/features/workbooks/workbook_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late SystemWorkbookCatalog catalog;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('catalog_test_');
    catalog = SystemWorkbookCatalog(directory: () async => directory);
  });
  tearDown(() => directory.deleteSync(recursive: true));

  final opened = DateTime(2026, 12, 7, 10);

  test('sans fichier, la liste est vide', () async {
    expect(await catalog.read(), isEmpty);
  });

  test('un changement est écrit dans classeurs.json, et relu', () async {
    await catalog.update(
      (workbooks) => withWorkbookOpened(workbooks, firstWorkbook, at: opened),
    );

    expect(await catalog.read(), [
      WorkbookEntry(id: 'excellium', name: 'Classeur', lastOpenedAt: opened),
    ]);
    expect(
      File('${directory.path}/classeurs.json').readAsStringSync(),
      contains('"excellium"'),
    );
    expect(File('${directory.path}/classeurs.json.tmp').existsSync(), isFalse);
  });

  test('des changements lancés ensemble sont tous gardés', () async {
    await Future.wait([
      for (var index = 1; index <= 5; index++)
        catalog.update(
          (workbooks) => withWorkbookOpened(workbooks, (
            id: 'classeur-$index',
            name: 'Classeur',
          ), at: opened),
        ),
    ]);

    expect((await catalog.read()).map((workbook) => workbook.name), [
      'Classeur',
      'Classeur 2',
      'Classeur 3',
      'Classeur 4',
      'Classeur 5',
    ]);
  });

  test('un changement qui échoue ne bloque pas les suivants', () async {
    await expectLater(
      catalog.update((_) => throw StateError('raté')),
      throwsStateError,
    );
    await catalog.update(
      (workbooks) => withWorkbookOpened(workbooks, firstWorkbook, at: opened),
    );

    expect(await catalog.read(), hasLength(1));
  });

  test('un fichier abîmé se lit comme une liste vide, et se réécrit', () async {
    File('${directory.path}/classeurs.json').writeAsStringSync('{"work');

    expect(await catalog.read(), isEmpty);
    await catalog.update(
      (workbooks) => withWorkbookOpened(workbooks, firstWorkbook, at: opened),
    );
    expect(await catalog.read(), hasLength(1));
  });

  test('--classeur=<id> désigne le classeur à ouvrir', () {
    expect(requestedWorkbookId([]), isNull);
    expect(requestedWorkbookId(['--verbose']), isNull);
    expect(requestedWorkbookId(['--classeur=']), isNull);
    expect(requestedWorkbookId(['--classeur=classeur-1']), 'classeur-1');
    expect(
      requestedWorkbookId(['--verbose', '--classeur=a', '--classeur=b']),
      'a',
    );
  });
}
