import 'dart:io';

import 'package:excellium_app/features/files/new_workbook_from_file.dart';
import 'package:excellium_app/features/workbooks/recent_documents_panel.dart';
import 'package:excellium_app/features/workbooks/workbook_catalog.dart';
import 'package:excellium_app/features/workbooks/workbook_startup.dart';
import 'package:excellium_app/shared/app_icons.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

WorkbookEntry entry(
  String id,
  String name,
  DateTime lastOpenedAt, {
  String? file,
}) => WorkbookEntry(
  id: id,
  name: name,
  lastOpenedAt: lastOpenedAt,
  fileLocation: file,
);

void main() {
  group('liste des classeurs', () {
    final monday = DateTime(2026, 12, 7, 10);
    final sunday = DateTime(2026, 12, 6, 18, 30);

    test('un nom pris reçoit le premier numéro libre', () {
      final workbooks = [
        entry('a', 'Classeur', sunday),
        entry('b', 'Classeur 2', sunday),
        entry('c', 'Budget', sunday),
      ];
      expect(uniqueWorkbookName(workbooks, 'Budget 2027'), 'Budget 2027');
      expect(uniqueWorkbookName(workbooks, 'Classeur'), 'Classeur 3');
      expect(uniqueWorkbookName(workbooks, 'Budget'), 'Budget 2');
      expect(uniqueWorkbookName(workbooks, 'budget'), 'budget');
    });

    test('ouvrir un classeur connu change sa date, pas son nom', () {
      final workbooks = [entry('a', 'Budget', sunday)];
      expect(
        withWorkbookOpened(workbooks, (id: 'a', name: 'Autre'), at: monday),
        [entry('a', 'Budget', monday)],
      );
    });

    test('ouvrir un classeur inconnu l\'ajoute, sous un nom libre', () {
      final workbooks = [entry('a', 'Classeur', sunday)];
      expect(
        withWorkbookOpened(workbooks, (id: 'b', name: 'Classeur'), at: monday),
        [entry('a', 'Classeur', sunday), entry('b', 'Classeur 2', monday)],
      );
    });

    test('renommer et retirer ne touchent que le classeur visé', () {
      final workbooks = [
        entry('a', 'Classeur', sunday),
        entry('b', 'Budget', monday),
      ];
      expect(withWorkbookRenamed(workbooks, 'a', 'Notes'), [
        entry('a', 'Notes', sunday),
        entry('b', 'Budget', monday),
      ]);
      expect(withoutWorkbook(workbooks, 'a'), [entry('b', 'Budget', monday)]);
    });

    test('le fichier d\'un classeur reste quand il est rouvert ou renommé, '
        'et change quand il est enregistré ailleurs', () {
      final workbooks = [
        entry('a', 'Budget', sunday, file: '/home/u/budget.excellium'),
        entry('b', 'Notes', sunday),
      ];
      expect(
        withWorkbookOpened(workbooks, (id: 'a', name: 'Budget'), at: monday),
        [
          entry('a', 'Budget', monday, file: '/home/u/budget.excellium'),
          entry('b', 'Notes', sunday),
        ],
      );
      expect(withWorkbookRenamed(workbooks, 'a', 'Budget 2027'), [
        entry('a', 'Budget 2027', sunday, file: '/home/u/budget.excellium'),
        entry('b', 'Notes', sunday),
      ]);
      expect(withWorkbookFile(workbooks, 'a', '/media/clé/budget.excellium'), [
        entry('a', 'Budget', sunday, file: '/media/clé/budget.excellium'),
        entry('b', 'Notes', sunday),
      ]);
    });

    test('un classeur a son fichier sur le disque ou sur Google Drive, jamais '
        'les deux', () {
      const onDrive = (
        id: 'fichier-1',
        name: 'Budget.excellium',
        revision: 'révision-1',
      );
      final workbooks = [
        entry('a', 'Budget', sunday, file: '/home/u/budget.excellium'),
        entry('b', 'Notes', sunday),
      ];

      final savedOnDrive = withWorkbookDriveFile(workbooks, 'a', onDrive);
      expect(savedOnDrive.first.driveFile, onDrive);
      expect(savedOnDrive.first.fileLocation, isNull);
      expect(savedOnDrive.last, entry('b', 'Notes', sunday));

      final savedAgain = withWorkbookDriveFile(savedOnDrive, 'a', (
        id: onDrive.id,
        name: onDrive.name,
        revision: 'révision-2',
      ));
      expect(savedAgain.first.driveFile?.revision, 'révision-2');

      final backOnDisk = withWorkbookFile(
        savedOnDrive,
        'a',
        '/home/u/budget.excellium',
      );
      expect(backOnDisk, workbooks);
    });

    test('le fichier de Google Drive reste quand le classeur est rouvert ou '
        'renommé, et se relit à l\'identique', () {
      const onDrive = (
        id: 'fichier-1',
        name: 'Budget « 2027 ».excellium',
        revision: 'révision-1',
      );
      final workbooks = withWorkbookAutoSave(
        withWorkbookDriveFile([entry('a', 'Budget', sunday)], 'a', onDrive),
        'a',
        autoSave: true,
      );

      final used = withWorkbookRenamed(
        withWorkbookOpened(workbooks, (id: 'a', name: 'Budget'), at: monday),
        'a',
        'Budget 2027',
      );
      expect(used.single.driveFile, onDrive);
      expect(used.single.autoSave, isTrue);
      expect(decodeWorkbookCatalog(encodeWorkbookCatalog(used)), used);
      expect(
        encodeWorkbookCatalog([entry('a', 'Budget', sunday)]),
        isNot(contains('driveFile')),
      );
    });

    test('un fichier de Google Drive illisible laisse celui du disque', () {
      final read = decodeWorkbookCatalog(
        '{"version": 1, "workbooks": ['
        '{"id": "a", "name": "A", "lastOpenedAt": 0, "file": "/home/u/a", '
        '"driveFile": {"id": "fichier-1", "name": "A.excellium"}},'
        '{"id": "b", "name": "B", "lastOpenedAt": 0, "file": "/home/u/b", '
        '"driveFile": {"id": "fichier-2", "name": "B.excellium", '
        '"revision": "révision-1"}}'
        ']}',
      );

      expect(read.first.driveFile, isNull);
      expect(read.first.fileLocation, '/home/u/a');
      expect(read.last.driveFile?.id, 'fichier-2');
      expect(read.last.fileLocation, isNull);
    });

    test('la sauvegarde automatique ne touche que le classeur visé, et reste '
        'quand il est rouvert, renommé ou enregistré ailleurs', () {
      final workbooks = [
        entry('a', 'Budget', sunday, file: '/home/u/budget.excellium'),
        entry('b', 'Notes', sunday),
      ];
      final withAutoSave = withWorkbookAutoSave(workbooks, 'a', autoSave: true);
      expect(withAutoSave.map((workbook) => workbook.autoSave), [true, false]);

      final changed = withWorkbookFile(
        withWorkbookRenamed(
          withWorkbookOpened(withAutoSave, (
            id: 'a',
            name: 'Budget',
          ), at: monday),
          'a',
          'Budget 2027',
        ),
        'a',
        '/media/clé/budget.excellium',
      );
      expect(changed.first.autoSave, isTrue);
      expect(
        withWorkbookAutoSave(changed, 'a', autoSave: false).first.autoSave,
        isFalse,
      );
    });

    test('la sauvegarde automatique n\'est écrite que si elle est active', () {
      expect(
        encodeWorkbookCatalog([entry('a', 'Budget', sunday)]),
        isNot(contains('autoSave')),
      );
      expect(
        decodeWorkbookCatalog(
          '{"version": 1, "workbooks": ['
          '{"id": "a", "name": "A", "lastOpenedAt": 0, "autoSave": true},'
          '{"id": "b", "name": "B", "lastOpenedAt": 0, "autoSave": "oui"}'
          ']}',
        ).map((workbook) => workbook.autoSave),
        [true, false],
      );
    });

    test('le dernier ouvert vient en premier', () {
      expect(
        byMostRecentlyOpened([
          entry('a', 'Ancien', DateTime(2026, 11, 2)),
          entry('b', 'Récent', monday),
          entry('c', 'Hier', sunday),
        ]).map((workbook) => workbook.id),
        ['b', 'c', 'a'],
      );
    });

    test('la liste se relit à l\'identique', () {
      final workbooks = [
        entry('excellium', 'Classeur', sunday),
        entry(
          'classeur-1',
          'Budget « 2027 »',
          monday,
          file: r'C:\Users\u\Documents\budget.excellium',
        ),
        entry(
          'classeur-2',
          'Notes',
          monday,
          file: '/home/u/notes.excellium',
        ).copyWith(autoSave: true),
      ];
      expect(
        decodeWorkbookCatalog(encodeWorkbookCatalog(workbooks)),
        workbooks,
      );
    });

    test('un texte illisible donne une liste vide, une entrée illisible est '
        'laissée de côté', () {
      expect(decodeWorkbookCatalog(''), isEmpty);
      expect(decodeWorkbookCatalog('{"workbooks": '), isEmpty);
      expect(decodeWorkbookCatalog('[1, 2]'), isEmpty);
      expect(
        decodeWorkbookCatalog(
          '{"version": 1, "workbooks": ['
          '{"id": "a", "name": "Budget", "lastOpenedAt": 0, "file": 3},'
          '{"id": "b", "name": 3, "lastOpenedAt": 0},'
          '{"id": "c"}'
          ']}',
        ),
        [entry('a', 'Budget', DateTime.fromMillisecondsSinceEpoch(0))],
      );
    });

    test('un nom de classeur donne un nom de fichier, et inversement', () {
      expect(workbookFileNameFor('Budget 2027'), 'Budget 2027.excellium');
      expect(
        workbookFileNameFor('Budget/2027: T1'),
        'Budget-2027- T1.excellium',
      );
      expect(workbookFileNameFor('  '), 'classeur.excellium');
      expect(workbookNameFromFileName('budget.excellium'), 'budget');
      expect(workbookNameFromFileName('Budget.EXCELLIUM'), 'Budget');
      expect(workbookNameFromFileName('notes.json'), 'notes.json');
      expect(workbookNameFromFileName('.excellium'), newWorkbookName);
    });
  });

  group('classeur ouvert au lancement', () {
    late FakeWorkbookCatalog catalog;
    late FakeWorkbookStorage storage;
    late List<String> waitedFor;

    setUp(() {
      catalog = FakeWorkbookCatalog();
      storage = FakeWorkbookStorage();
      waitedFor = [];
    });

    /// The other window closes as soon as this one waits for it.
    Future<WorkbookIdentity> start(String? requested) => lockWorkbookToOpen(
      requested: requested,
      catalog: catalog,
      storage: storage,
      waitForLock: (workbook) async {
        waitedFor.add(workbook.id);
        storage.heldElsewhere.remove(workbook.id);
        return (await storage.tryLock(workbook.id))!;
      },
    );

    test('sans liste, le classeur des versions précédentes', () async {
      expect(await start(null), firstWorkbook);
      expect(storage.heldHere, {firstWorkbook.id});
      expect(waitedFor, isEmpty);
    });

    test('sans demande, le dernier ouvert', () async {
      catalog.workbooks = [
        entry('a', 'Ancien', DateTime(2026, 11, 2)),
        entry('b', 'Récent', DateTime(2026, 12, 6)),
      ];
      expect(await start(null), (id: 'b', name: 'Récent'));
      expect(storage.heldHere, {'b'});
    });

    test(
      'sans demande, le dernier ouvert qui ne l\'est pas ailleurs',
      () async {
        catalog.workbooks = [
          entry('a', 'Ancien', DateTime(2026, 11, 2)),
          entry('b', 'Récent', DateTime(2026, 12, 6)),
        ];
        storage.heldElsewhere.add('b');
        expect(await start(null), (id: 'a', name: 'Ancien'));
        expect(storage.heldHere, {'a'});
        expect(waitedFor, isEmpty);
      },
    );

    test(
      'tous ouverts ailleurs : un nouveau classeur, sous un nom libre',
      () async {
        catalog.workbooks = [
          entry('a', 'Classeur', DateTime(2026, 11, 2)),
          entry('b', 'Budget', DateTime(2026, 12, 6)),
        ];
        storage.heldElsewhere.addAll(['a', 'b']);
        final opened = await start(null);
        expect(opened.id, startsWith('classeur-'));
        expect(opened.name, 'Classeur 2');
        expect(storage.heldHere, {opened.id});
      },
    );

    test(
      'le classeur demandé, même ouvert ailleurs : il est attendu',
      () async {
        catalog.workbooks = [
          entry('a', 'Ancien', DateTime(2026, 11, 2)),
          entry('b', 'Récent', DateTime(2026, 12, 6)),
        ];
        storage.heldElsewhere.add('a');
        expect(await start('a'), (id: 'a', name: 'Ancien'));
        expect(waitedFor, ['a']);
        expect(storage.heldHere, {'a'});
      },
    );

    test(
      'un classeur demandé qui n\'existe plus : le dernier ouvert',
      () async {
        catalog.workbooks = [entry('b', 'Récent', DateTime(2026, 12, 6))];
        expect(await start('supprimé'), (id: 'b', name: 'Récent'));
        expect(waitedFor, isEmpty);
      },
    );
  });

  group('le classeur de la fenêtre', () {
    testWidgets(
      'son ouverture est notée, sous un nom libre s\'il est nouveau',
      (tester) async {
        final store = InMemoryStore();
        final catalog = FakeWorkbookCatalog([
          entry('excellium', 'Classeur', DateTime(2026, 12, 6)),
        ]);
        final windows = FakeWorkbookWindows();
        await pumpApp(
          tester,
          store,
          openedWorkbook: (id: 'classeur-1', name: 'Classeur'),
          workbookCatalog: catalog,
          workbookWindows: windows,
        );

        expect(catalog.workbooks, [
          entry('excellium', 'Classeur', DateTime(2026, 12, 6)),
          entry('classeur-1', 'Classeur 2', testNow),
        ]);
        expect(find.text('Classeur 2'), findsOne);
        expect(windows.titles.last, 'Classeur 2 — Excellium');
      },
    );

    testWidgets('son nom donne le titre de la fenêtre', (tester) async {
      final windows = FakeWorkbookWindows();
      await pumpApp(tester, InMemoryStore(), workbookWindows: windows);

      expect(windows.titles, ['Classeur — Excellium']);
      expect(find.text('Classeur'), findsOne, reason: 'dans la barre de titre');
      expect(
        tester.getSize(find.byTooltip('Renommer le classeur')).width,
        tester.getSize(find.text('Classeur')).width + 2 * NameField.margin,
        reason: 'aussi large que le nom, pas que la place qu\'il a',
      );
    });

    testWidgets('un clic sur le nom le renomme sur place', (tester) async {
      final catalog = FakeWorkbookCatalog();
      final windows = FakeWorkbookWindows();
      await pumpApp(
        tester,
        InMemoryStore(),
        workbookCatalog: catalog,
        workbookWindows: windows,
      );

      await tester.tap(find.byTooltip('Renommer le classeur'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Nom du classeur'), findsOne);
      await tester.enterText(find.byType(NameField), '  Budget 2027 ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byType(NameField), findsNothing);
      expect(find.text('Budget 2027'), findsOne);
      expect(catalog.workbooks.single.name, 'Budget 2027');
      expect(windows.titles.last, 'Budget 2027 — Excellium');
    });

    testWidgets('un nom vide garde l\'ancien', (tester) async {
      final catalog = FakeWorkbookCatalog();
      await pumpApp(tester, InMemoryStore(), workbookCatalog: catalog);

      await tester.tap(find.byTooltip('Renommer le classeur'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(NameField), '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Classeur'), findsOne);
      expect(catalog.workbooks.single.name, 'Classeur');
    });

    testWidgets('une liste illisible n\'empêche pas d\'ouvrir le classeur', (
      tester,
    ) async {
      final catalog = FakeWorkbookCatalog()
        ..readError = const FileSystemException('accès refusé')
        ..updateError = const FileSystemException('accès refusé');
      await pumpApp(tester, InMemoryStore(), workbookCatalog: catalog);

      expect(find.text('Classeur'), findsOne);
      expect(find.text('Feuille 1'), findsOne);
    });

    testWidgets('un nom que la liste ne peut pas garder est annoncé, et '
        'l\'ancien reste', (tester) async {
      final catalog = FakeWorkbookCatalog();
      final windows = FakeWorkbookWindows();
      await pumpApp(
        tester,
        InMemoryStore(),
        workbookCatalog: catalog,
        workbookWindows: windows,
      );
      catalog.updateError = const FileSystemException('disque plein');

      await tester.tap(find.byTooltip('Renommer le classeur'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(NameField), 'Budget');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Le classeur n\'a pas pu être renommé'), findsOne);
      expect(find.textContaining('disque plein'), findsOne);
      await tester.tap(find.widgetWithText(FilledButton, 'OK'));
      await tester.pumpAndSettle();
      expect(find.text('Classeur'), findsOne);
      expect(find.text('Budget'), findsNothing);
      expect(windows.titles.last, 'Classeur — Excellium');
      expect(catalog.workbooks.single.name, 'Classeur');
    });

    testWidgets('Fichier → Renommer le classeur ouvre le même champ', (
      tester,
    ) async {
      await pumpApp(tester, InMemoryStore());

      await tester.tap(find.text('Fichier'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Renommer le classeur'));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Nom du classeur'), findsOne);
    });
  });

  group('nouveau classeur', () {
    late InMemoryStore store;
    late FakeWorkbookCatalog catalog;
    late FakeWorkbookStorage storage;
    late FakeWorkbookWindows windows;

    setUp(() {
      store = InMemoryStore();
      catalog = FakeWorkbookCatalog();
      storage = FakeWorkbookStorage();
      windows = FakeWorkbookWindows();
    });

    Future<void> createOne(WidgetTester tester) async {
      await pumpApp(
        tester,
        store,
        workbookCatalog: catalog,
        workbookStorage: storage,
        workbookWindows: windows,
      );
      await tester.tap(find.text('Fichier'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Nouveau classeur'));
      await tester.pumpAndSettle();
    }

    testWidgets('un classeur vide, ouvert dans une nouvelle fenêtre', (
      tester,
    ) async {
      await createOne(tester);

      final id = storage.stores.keys.single;
      expect(id, startsWith('classeur-'));
      expect(await storage.stores[id]!.sheets.getSheets(), isEmpty);
      expect(windows.opened, [id]);
      expect(catalog.workbooks, [
        entry(firstWorkbook.id, firstWorkbook.name, testNow),
        entry(id, 'Classeur 2', testNow),
      ]);
      expect(storage.heldHere, isEmpty, reason: 'la nouvelle fenêtre le prend');
      expect(
        find.text('« Classeur 2 » s\'ouvre dans une nouvelle fenêtre.'),
        findsOne,
      );
      // This window keeps its workbook.
      expect(find.text('Classeur'), findsOne);
    });

    testWidgets('il part du modèle choisi pour l\'assistant', (tester) async {
      const choice = AssistantChoice(modelId: 'modele-choisi', effort: 'low');
      await store.assistantChoice.saveChoice(choice);

      await createOne(tester);

      final created = storage.stores.values.single;
      expect(await created.assistantChoice.getChoice(), choice);
    });

    testWidgets('un onglet bloqué par le navigateur s\'ouvre par un bouton', (
      tester,
    ) async {
      windows = FakeWorkbookWindows(opensTabs: true)..allowed = false;

      await createOne(tester);

      expect(windows.opened, isEmpty);
      expect(find.text('« Classeur 2 » est prêt'), findsOne);
      windows.allowed = true;
      await tester.tap(
        find.widgetWithText(FilledButton, 'Ouvrir dans un nouvel onglet'),
      );
      await tester.pumpAndSettle();

      expect(windows.opened, [storage.stores.keys.single]);
      expect(find.byType(AlertDialog), findsNothing);
      // The new tab comes to the front by itself.
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('une erreur à la création est annoncée, sans rien laisser', (
      tester,
    ) async {
      storage.openError = StateError('disque plein');

      await createOne(tester);

      expect(find.text('Le classeur n\'a pas pu être créé'), findsOne);
      expect(find.textContaining('disque plein'), findsOne);
      expect(catalog.workbooks.map((w) => w.id), [firstWorkbook.id]);
      expect(storage.heldHere, isEmpty);
      expect(windows.opened, isEmpty);
    });
  });

  group('documents récents', () {
    late FakeWorkbookCatalog catalog;
    late FakeWorkbookStorage storage;
    late FakeWorkbookWindows windows;

    const archivesFile =
        '/home/utilisateur/Documents/Comptabilité/Années précédentes/'
        'Archives de la comptabilité.excellium';

    setUp(() {
      catalog = FakeWorkbookCatalog([
        entry(firstWorkbook.id, firstWorkbook.name, DateTime(2026, 12, 1)),
        entry(
          'budget',
          'Budget',
          DateTime(2026, 12, 6, 18, 30),
          file: '/home/utilisateur/budget.excellium',
        ),
        entry(
          'archives',
          'Archives',
          DateTime(2026, 11, 2, 9),
          file: archivesFile,
        ),
      ]);
      storage = FakeWorkbookStorage()..heldElsewhere.add('budget');
      storage.stores['archives'] = InMemoryStore();
      windows = FakeWorkbookWindows();
    });

    final recentDocuments = find.byType(RecentDocumentsPanel);
    final recentDocumentsItem = find.byKey(const Key('recent-documents-item'));

    Finder inList(String text) =>
        find.descendant(of: recentDocuments, matching: find.text(text));

    Future<void> showList(WidgetTester tester) async {
      await tester.tap(find.text('Fichier'));
      await tester.pumpAndSettle();
      await tester.tap(recentDocumentsItem);
      await tester.pumpAndSettle();
    }

    Future<void> start(WidgetTester tester) async {
      await pumpApp(
        tester,
        InMemoryStore(),
        workbookCatalog: catalog,
        workbookStorage: storage,
        workbookWindows: windows,
      );
      await showList(tester);
    }

    testWidgets('s\'ouvre dans un panneau à côté du menu Fichier, par une '
        'entrée marquée d\'une flèche', (tester) async {
      await start(tester);

      expect(
        find.descendant(
          of: recentDocumentsItem,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is AppIcon && widget.icon == AppIcons.chevronRight,
          ),
        ),
        findsOne,
      );
      expect(find.text('Ouvrir les documents récents'), findsOne);
      expect(recentDocuments, findsOne);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.byKey(const Key('popover-panel')),
        findsNWidgets(2),
        reason: 'le menu Fichier reste ouvert',
      );
      expect(
        tester.getTopLeft(recentDocuments).dx,
        greaterThan(tester.getTopRight(recentDocumentsItem).dx),
        reason: 'à droite du menu',
      );

      await tester.tap(recentDocumentsItem);
      await tester.pumpAndSettle();
      expect(recentDocuments, findsNothing, reason: 'un second clic le ferme');
    });

    testWidgets('liste les classeurs, le dernier ouvert en premier, et dit '
        'lesquels sont ouverts', (tester) async {
      await start(tester);

      final names = ['Classeur', 'Budget', 'Archives'];
      final tops = [
        for (final name in names) tester.getTopLeft(inList(name)).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
      expect(inList('Dans cette fenêtre'), findsOne);
      expect(inList('Ouvert dans une autre fenêtre'), findsOne);
      expect(inList('2 nov.'), findsOne);
      expect(
        find.byTooltip('Supprimer le classeur'),
        findsOne,
        reason: 'seul un classeur fermé se supprime',
      );
    });

    testWidgets('montre le chemin complet du fichier de chaque classeur qui en '
        'a un', (tester) async {
      await start(tester);

      expect(inList('/home/utilisateur/budget.excellium'), findsOne);
      expect(inList(archivesFile), findsOne);
      final path = tester.renderObject<RenderParagraph>(inList(archivesFile));
      expect(path.didExceedMaxLines, isFalse, reason: 'jamais coupé');
      expect(
        tester.getTopLeft(inList(archivesFile)).dy,
        greaterThan(tester.getTopLeft(inList('Archives')).dy),
        reason: 'sous le nom',
      );
    });

    testWidgets('dans un navigateur, on parle d\'onglets', (tester) async {
      windows = FakeWorkbookWindows(opensTabs: true);
      await start(tester);

      expect(inList('Dans cet onglet'), findsOne);
      expect(inList('Ouvert dans un autre onglet'), findsOne);
    });

    testWidgets('un clic ouvre un classeur fermé dans une nouvelle fenêtre, et '
        'ferme le menu', (tester) async {
      await start(tester);

      await tester.tap(inList('Archives'));
      await tester.pumpAndSettle();

      expect(windows.opened, ['archives']);
      expect(find.byKey(const Key('popover-panel')), findsNothing);
      expect(
        find.text('« Archives » s\'ouvre dans une nouvelle fenêtre.'),
        findsOne,
      );
    });

    testWidgets('un classeur ouvert ici ou ailleurs ne s\'ouvre pas une '
        'deuxième fois', (tester) async {
      await start(tester);

      await tester.tap(inList('Budget'));
      await tester.tap(inList('Classeur'));
      await tester.pumpAndSettle();

      expect(windows.opened, isEmpty);
      expect(recentDocuments, findsOne);
    });

    testWidgets('supprimer un classeur fermé, après confirmation', (
      tester,
    ) async {
      await start(tester);

      await tester.tap(find.byTooltip('Supprimer le classeur'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('popover-panel')), findsNothing);
      expect(find.text('Supprimer le classeur « Archives » ?'), findsOne);
      expect(find.textContaining('Ctrl+Z ne le fera pas revenir'), findsOne);
      expect(
        find.textContaining(
          'Le fichier « $archivesFile » n\'est pas supprimé.',
        ),
        findsOne,
      );
      expect(storage.stores, contains('archives'));
      await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
      await tester.pumpAndSettle();

      expect(storage.stores, isNot(contains('archives')));
      expect(catalog.workbooks.map((w) => w.id), isNot(contains('archives')));
      expect(storage.heldHere, isEmpty);
      await showList(tester);
      expect(inList('Archives'), findsNothing);
      expect(inList('Budget'), findsOne);
    });

    testWidgets('« Annuler » garde le classeur', (tester) async {
      await start(tester);

      await tester.tap(find.byTooltip('Supprimer le classeur'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
      await tester.pumpAndSettle();

      expect(storage.stores, contains('archives'));
      await showList(tester);
      expect(inList('Archives'), findsOne);
    });

    testWidgets('un classeur ouvert ailleurs entre-temps n\'est pas supprimé', (
      tester,
    ) async {
      await start(tester);
      storage.heldElsewhere.add('archives');

      await tester.tap(find.byTooltip('Supprimer le classeur'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
      await tester.pumpAndSettle();

      expect(
        find.text('Le classeur « Archives » n\'a pas été supprimé'),
        findsOne,
      );
      expect(
        find.textContaining('Il vient d\'être ouvert dans une autre fenêtre'),
        findsOne,
      );
      expect(storage.stores, contains('archives'));
      expect(catalog.workbooks.map((w) => w.id), contains('archives'));
    });

    testWidgets('une suppression qui échoue est annoncée, et rend le '
        'classeur aussitôt', (tester) async {
      storage.deleteError = StateError('fichier occupé');
      await start(tester);

      await tester.tap(find.byTooltip('Supprimer le classeur'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
      await tester.pumpAndSettle();

      expect(
        find.text('Le classeur « Archives » n\'a pas pu être supprimé'),
        findsOne,
      );
      expect(find.textContaining('fichier occupé'), findsOne);
      expect(
        storage.heldHere,
        isEmpty,
        reason: 'une autre fenêtre peut l\'ouvrir pendant le message',
      );
      expect(catalog.workbooks.map((w) => w.id), contains('archives'));
    });

    testWidgets('un classeur qui ne peut pas s\'ouvrir est annoncé', (
      tester,
    ) async {
      windows.openError = const ProcessException('excellium_app', []);
      await start(tester);

      await tester.tap(inList('Archives'));
      await tester.pumpAndSettle();

      expect(
        find.text('Le classeur « Archives » n\'a pas pu être ouvert'),
        findsOne,
      );
      expect(find.textContaining('excellium_app'), findsOne);
      expect(windows.opened, isEmpty);
    });

    testWidgets('une liste illisible est annoncée dans le panneau', (
      tester,
    ) async {
      catalog.readError = const FileSystemException('accès refusé');
      await start(tester);

      expect(
        find.descendant(
          of: recentDocuments,
          matching: find.textContaining(
            'La liste des documents récents n\'a pas pu être lue.',
          ),
        ),
        findsOne,
      );
      expect(find.textContaining('accès refusé'), findsOne);
    });

    testWidgets('le panneau relit la liste à chaque ouverture', (tester) async {
      await start(tester);
      expect(inList('Notes'), findsNothing);

      catalog.workbooks.add(entry('notes', 'Notes', DateTime(2026, 12, 7, 9)));
      await tester.tap(recentDocumentsItem);
      await tester.pumpAndSettle();
      await tester.tap(recentDocumentsItem);
      await tester.pumpAndSettle();

      expect(inList('Notes'), findsOne);
    });
  });
}
