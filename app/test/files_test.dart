import 'dart:convert';
// Only for its gzip, a reader independent of the one the format uses.
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:excellium_app/features/files/file_dialogs.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/memory.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

class FakeFileDialogs implements FileDialogs {
  /// `null` if the user gives up.
  PickedFile? toOpen;

  /// False if the user gives up saving.
  bool accept = true;

  /// System error thrown when saving.
  Object? saveError;

  PickedFile? saved;
  int opened = 0;

  @override
  Future<PickedFile?> open() async {
    opened++;
    return toOpen;
  }

  @override
  Future<bool> save({required String name, required Uint8List bytes}) async {
    if (saveError case final error?) throw error;
    if (!accept) return false;
    saved = (name: name, bytes: bytes);
    return true;
  }
}

void main() {
  late Workbook book;
  late FakeFileDialogs dialogs;
  late ProviderContainer container;

  setUp(() async {
    book = await Workbook.create();
    dialogs = FakeFileDialogs();
  });
  tearDown(() => book.store.close());

  Future<void> open(WidgetTester tester) async {
    container = await pumpApp(tester, book.store, fileDialogs: dialogs);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> fileMenu(WidgetTester tester, String entry) async {
    await tap(tester, find.text('Fichier'));
    await tap(tester, inPanel(entry));
  }

  bool canUndo() => container.read(workbookServiceProvider).history.canUndo;

  Future<List<String>> sheetNames() async => [
    for (final sheet in await book.store.sheets.getSheets()) sheet.name,
  ];

  /// Has a single sheet, "Budget 2027".
  Future<Uint8List> otherWorkbook() async {
    final store = InMemoryStore();
    final service = WorkbookService(store);
    final sheet = await service.createSheet(
      name: 'Budget 2027',
      columnCount: 2,
      rowCount: 2,
    );
    final columns = await store.columns.getColumns(sheet.id);
    await service.renameColumn(columns[0], 'Poste');
    final rows = await store.rows.getRows(sheet.id);
    await store.rows.setCell(
      rows[0].id,
      columns[0].id,
      const TextValue('Loyer'),
    );
    final file = encodeWorkbookFile(await service.exportWorkbook());
    await store.close();
    return file;
  }

  group('enregistrer une copie', () {
    testWidgets('écrit tout le classeur dans le fichier', (tester) async {
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');

      final saved = dialogs.saved!;
      expect(saved.name, 'classeur.excellium');
      expect(saved.bytes.take(2), [0x1f, 0x8b], reason: 'compressé en gzip');
      final content = decodeWorkbookFile(saved.bytes);
      expect(content, await book.service.exportWorkbook());
      expect(content.sheets.map((s) => s.sheet.name), ['Équipe', 'Tâches']);
    });

    testWidgets('renoncer ne fait rien', (tester) async {
      dialogs.accept = false;
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');

      expect(dialogs.saved, isNull);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('une erreur du système est annoncée', (tester) async {
      dialogs.saveError = StateError('disque plein');
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');

      expect(find.text('Le fichier n\'a pas pu être enregistré'), findsOne);
      expect(find.textContaining('disque plein'), findsOne);
      await tap(tester, find.widgetWithText(FilledButton, 'OK'));
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('ouvrir un fichier', () {
    testWidgets('remplace le classeur, après confirmation', (tester) async {
      dialogs.toOpen = (name: 'budget.excellium', bytes: await otherWorkbook());
      await open(tester);

      await fileMenu(tester, 'Ouvrir un fichier…');
      expect(
        find.text('Remplacer le classeur par « budget.excellium » ?'),
        findsOne,
      );
      expect(find.textContaining('Ctrl+Z annule le remplacement'), findsOne);
      // Nothing changes before the confirmation.
      expect(await sheetNames(), ['Équipe', 'Tâches']);
      await tap(tester, find.widgetWithText(FilledButton, 'Remplacer'));

      expect(await sheetNames(), ['Budget 2027']);
      // The sheet of the file is displayed, with its content.
      expect(find.text('Budget 2027'), findsOne);
      expect(find.text('Tâches'), findsNothing);
      expect(find.text('Poste'), findsOne);
      expect(find.text('Loyer'), findsOne);
    });

    testWidgets('un fichier non compressé des premières versions s\'ouvre', (
      tester,
    ) async {
      final uncompressed = Uint8List.fromList(
        gzip.decode(await otherWorkbook()),
      );
      dialogs.toOpen = (name: 'budget.excellium', bytes: uncompressed);
      await open(tester);

      await fileMenu(tester, 'Ouvrir un fichier…');
      await tap(tester, find.widgetWithText(FilledButton, 'Remplacer'));

      expect(await sheetNames(), ['Budget 2027']);
      expect(find.text('Loyer'), findsOne);
    });

    testWidgets('Annuler rend l\'ancien classeur', (tester) async {
      dialogs.toOpen = (name: 'budget.excellium', bytes: await otherWorkbook());
      await open(tester);
      final before = await book.service.exportWorkbook();
      await fileMenu(tester, 'Ouvrir un fichier…');
      await tap(tester, find.widgetWithText(FilledButton, 'Remplacer'));

      await tap(tester, find.byTooltip('Annuler (Ctrl+Z)'));

      expect(await book.service.exportWorkbook(), before);
      expect(find.text('Tâches'), findsOne);
      expect(find.text('Budget 2027'), findsNothing);
    });

    testWidgets('refuser la confirmation ne change rien', (tester) async {
      dialogs.toOpen = (name: 'budget.excellium', bytes: await otherWorkbook());
      await open(tester);

      await fileMenu(tester, 'Ouvrir un fichier…');
      await tap(tester, find.widgetWithText(TextButton, 'Annuler'));

      expect(await sheetNames(), ['Équipe', 'Tâches']);
      expect(canUndo(), isFalse);
    });

    testWidgets('renoncer à choisir un fichier ne fait rien', (tester) async {
      await open(tester);

      await fileMenu(tester, 'Ouvrir un fichier…');

      expect(dialogs.opened, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(await sheetNames(), ['Équipe', 'Tâches']);
    });

    for (final (description, bytes, message) in [
      (
        'un fichier qui n\'est pas un classeur',
        utf8.encode('Nom;Budget\nLoyer;900'),
        '« notes.csv » n\'est pas un classeur Excellium.',
      ),
      (
        'un fichier qui n\'est pas du texte',
        Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0xFF, 0xFE, 0x00]),
        '« notes.csv » n\'est pas un classeur Excellium.',
      ),
      (
        'un fichier d\'une version plus récente',
        utf8.encode(
          jsonEncode({
            'format': 'excellium',
            'version': 99,
            'sheets': <Object?>[],
          }),
        ),
        'version plus récente',
      ),
      (
        'un classeur sans feuille',
        utf8.encode(
          jsonEncode({
            'format': 'excellium',
            'version': 1,
            'sheets': <Object?>[],
          }),
        ),
        'incomplet ou abîmé',
      ),
      (
        'un fichier compressé coupé',
        Uint8List.fromList(
          gzip.encode(utf8.encode('{"format": "excellium"}')).sublist(0, 12),
        ),
        'incomplet ou abîmé',
      ),
    ]) {
      testWidgets('$description est refusé, le classeur reste', (tester) async {
        dialogs.toOpen = (name: 'notes.csv', bytes: bytes);
        await open(tester);

        await fileMenu(tester, 'Ouvrir un fichier…');

        expect(find.text('Ce fichier ne peut pas être ouvert'), findsOne);
        expect(find.textContaining(message), findsOne);
        expect(
          find.textContaining('Le classeur n\'a pas été modifié'),
          findsOne,
        );
        await tap(tester, find.widgetWithText(FilledButton, 'OK'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(await sheetNames(), ['Équipe', 'Tâches']);
        expect(canUndo(), isFalse);
      });
    }

    testWidgets('un classeur enregistré puis rouvert est le même', (
      tester,
    ) async {
      await open(tester);
      await fileMenu(tester, 'Enregistrer une copie…');
      final file = dialogs.saved!;
      // In the meantime, the workbook changes.
      await book.service.deleteSheet(book.tasks.id);
      await tester.pumpAndSettle();
      expect(find.text('Tâches'), findsNothing);

      dialogs.toOpen = (name: 'classeur.excellium', bytes: file.bytes);
      await fileMenu(tester, 'Ouvrir un fichier…');
      await tap(tester, find.widgetWithText(FilledButton, 'Remplacer'));

      expect(await sheetNames(), ['Équipe', 'Tâches']);
      await tap(tester, find.text('Tâches'));
      // Values, categories and reference to the other sheet are there.
      expect(find.text('Maquette'), findsWidgets);
      expect(find.text('Camille Martin'), findsWidgets);
      // The reopened workbook has new identifiers: it is read again by names.
      final tasks = (await book.store.sheets.getSheets()).last;
      final budget = (await book.store.columns.getColumns(tasks.id))
          .firstWhere((column) => column.name == 'Budget');
      final first = (await book.store.rows.getRows(tasks.id)).first;
      expect(first[budget.id], const NumberValue(1200));
    });
  });
}
