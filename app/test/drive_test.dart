import 'dart:async';
import 'dart:typed_data';

import 'package:excellium_app/features/files/auto_saver.dart';
import 'package:excellium_app/features/files/file_dialogs.dart';
import 'package:excellium_app/features/files/google_drive.dart';
import 'package:excellium_app/features/workbooks/workbook_catalog.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The « Enregistrer » dialog of the system, which the user accepts.
class _DiskDialogs implements FileDialogs {
  String? savedName;

  @override
  Future<PickedFile?> open() async => null;

  @override
  Future<String?> save({required String name, required Uint8List bytes}) async {
    savedName = name;
    return '/home/utilisateur/Documents/$name';
  }

  @override
  Future<void> overwrite({
    required String location,
    required Uint8List bytes,
  }) async {}
}

void main() {
  late Workbook book;
  late FakeGoogleDrive drive;
  late FakeWorkbookCatalog catalog;
  late FakeWorkbookStorage storage;
  late FakeWorkbookWindows windows;
  late _DiskDialogs diskDialogs;
  late ProviderContainer container;

  const camille = 'camille@example.org';
  const cloudButton = Key('save-workbook');
  const connecting = 'Connexion à Google Drive';
  const namingTheFile = 'Enregistrer sur Google Drive';
  const changedElsewhere = '« Budget.excellium » a changé sur Google Drive';
  const noLongerOnDrive = '« Budget.excellium » n\'est plus sur Google Drive';
  const savedOnDrive = 'Enregistré sur Google Drive dans « Budget.excellium ».';

  setUp(() async {
    book = await Workbook.create();
    drive = FakeGoogleDrive(account: camille);
    catalog = FakeWorkbookCatalog();
    storage = FakeWorkbookStorage();
    windows = FakeWorkbookWindows();
    diskDialogs = _DiskDialogs();
  });
  tearDown(() => book.store.close());

  Future<void> open(WidgetTester tester) async {
    container = await pumpApp(
      tester,
      book.store,
      fileDialogs: diskDialogs,
      workbookCatalog: catalog,
      workbookStorage: storage,
      workbookWindows: windows,
      googleDrive: drive,
    );
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> fileMenu(WidgetTester tester, String entry) async {
    await tap(tester, find.text('Fichier'));
    await tap(tester, inPanel(entry));
  }

  Future<void> pressControl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> waitForAutoSave(WidgetTester tester) async {
    await tester.pump(AutoSaver.delay);
    await tester.pumpAndSettle();
  }

  Future<List<String>> sheetNames() async => [
    for (final sheet in await book.store.sheets.getSheets()) sheet.name,
  ];

  /// Through the history of the window, as any change of the user.
  Future<void> renameFirstSheet(String name) async {
    final service = container.read(workbookServiceProvider);
    await service.renameSheet(
      (await book.store.sheets.getSheets()).first,
      name,
    );
  }

  List<String> sheetNamesOnDrive(String fileId) => [
    for (final sheet in decodeWorkbookFile(drive.files[fileId]!.bytes).sheets)
      sheet.sheet.name,
  ];

  /// Has a single sheet, "Budget 2027".
  Future<Uint8List> otherWorkbook() async {
    final store = InMemoryStore();
    final service = WorkbookService(store);
    await service.createSheet(name: 'Budget 2027', columnCount: 2, rowCount: 2);
    final file = encodeWorkbookFile(await service.exportWorkbook());
    await store.close();
    return file;
  }

  /// The workbook of the window was saved on Drive before, as
  /// "Budget.excellium".
  Future<String> tiedToDriveFile({bool autoSave = false}) async {
    final file = drive.addFile(
      'Budget.excellium',
      encodeWorkbookFile(await book.service.exportWorkbook()),
      at: DateTime(2026, 12, 1, 9),
    );
    catalog.workbooks = [
      WorkbookEntry(
        id: firstWorkbook.id,
        name: firstWorkbook.name,
        lastOpenedAt: DateTime(2026, 12, 1),
        driveFile: (id: file.id, name: file.name, revision: file.revision),
        autoSave: autoSave,
      ),
    ];
    return file.id;
  }

  String cloudTooltip(WidgetTester tester) =>
      tester
          .widget<Tooltip>(
            find.descendant(
              of: find.byKey(cloudButton),
              matching: find.byType(Tooltip),
            ),
          )
          .message ??
      '';

  group('sans les identifiants de Google', () {
    testWidgets('rien de Drive n\'est proposé', (tester) async {
      drive = FakeGoogleDrive(isConfigured: false);
      await open(tester);

      await tap(tester, find.text('Fichier'));

      expect(inPanel('Enregistrer'), findsOne);
      expect(inPanel('Ouvrir depuis Google Drive…'), findsNothing);
      expect(inPanel('Enregistrer sur Google Drive…'), findsNothing);
      expect(inPanel('Se déconnecter de Google Drive'), findsNothing);
    });
  });

  group('enregistrer sur Google Drive', () {
    testWidgets('connecte, demande un nom, crée le fichier et le retient', (
      tester,
    ) async {
      drive = FakeGoogleDrive();
      await open(tester);

      await fileMenu(tester, 'Enregistrer sur Google Drive…');
      expect(drive.connections, 1);
      expect(find.text(namingTheFile), findsOne);
      expect(find.textContaining('« Mon Drive » de $camille'), findsOne);
      expect(drive.writes, isEmpty);

      await tap(tester, find.widgetWithText(FilledButton, 'Enregistrer'));

      expect(drive.writes, ['create Classeur.excellium']);
      final file = drive.files.values.single.file;
      expect(
        decodeWorkbookFile(drive.files[file.id]!.bytes),
        await book.service.exportWorkbook(),
      );
      expect(catalog.workbooks.single.driveFile, (
        id: file.id,
        name: 'Classeur.excellium',
        revision: file.revision,
      ));
      expect(
        find.text('Enregistré sur Google Drive dans « Classeur.excellium ».'),
        findsOne,
      );
      expect(
        cloudTooltip(tester),
        'Enregistrer sur Google Drive (Ctrl+S)\n'
        'Classeur.excellium — $camille\n'
        'Enregistré à 10:00',
      );
    });

    testWidgets('le nom tapé reçoit l\'extension des classeurs', (
      tester,
    ) async {
      await open(tester);
      await fileMenu(tester, 'Enregistrer sur Google Drive…');

      await tester.enterText(
        find.bySemanticsLabel('Nom du fichier sur Google Drive'),
        'Budget 2027',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(drive.connections, 0, reason: 'le compte était déjà connecté');
      expect(drive.writes, ['create Budget 2027.excellium']);
    });

    testWidgets('l\'attente de la page de Google s\'annule', (tester) async {
      drive = FakeGoogleDrive()..pageOfGoogle = Completer();
      await open(tester);

      await tap(tester, find.text('Fichier'));
      await tester.tap(inPanel('Enregistrer sur Google Drive…'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(connecting), findsOne);

      await tester.tap(find.text('Annuler'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(connecting), findsNothing);
      expect(find.text(namingTheFile), findsNothing);
      expect(drive.account, isNull);
      expect(drive.writes, isEmpty);
    });

    testWidgets('la page de Google fermée sans compte ne crée rien', (
      tester,
    ) async {
      drive = FakeGoogleDrive()..accountToConnect = null;
      await open(tester);

      await fileMenu(tester, 'Enregistrer sur Google Drive…');

      expect(find.text(namingTheFile), findsNothing);
      expect(drive.writes, isEmpty);
    });

    testWidgets('renoncer au nom ne crée rien', (tester) async {
      await open(tester);
      await fileMenu(tester, 'Enregistrer sur Google Drive…');

      await tap(tester, find.text('Annuler'));

      expect(drive.writes, isEmpty);
      expect(catalog.workbooks.single.driveFile, isNull);
    });

    testWidgets('le fichier du disque laisse sa place à celui de Drive', (
      tester,
    ) async {
      const onDisk = '/home/utilisateur/Documents/budget.excellium';
      catalog.workbooks = [
        WorkbookEntry(
          id: firstWorkbook.id,
          name: firstWorkbook.name,
          lastOpenedAt: DateTime(2026, 12, 1),
          fileLocation: onDisk,
        ),
      ];
      await open(tester);

      await fileMenu(tester, 'Enregistrer sur Google Drive…');
      expect(find.textContaining('plus dans « $onDisk »'), findsOne);
      await tap(tester, find.widgetWithText(FilledButton, 'Enregistrer'));

      expect(catalog.workbooks.single.fileLocation, isNull);
      expect(catalog.workbooks.single.driveFile?.name, 'Classeur.excellium');
    });

    testWidgets('un échec est annoncé, et le classeur reste sans fichier', (
      tester,
    ) async {
      await open(tester);
      drive.error = Exception('réseau coupé');

      await fileMenu(tester, 'Enregistrer sur Google Drive…');
      await tap(tester, find.widgetWithText(FilledButton, 'Enregistrer'));

      expect(
        find.text('Le classeur n\'a pas pu être enregistré sur Google Drive'),
        findsOne,
      );
      expect(find.textContaining('réseau coupé'), findsOne);
      expect(catalog.workbooks.single.driveFile, isNull);
    });
  });

  group('enregistrer dans le fichier de Drive', () {
    testWidgets('le nuage, Ctrl+S et Fichier → Enregistrer écrasent le '
        'fichier', (tester) async {
      final fileId = await tiedToDriveFile();
      await open(tester);
      expect(
        cloudTooltip(tester),
        'Enregistrer sur Google Drive (Ctrl+S)\nBudget.excellium — $camille',
      );

      await tap(tester, find.byKey(cloudButton));
      expect(drive.writes, ['overwrite Budget.excellium']);
      expect(find.text(savedOnDrive), findsOne);
      expect(
        catalog.workbooks.single.driveFile?.revision,
        drive.files[fileId]!.file.revision,
      );

      await pressControl(tester, LogicalKeyboardKey.keyS);
      await fileMenu(tester, 'Enregistrer');
      expect(drive.writes, List.filled(3, 'overwrite Budget.excellium'));
    });

    testWidgets('écrit les dernières modifications', (tester) async {
      final fileId = await tiedToDriveFile();
      await open(tester);
      await renameFirstSheet('Personnes');
      await tester.pumpAndSettle();
      expect(
        cloudTooltip(tester),
        contains('Modifications pas encore enregistrées'),
      );

      await tap(tester, find.byKey(cloudButton));

      expect(sheetNamesOnDrive(fileId), ['Personnes', 'Tâches']);
      expect(cloudTooltip(tester), contains('Enregistré à 10:00'));
    });

    testWidgets('sans connexion, se connecte d\'abord', (tester) async {
      drive = FakeGoogleDrive();
      await tiedToDriveFile();
      await open(tester);
      expect(
        cloudTooltip(tester),
        'Enregistrer sur Google Drive (Ctrl+S)\nBudget.excellium',
      );

      await tap(tester, find.byKey(cloudButton));

      expect(drive.connections, 1);
      expect(drive.writes, ['overwrite Budget.excellium']);
      expect(cloudTooltip(tester), contains('Budget.excellium — $camille'));
    });

    testWidgets('quand Google ne prend plus la connexion, le nuage demande de '
        'la refaire', (tester) async {
      await tiedToDriveFile();
      await open(tester);
      drive.error = const DriveConnectionRequired();

      await tap(tester, find.byKey(cloudButton));

      expect(
        find.text('Le classeur n\'a pas été enregistré sur Google Drive'),
        findsOne,
      );
      expect(drive.writes, isEmpty);
      await tap(tester, find.text('OK'));
      expect(
        cloudTooltip(tester),
        'Enregistrer sur Google Drive (Ctrl+S)\n'
        'Budget.excellium\n'
        'Connexion à Google à refaire : cliquez pour vous reconnecter',
      );

      drive
        ..error = null
        ..account = null;
      await tap(tester, find.byKey(cloudButton));
      expect(drive.connections, 1);
      expect(drive.writes, ['overwrite Budget.excellium']);
    });

    testWidgets('une erreur de Drive est annoncée, et le nuage la garde', (
      tester,
    ) async {
      await tiedToDriveFile();
      await open(tester);
      drive.error = Exception('réseau coupé');

      await tap(tester, find.byKey(cloudButton));

      expect(
        find.text('Le classeur n\'a pas pu être enregistré sur Google Drive'),
        findsOne,
      );
      expect(find.textContaining('réseau coupé'), findsOne);
      expect(
        cloudTooltip(tester),
        contains('Le dernier enregistrement a échoué'),
      );
    });

    testWidgets('une copie enregistrée sur le disque reste une copie', (
      tester,
    ) async {
      final fileId = await tiedToDriveFile();
      await open(tester);

      await fileMenu(tester, 'Enregistrer une copie…');

      expect(diskDialogs.savedName, 'Classeur.excellium');
      expect(catalog.workbooks.single.fileLocation, isNull);
      expect(catalog.workbooks.single.driveFile?.id, fileId);
      await tap(tester, find.byKey(cloudButton));
      expect(drive.writes, ['overwrite Budget.excellium']);
    });
  });

  group('le fichier a changé ailleurs', () {
    late String fileId;

    /// Another device saved "Budget 2027" in the file while this window was
    /// open.
    Future<void> openThenChangeElsewhere(WidgetTester tester) async {
      fileId = await tiedToDriveFile();
      await open(tester);
      drive.writeElsewhere(
        fileId,
        await otherWorkbook(),
        at: DateTime(2026, 12, 7, 9, 48),
      );
    }

    testWidgets('il n\'est pas écrasé : l\'utilisateur choisit, ou attend', (
      tester,
    ) async {
      await openThenChangeElsewhere(tester);

      await tap(tester, find.byKey(cloudButton));

      expect(find.text(changedElsewhere), findsOne);
      expect(
        find.textContaining('La version de Drive (Aujourd\'hui, 9:48)'),
        findsOne,
      );
      expect(drive.writes, isEmpty);

      await tap(tester, find.text('Plus tard'));
      expect(drive.writes, isEmpty);
      expect(cloudTooltip(tester), contains('Le fichier a changé sur Drive'));
    });

    testWidgets('« Garder ma version » écrase celle de Drive', (tester) async {
      await openThenChangeElsewhere(tester);
      await tap(tester, find.byKey(cloudButton));

      await tap(tester, find.text('Garder ma version'));

      expect(drive.writes, ['overwrite Budget.excellium']);
      expect(sheetNamesOnDrive(fileId), ['Équipe', 'Tâches']);
      expect(find.text(savedOnDrive), findsOne);

      await tap(tester, find.byKey(cloudButton));
      expect(find.text(changedElsewhere), findsNothing);
      expect(drive.writes, List.filled(2, 'overwrite Budget.excellium'));
    });

    testWidgets('« Garder la version de Drive » remplace le contenu, que '
        'Ctrl+Z fait revenir', (tester) async {
      await openThenChangeElsewhere(tester);
      await tap(tester, find.byKey(cloudButton));

      await tap(tester, find.text('Garder la version de Drive'));

      expect(await sheetNames(), ['Budget 2027']);
      expect(drive.writes, isEmpty);
      expect(
        catalog.workbooks.single.driveFile?.revision,
        drive.files[fileId]!.file.revision,
      );
      expect(
        find.textContaining('Le classeur a repris la version de Google Drive'),
        findsOne,
      );
      expect(
        cloudTooltip(tester),
        isNot(contains('Modifications pas encore enregistrées')),
      );

      await pressControl(tester, LogicalKeyboardKey.keyZ);
      expect(await sheetNames(), ['Équipe', 'Tâches']);
      expect(
        cloudTooltip(tester),
        contains('Modifications pas encore enregistrées'),
      );
    });

    testWidgets('à l\'ouverture du classeur, le changement est signalé', (
      tester,
    ) async {
      fileId = await tiedToDriveFile();
      drive.writeElsewhere(fileId, await otherWorkbook());

      await open(tester);

      expect(find.text(changedElsewhere), findsOne);
      expect(drive.writes, isEmpty);
    });

    testWidgets('à l\'ouverture sans connexion, rien n\'est demandé', (
      tester,
    ) async {
      drive = FakeGoogleDrive();
      fileId = await tiedToDriveFile();
      drive.writeElsewhere(fileId, await otherWorkbook());

      await open(tester);

      expect(find.text(changedElsewhere), findsNothing);
      expect(find.text(connecting), findsNothing);
      expect(drive.connections, 0);
    });
  });

  group('le fichier n\'est plus sur Drive', () {
    testWidgets('un nouveau fichier est proposé, qui devient celui du '
        'classeur', (tester) async {
      final fileId = await tiedToDriveFile();
      await open(tester);
      drive.files.clear();

      await tap(tester, find.byKey(cloudButton));
      expect(find.text(noLongerOnDrive), findsOne);
      expect(find.textContaining('le compte connecté ($camille)'), findsOne);

      await tap(tester, find.text('Enregistrer dans un nouveau fichier…'));
      expect(find.text(namingTheFile), findsOne);
      await tap(tester, find.widgetWithText(FilledButton, 'Enregistrer'));

      expect(drive.writes, ['create Classeur.excellium']);
      expect(catalog.workbooks.single.driveFile?.id, isNot(fileId));
      expect(catalog.workbooks.single.driveFile?.name, 'Classeur.excellium');
    });

    testWidgets('y renoncer garde le classeur, et le nuage le rappelle', (
      tester,
    ) async {
      await tiedToDriveFile();
      await open(tester);
      drive.files.clear();

      await tap(tester, find.byKey(cloudButton));
      await tap(tester, find.text('Annuler'));

      expect(drive.writes, isEmpty);
      expect(
        cloudTooltip(tester),
        contains('Le fichier n\'est plus sur Drive'),
      );
    });
  });

  group('sauvegarde automatique', () {
    testWidgets('écrit sur Drive chaque modification, le calme revenu', (
      tester,
    ) async {
      final fileId = await tiedToDriveFile(autoSave: true);
      await open(tester);
      expect(cloudTooltip(tester), endsWith('Sauvegarde automatique activée'));

      await renameFirstSheet('Personnes');
      await tester.pump(AutoSaver.delay ~/ 2);
      expect(drive.writes, isEmpty);
      await waitForAutoSave(tester);

      expect(drive.writes, ['overwrite Budget.excellium']);
      expect(sheetNamesOnDrive(fileId), ['Personnes', 'Tâches']);
      expect(find.text(savedOnDrive), findsNothing);
    });

    testWidgets('sans modification, rien n\'est écrit', (tester) async {
      await tiedToDriveFile(autoSave: true);
      await open(tester);

      await waitForAutoSave(tester);

      expect(drive.writes, isEmpty);
    });

    testWidgets('l\'activer enregistre le classeur dans son fichier de Drive', (
      tester,
    ) async {
      await tiedToDriveFile();
      await open(tester);

      await fileMenu(tester, 'Sauvegarde automatique');

      expect(drive.writes, ['overwrite Budget.excellium']);
      expect(catalog.workbooks.single.autoSave, isTrue);
    });

    testWidgets('un fichier changé ailleurs est signalé une fois, pas écrasé', (
      tester,
    ) async {
      final fileId = await tiedToDriveFile(autoSave: true);
      await open(tester);
      drive.writeElsewhere(fileId, await otherWorkbook());

      await renameFirstSheet('Personnes');
      await waitForAutoSave(tester);
      expect(find.text(changedElsewhere), findsOne);
      expect(drive.writes, isEmpty);

      await tap(tester, find.text('Plus tard'));
      await renameFirstSheet('Équipe 2027');
      await waitForAutoSave(tester);
      expect(find.text(changedElsewhere), findsNothing);
      expect(drive.writes, isEmpty);
    });

    testWidgets('la version de Drive reprise n\'est pas réécrite', (
      tester,
    ) async {
      final fileId = await tiedToDriveFile(autoSave: true);
      await open(tester);
      drive.writeElsewhere(fileId, await otherWorkbook());
      await tap(tester, find.byKey(cloudButton));

      await tap(tester, find.text('Garder la version de Drive'));
      await waitForAutoSave(tester);

      expect(await sheetNames(), ['Budget 2027']);
      expect(drive.writes, isEmpty);
    });

    testWidgets('quand Google demande de se reconnecter, les modifications '
        'attendent', (tester) async {
      await tiedToDriveFile(autoSave: true);
      await open(tester);
      drive.account = null;

      await renameFirstSheet('Personnes');
      await waitForAutoSave(tester);
      expect(
        find.text('La sauvegarde automatique attend Google Drive'),
        findsOne,
      );
      expect(drive.writes, isEmpty);

      await tap(tester, find.text('Se reconnecter'));
      expect(drive.connections, 1);
      expect(drive.writes, ['overwrite Budget.excellium']);
    });

    testWidgets('un échec est annoncé une fois', (tester) async {
      await tiedToDriveFile(autoSave: true);
      await open(tester);
      drive.error = Exception('réseau coupé');

      await renameFirstSheet('Personnes');
      await waitForAutoSave(tester);
      expect(find.textContaining('réseau coupé'), findsOne);
      await tap(tester, find.text('OK'));

      await renameFirstSheet('Équipe 2027');
      await waitForAutoSave(tester);
      expect(find.textContaining('réseau coupé'), findsNothing);

      drive.error = null;
      await renameFirstSheet('Équipe 2028');
      await waitForAutoSave(tester);
      expect(drive.writes, ['overwrite Budget.excellium']);
    });
  });

  group('ouvrir depuis Google Drive', () {
    testWidgets('liste les fichiers, le plus récent d\'abord, et ouvre celui '
        'choisi dans un nouveau classeur', (tester) async {
      drive.addFile(
        'Inventaire.excellium',
        await otherWorkbook(),
        at: DateTime(2026, 11, 28, 9, 5),
      );
      final budget = drive.addFile(
        'Budget 2027.excellium',
        await otherWorkbook(),
        at: DateTime(2026, 12, 7, 9, 48),
      );
      await open(tester);

      await fileMenu(tester, 'Ouvrir depuis Google Drive…');
      expect(find.textContaining('sur le Drive de $camille'), findsOne);
      expect(
        tester.getTopLeft(find.text('Budget 2027.excellium')).dy,
        lessThan(tester.getTopLeft(find.text('Inventaire.excellium')).dy),
      );
      expect(find.text('Modifié : Aujourd\'hui, 9:48'), findsOne);

      await tap(tester, find.text('Budget 2027.excellium'));

      final created = catalog.workbooks.firstWhere(
        (workbook) => workbook.id == windows.opened.single,
      );
      expect(created.name, 'Budget 2027');
      expect(created.driveFile, (
        id: budget.id,
        name: 'Budget 2027.excellium',
        revision: budget.revision,
      ));
      expect(
        [
          for (final sheet
              in await storage.stores[created.id]!.sheets.getSheets())
            sheet.name,
        ],
        ['Budget 2027'],
      );
    });

    testWidgets('sans fichier, dit comment en ajouter', (tester) async {
      await open(tester);

      await fileMenu(tester, 'Ouvrir depuis Google Drive…');

      expect(find.textContaining('Aucun classeur pour l\'instant'), findsOne);
      await tap(tester, find.text('Annuler'));
      expect(windows.opened, isEmpty);
    });

    testWidgets('le fichier d\'un classeur déjà dans Excellium rouvre ce '
        'classeur', (tester) async {
      final file = drive.addFile('Ventes.excellium', await otherWorkbook());
      catalog.workbooks = [
        WorkbookEntry(
          id: 'ventes',
          name: 'Ventes',
          lastOpenedAt: DateTime(2026, 12, 1),
          driveFile: (id: file.id, name: file.name, revision: file.revision),
        ),
      ];
      await open(tester);

      await fileMenu(tester, 'Ouvrir depuis Google Drive…');
      await tap(tester, find.text('Ventes.excellium'));

      expect(windows.opened, ['ventes']);
      expect(catalog.workbooks.map((workbook) => workbook.id), {
        'ventes',
        firstWorkbook.id,
      });
    });

    testWidgets('le fichier du classeur de la fenêtre n\'ouvre rien', (
      tester,
    ) async {
      await tiedToDriveFile();
      await open(tester);

      await fileMenu(tester, 'Ouvrir depuis Google Drive…');
      await tap(tester, find.text('Budget.excellium'));

      expect(windows.opened, isEmpty);
      expect(
        find.text('Ce fichier est celui du classeur de cette fenêtre.'),
        findsOne,
      );
    });

    testWidgets('un fichier qui n\'est pas un classeur est refusé', (
      tester,
    ) async {
      drive.addFile('Notes.excellium', Uint8List.fromList([1, 2, 3]));
      await open(tester);

      await fileMenu(tester, 'Ouvrir depuis Google Drive…');
      await tap(tester, find.text('Notes.excellium'));

      expect(windows.opened, isEmpty);
      expect(catalog.workbooks.single.id, firstWorkbook.id);
      expect(find.textContaining('Notes.excellium'), findsWidgets);
    });

    testWidgets('une liste qui ne peut pas être lue se redemande', (
      tester,
    ) async {
      drive.addFile('Ventes.excellium', await otherWorkbook());
      await open(tester);
      drive.error = Exception('réseau coupé');

      await fileMenu(tester, 'Ouvrir depuis Google Drive…');
      expect(find.textContaining('La liste n\'a pas pu être lue'), findsOne);
      expect(find.textContaining('réseau coupé'), findsOne);

      drive.error = null;
      await tap(tester, find.text('Réessayer'));
      expect(find.text('Ventes.excellium'), findsOne);
    });
  });

  group('compte', () {
    testWidgets('se déconnecter oublie le compte ; le classeur garde son '
        'fichier', (tester) async {
      final fileId = await tiedToDriveFile();
      await open(tester);

      await fileMenu(tester, 'Se déconnecter de Google Drive');

      expect(drive.account, isNull);
      expect(find.textContaining('Déconnecté de Google Drive'), findsOne);
      expect(catalog.workbooks.single.driveFile?.id, fileId);
      expect(
        cloudTooltip(tester),
        'Enregistrer sur Google Drive (Ctrl+S)\nBudget.excellium',
      );
      await tap(tester, find.text('Fichier'));
      expect(inPanel('Se déconnecter de Google Drive'), findsNothing);
    });

    testWidgets('les documents récents nomment le fichier de Drive', (
      tester,
    ) async {
      await tiedToDriveFile();
      await open(tester);

      await tap(tester, find.text('Fichier'));
      await tap(tester, find.byKey(const Key('recent-documents-item')));

      expect(find.text('Google Drive : Budget.excellium'), findsOne);
    });
  });
}
