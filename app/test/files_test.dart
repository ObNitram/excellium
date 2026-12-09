import 'dart:async';
import 'dart:convert';
// For its gzip, a reader independent of the one the format uses, and the
// error of a full disk.
import 'dart:io' show FileSystemException, gzip;
import 'dart:typed_data';

import 'package:excellium_app/features/files/auto_saver.dart';
import 'package:excellium_app/features/files/file_dialogs.dart';
import 'package:excellium_app/features/workbooks/workbook_catalog.dart';
import 'package:excellium_app/shared/popover.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/memory.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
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

  ({String name, Uint8List bytes})? saved;
  int opened = 0;

  /// Thrown when a file is overwritten.
  Object? overwriteError;

  /// By location.
  final Map<String, Uint8List> overwritten = {};

  /// One per write, in order.
  final List<String> overwrittenLocations = [];

  /// Where the files are, as a computer gives their path.
  static const folder = '/home/utilisateur/Documents';

  @override
  Future<PickedFile?> open() async {
    opened++;
    return toOpen;
  }

  @override
  Future<String?> save({required String name, required Uint8List bytes}) async {
    if (saveError case final error?) throw error;
    if (!accept) return null;
    saved = (name: name, bytes: bytes);
    return '$folder/$name';
  }

  @override
  Future<void> overwrite({
    required String location,
    required Uint8List bytes,
  }) async {
    if (overwriteError case final error?) throw error;
    overwritten[location] = bytes;
    overwrittenLocations.add(location);
  }
}

PickedFile picked(String name, Uint8List bytes) =>
    (name: name, location: '${FakeFileDialogs.folder}/$name', bytes: bytes);

void main() {
  late Workbook book;
  late FakeFileDialogs dialogs;
  late FakeWorkbookCatalog catalog;
  late FakeWorkbookStorage storage;
  late FakeWorkbookWindows windows;
  late ProviderContainer container;

  setUp(() async {
    book = await Workbook.create();
    dialogs = FakeFileDialogs();
    catalog = FakeWorkbookCatalog();
    storage = FakeWorkbookStorage();
    windows = FakeWorkbookWindows();
  });
  tearDown(() => book.store.close());

  Future<void> open(WidgetTester tester) async {
    container = await pumpApp(
      tester,
      book.store,
      fileDialogs: dialogs,
      workbookCatalog: catalog,
      workbookStorage: storage,
      workbookWindows: windows,
    );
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

  /// The database of the workbook created from the file, which a new window
  /// opened.
  InMemoryStore created() => storage.stores[windows.opened.single]!;

  Future<List<String>> createdSheetNames() async => [
    for (final sheet in await created().sheets.getSheets()) sheet.name,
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

  group('enregistrer', () {
    const budgetFile = '/home/utilisateur/Documents/budget.excellium';
    final saveButton = find.byKey(const Key('save-workbook'));

    void tiedToBudgetFile() => catalog.workbooks = [
      WorkbookEntry(
        id: firstWorkbook.id,
        name: firstWorkbook.name,
        lastOpenedAt: DateTime(2026, 12, 1),
        fileLocation: budgetFile,
      ),
    ];

    Future<void> expectWrittenTo(String location) async {
      expect(
        decodeWorkbookFile(dialogs.overwritten[location]!),
        await book.service.exportWorkbook(),
      );
    }

    testWidgets('le bouton dit dans quel fichier il enregistre', (
      tester,
    ) async {
      tiedToBudgetFile();
      await open(tester);

      expect(find.byTooltip('Enregistrer (Ctrl+S)\n$budgetFile'), findsOne);
    });

    testWidgets('écrit le classeur dans son fichier, sans rien demander', (
      tester,
    ) async {
      tiedToBudgetFile();
      await open(tester);

      await tap(tester, saveButton);

      await expectWrittenTo(budgetFile);
      expect(dialogs.saved, isNull, reason: 'aucune boîte « Enregistrer »');
      expect(find.text('Enregistré dans « $budgetFile ».'), findsOne);
    });

    testWidgets('Ctrl+S et Fichier → Enregistrer font de même', (tester) async {
      tiedToBudgetFile();
      await open(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await expectWrittenTo(budgetFile);

      dialogs.overwritten.clear();
      await fileMenu(tester, 'Enregistrer');
      await expectWrittenTo(budgetFile);
      expect(dialogs.saved, isNull);
    });

    testWidgets('écrit les dernières modifications', (tester) async {
      tiedToBudgetFile();
      await open(tester);
      await book.service.renameSheet(
        (await book.store.sheets.getSheets()).first,
        'Personnes',
      );

      await tap(tester, saveButton);

      final content = decodeWorkbookFile(dialogs.overwritten[budgetFile]!);
      expect(content.sheets.map((s) => s.sheet.name), ['Personnes', 'Tâches']);
    });

    testWidgets('sans fichier, demande où, puis retient le fichier choisi', (
      tester,
    ) async {
      await open(tester);
      expect(find.byTooltip('Enregistrer… (Ctrl+S)'), findsOne);

      await tap(tester, saveButton);
      expect(dialogs.saved!.name, 'Classeur.excellium');
      const chosen = '/home/utilisateur/Documents/Classeur.excellium';
      expect(find.byTooltip('Enregistrer (Ctrl+S)\n$chosen'), findsOne);
      expect(catalog.workbooks.single.fileLocation, chosen);

      dialogs.saved = null;
      await tap(tester, saveButton);
      expect(dialogs.saved, isNull, reason: 'plus de boîte « Enregistrer »');
      await expectWrittenTo(chosen);
    });

    testWidgets('une copie enregistrée devient le fichier du classeur', (
      tester,
    ) async {
      tiedToBudgetFile();
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');
      const copy = '/home/utilisateur/Documents/Classeur.excellium';
      expect(find.byTooltip('Enregistrer (Ctrl+S)\n$copy'), findsOne);

      await tap(tester, saveButton);
      await expectWrittenTo(copy);
      expect(dialogs.overwritten, isNot(contains(budgetFile)));
    });

    testWidgets('une erreur est annoncée, et le fichier garde son contenu', (
      tester,
    ) async {
      tiedToBudgetFile();
      dialogs.overwriteError = const FileSystemException('disque plein');
      await open(tester);

      await tap(tester, saveButton);

      expect(find.text('Le classeur n\'a pas pu être enregistré'), findsOne);
      expect(find.textContaining('Dans « $budgetFile »'), findsOne);
      expect(
        find.textContaining('Le fichier garde son contenu précédent.'),
        findsOne,
      );
      expect(find.textContaining('disque plein'), findsOne);
      expect(find.text('Enregistré dans « $budgetFile ».'), findsNothing);
    });
  });

  group('sauvegarde automatique', () {
    const budgetFile = '/home/utilisateur/Documents/budget.excellium';
    const failure = 'La sauvegarde automatique a échoué';

    void tiedToBudgetFile({required bool autoSave}) => catalog.workbooks = [
      WorkbookEntry(
        id: firstWorkbook.id,
        name: firstWorkbook.name,
        lastOpenedAt: DateTime(2026, 12, 1),
        fileLocation: budgetFile,
        autoSave: autoSave,
      ),
    ];

    Future<void> openFileMenu(WidgetTester tester) =>
        tap(tester, find.text('Fichier'));

    bool menuItemIsChecked(WidgetTester tester) => tester
        .widget<PanelItem>(
          find.widgetWithText(PanelItem, 'Sauvegarde automatique'),
        )
        .selected;

    /// Through the history of the window, as any change of the user.
    Future<void> renameFirstSheet(String name) async {
      final service = container.read(workbookServiceProvider);
      await service.renameSheet(
        (await book.store.sheets.getSheets()).first,
        name,
      );
    }

    Future<List<String>> savedSheetNames() async => [
      for (final sheet in decodeWorkbookFile(
        dialogs.overwritten[budgetFile]!,
      ).sheets)
        sheet.sheet.name,
    ];

    testWidgets('l\'activer écrit le classeur, coche l\'entrée et le dit dans '
        'l\'infobulle', (tester) async {
      tiedToBudgetFile(autoSave: false);
      await open(tester);
      await openFileMenu(tester);
      expect(menuItemIsChecked(tester), isFalse);

      await tap(tester, inPanel('Sauvegarde automatique'));

      expect(dialogs.overwrittenLocations, [budgetFile]);
      expect(catalog.workbooks.single.autoSave, isTrue);
      expect(
        find.byTooltip(
          'Enregistrer (Ctrl+S)\n$budgetFile\nSauvegarde automatique activée',
        ),
        findsOne,
      );
      await openFileMenu(tester);
      expect(menuItemIsChecked(tester), isTrue);
    });

    testWidgets('gardée d\'une ouverture à l\'autre, elle écrit chaque '
        'modification deux secondes après, une rafale en une fois', (
      tester,
    ) async {
      tiedToBudgetFile(autoSave: true);
      await open(tester);
      await openFileMenu(tester);
      expect(menuItemIsChecked(tester), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await renameFirstSheet('Personnes');
      await tester.pump(const Duration(milliseconds: 1500));
      expect(dialogs.overwrittenLocations, isEmpty);
      await renameFirstSheet('Équipe 2027');
      await tester.pump(const Duration(milliseconds: 1500));
      expect(
        dialogs.overwrittenLocations,
        isEmpty,
        reason: 'le délai repart à chaque modification',
      );
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();

      expect(dialogs.overwrittenLocations, [budgetFile]);
      expect(await savedSheetNames(), ['Équipe 2027', 'Tâches']);
      expect(find.textContaining('Enregistré dans'), findsNothing);
    });

    testWidgets('Ctrl+Z est enregistré aussi', (tester) async {
      tiedToBudgetFile(autoSave: true);
      await open(tester);
      await renameFirstSheet('Personnes');
      await tester.pump(AutoSaver.delay);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(AutoSaver.delay);
      await tester.pumpAndSettle();

      expect(dialogs.overwrittenLocations, [budgetFile, budgetFile]);
      expect(await savedSheetNames(), ['Équipe', 'Tâches']);
    });

    testWidgets('arrêtée, elle n\'écrit plus rien', (tester) async {
      tiedToBudgetFile(autoSave: true);
      await open(tester);

      await openFileMenu(tester);
      await tap(tester, inPanel('Sauvegarde automatique'));
      expect(catalog.workbooks.single.autoSave, isFalse);
      await renameFirstSheet('Personnes');
      await tester.pump(AutoSaver.delay * 2);

      expect(dialogs.overwrittenLocations, isEmpty);
      expect(find.byTooltip('Enregistrer (Ctrl+S)\n$budgetFile'), findsOne);
    });

    testWidgets('sans fichier, l\'activer demande où ; y renoncer la laisse '
        'arrêtée', (tester) async {
      dialogs.accept = false;
      await open(tester);

      await openFileMenu(tester);
      await tap(tester, inPanel('Sauvegarde automatique'));
      expect(dialogs.saved, isNull);
      expect(catalog.workbooks.single.autoSave, isFalse);
      await openFileMenu(tester);
      expect(menuItemIsChecked(tester), isFalse);

      dialogs.accept = true;
      await tap(tester, inPanel('Sauvegarde automatique'));
      const chosen = '/home/utilisateur/Documents/Classeur.excellium';
      expect(dialogs.saved!.name, 'Classeur.excellium');
      expect(catalog.workbooks.single.autoSave, isTrue);
      expect(catalog.workbooks.single.fileLocation, chosen);

      await renameFirstSheet('Personnes');
      await tester.pump(AutoSaver.delay);
      await tester.pumpAndSettle();
      expect(dialogs.overwrittenLocations, [chosen]);
    });

    testWidgets('un échec est annoncé une fois, jusqu\'à la prochaine '
        'réussite', (tester) async {
      tiedToBudgetFile(autoSave: true);
      dialogs.overwriteError = const FileSystemException('clé retirée');
      await open(tester);

      Future<void> change(String name) async {
        await renameFirstSheet(name);
        await tester.pump(AutoSaver.delay);
        await tester.pumpAndSettle();
      }

      await change('Un');
      expect(find.text(failure), findsOne);
      expect(find.textContaining('Dans « $budgetFile »'), findsOne);
      expect(find.textContaining('clé retirée'), findsOne);
      await tap(tester, find.widgetWithText(FilledButton, 'OK'));

      await change('Deux');
      expect(find.text(failure), findsNothing, reason: 'déjà annoncé');

      dialogs.overwriteError = null;
      await change('Trois');
      expect(await savedSheetNames(), ['Trois', 'Tâches']);

      dialogs.overwriteError = const FileSystemException('clé retirée');
      await change('Quatre');
      expect(find.text(failure), findsOne);
      await tap(tester, find.widgetWithText(FilledButton, 'OK'));
    });
  });

  group('enregistrer une copie', () {
    testWidgets('écrit tout le classeur dans le fichier', (tester) async {
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');

      final saved = dialogs.saved!;
      expect(saved.name, 'Classeur.excellium', reason: 'le nom du classeur');
      expect(saved.bytes.take(2), [0x1f, 0x8b], reason: 'compressé en gzip');
      final content = decodeWorkbookFile(saved.bytes);
      expect(content, await book.service.exportWorkbook());
      expect(content.sheets.map((s) => s.sheet.name), ['Équipe', 'Tâches']);
      expect(
        catalog.workbooks.single.fileLocation,
        '/home/utilisateur/Documents/Classeur.excellium',
        reason: 'montré dans les documents récents',
      );
    });

    testWidgets('renoncer ne fait rien', (tester) async {
      dialogs.accept = false;
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');

      expect(dialogs.saved, isNull);
      expect(find.byType(AlertDialog), findsNothing);
      expect(catalog.workbooks.single.fileLocation, isNull);
    });

    testWidgets('un fichier enregistré que la liste des classeurs ne peut pas '
        'garder est annoncé', (tester) async {
      await open(tester);
      catalog.updateError = StateError('accès refusé');

      await fileMenu(tester, 'Enregistrer une copie…');

      expect(dialogs.saved, isNotNull);
      expect(
        find.text(
          'Le fichier est enregistré, mais n\'apparaîtra pas dans les '
          'documents récents',
        ),
        findsOne,
      );
      expect(find.textContaining('accès refusé'), findsOne);
      expect(catalog.workbooks.single.fileLocation, isNull);
    });

    testWidgets('une erreur du système est annoncée', (tester) async {
      dialogs.saveError = StateError('disque plein');
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');

      expect(find.text('Le fichier n\'a pas pu être enregistré'), findsOne);
      expect(find.textContaining('disque plein'), findsOne);
      await tap(tester, find.widgetWithText(FilledButton, 'OK'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(catalog.workbooks.single.fileLocation, isNull);
    });
  });

  group('ouvrir un fichier', () {
    testWidgets(
      'en fait un classeur à côté, ouvert dans une nouvelle fenêtre',
      (tester) async {
        dialogs.toOpen = picked('budget.excellium', await otherWorkbook());
        await open(tester);

        await fileMenu(tester, 'Ouvrir un fichier…');

        expect(windows.opened, hasLength(1));
        expect(await createdSheetNames(), ['Budget 2027']);
        final sheet = (await created().sheets.getSheets()).single;
        final poste = (await created().columns.getColumns(sheet.id)).first;
        expect(poste.name, 'Poste');
        final rent = (await created().rows.getRows(sheet.id)).first;
        expect(rent[poste.id], const TextValue('Loyer'));
        expect(
          catalog.workbooks.where((w) => w.id == windows.opened.single).single,
          WorkbookEntry(
            id: windows.opened.single,
            name: 'budget',
            lastOpenedAt: testNow,
            fileLocation: '/home/utilisateur/Documents/budget.excellium',
          ),
        );
        expect(
          storage.heldHere,
          isEmpty,
          reason: 'la nouvelle fenêtre le prend',
        );
        expect(
          find.text('« budget » s\'ouvre dans une nouvelle fenêtre.'),
          findsOne,
        );
        // The workbook of this window does not change.
        expect(await sheetNames(), ['Équipe', 'Tâches']);
        expect(find.text('Tâches'), findsOne);
        expect(canUndo(), isFalse);
      },
    );

    testWidgets('un fichier non compressé des premières versions s\'ouvre', (
      tester,
    ) async {
      final uncompressed = Uint8List.fromList(
        gzip.decode(await otherWorkbook()),
      );
      dialogs.toOpen = picked('budget.excellium', uncompressed);
      await open(tester);

      await fileMenu(tester, 'Ouvrir un fichier…');

      expect(await createdSheetNames(), ['Budget 2027']);
    });

    testWidgets('une attente, qui ne se ferme pas, couvre la création du '
        'classeur', (tester) async {
      final opening = Completer<void>();
      storage.openingFinishes = opening.future;
      dialogs.toOpen = picked('budget.excellium', await otherWorkbook());
      await open(tester);

      await tap(tester, find.text('Fichier'));
      await tester.tap(inPanel('Ouvrir un fichier…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ouverture de « budget »…'), findsOne);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.tapAt(const Offset(20, 900));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ouverture de « budget »…'), findsOne);
      expect(windows.opened, isEmpty);

      opening.complete();
      await tester.pumpAndSettle();
      expect(find.text('Ouverture de « budget »…'), findsNothing);
      expect(windows.opened, hasLength(1));
    });

    testWidgets('un classeur qui ne peut pas être créé est annoncé, sans rien '
        'laisser', (tester) async {
      storage.openError = StateError('disque plein');
      dialogs.toOpen = picked('budget.excellium', await otherWorkbook());
      await open(tester);

      await fileMenu(tester, 'Ouvrir un fichier…');

      expect(find.text('Le fichier n\'a pas pu être ouvert'), findsOne);
      expect(find.textContaining('disque plein'), findsOne);
      expect(find.textContaining('Ouverture de'), findsNothing);
      expect(catalog.workbooks.map((w) => w.id), [firstWorkbook.id]);
      expect(storage.heldHere, isEmpty);
      expect(windows.opened, isEmpty);
    });

    testWidgets('renoncer à choisir un fichier ne fait rien', (tester) async {
      await open(tester);

      await fileMenu(tester, 'Ouvrir un fichier…');

      expect(dialogs.opened, 1);
      expect(find.byType(AlertDialog), findsNothing);
      expect(windows.opened, isEmpty);
      expect(storage.stores, isEmpty);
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
      testWidgets('$description est refusé, sans créer de classeur', (
        tester,
      ) async {
        dialogs.toOpen = picked('notes.csv', bytes);
        await open(tester);

        await fileMenu(tester, 'Ouvrir un fichier…');

        expect(find.text('Ce fichier ne peut pas être ouvert'), findsOne);
        expect(find.textContaining(message), findsOne);
        await tap(tester, find.widgetWithText(FilledButton, 'OK'));
        expect(find.byType(AlertDialog), findsNothing);
        expect(storage.stores, isEmpty);
        expect(catalog.workbooks.map((w) => w.id), [firstWorkbook.id]);
        expect(windows.opened, isEmpty);
      });
    }

    testWidgets('un classeur enregistré puis rouvert est le même', (
      tester,
    ) async {
      await open(tester);
      await fileMenu(tester, 'Enregistrer une copie…');

      dialogs.toOpen = picked('Classeur.excellium', dialogs.saved!.bytes);
      await fileMenu(tester, 'Ouvrir un fichier…');

      expect(await createdSheetNames(), ['Équipe', 'Tâches']);
      // The reopened workbook has new identifiers: it is read again by names.
      final reopened = await WorkbookService(created()).exportWorkbook();
      final tasks = (await created().sheets.getSheets()).last;
      final budget = (await created().columns.getColumns(tasks.id))
          .firstWhere((column) => column.name == 'Budget');
      final first = (await created().rows.getRows(tasks.id)).first;
      expect(first[budget.id], const NumberValue(1200));
      expect(
        encodeWorkbookJson(reopened).length,
        encodeWorkbookJson(await book.service.exportWorkbook()).length,
        reason: 'même contenu, aux identifiants près, de même longueur',
      );
      expect(
        catalog.workbooks.map((w) => w.name),
        containsAll(['Classeur', 'Classeur 2']),
        reason: 'deux classeurs ne portent jamais le même nom',
      );
    });
  });
}
