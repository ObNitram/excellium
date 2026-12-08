import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/features/workbook/sheet_tabs.dart';
import 'package:excellium_app/features/workbook/workbook_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Renaming and deleting a sheet, deleting a column or a row.
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> openTasks(WidgetTester tester) async {
    container = await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<List<String>> sheetNames() async => [
    for (final sheet in await book.store.sheets.getSheets()) sheet.name,
  ];

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
    await tester.pumpAndSettle();
  }

  group('feuille', () {
    final field = find.byType(NameField);

    EditableText editable(WidgetTester tester) => tester.widget<EditableText>(
      find.descendant(of: field, matching: find.byType(EditableText)),
    );

    bool canUndo(WidgetTester tester) =>
        tester
            .widget<IconBtn>(
              find.ancestor(
                of: find.byTooltip('Annuler (Ctrl+Z)'),
                matching: find.byType(IconBtn),
              ),
            )
            .onPressed !=
        null;

    Future<void> doubleClick(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    Future<void> submit(WidgetTester tester, String name) async {
      await tester.enterText(field, name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    /// The field is open in the tab bar, with its text ready to be replaced.
    void expectRenaming(WidgetTester tester, String name) {
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.descendant(of: find.byType(SheetTabs), matching: field),
        findsOne,
      );
      final text = editable(tester);
      expect(text.focusNode.hasFocus, isTrue);
      expect(text.controller.text, name);
      expect(text.controller.selection.start, 0);
      expect(text.controller.selection.end, name.length);
    }

    testWidgets('double-cliquer un onglet le renomme, dans l\'onglet', (
      tester,
    ) async {
      await openTasks(tester);
      final before = tester.getTopLeft(find.text('Tâches'));

      await doubleClick(tester, 'Tâches');
      expectRenaming(tester, 'Tâches');
      // The text does not move when it turns into an input field.
      final text = tester.getTopLeft(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(text.dx, moreOrLessEquals(before.dx, epsilon: 0.1));

      await submit(tester, ' Projets ');
      expect(field, findsNothing);
      expect(await sheetNames(), ['Équipe', 'Projets']);
      expect(find.text('Projets'), findsOneWidget);
    });

    testWidgets('double-cliquer un autre onglet l\'affiche et le renomme', (
      tester,
    ) async {
      await openTasks(tester);
      await doubleClick(tester, 'Équipe');
      expectRenaming(tester, 'Équipe');

      await submit(tester, 'Personnes');
      expect(await sheetNames(), ['Personnes', 'Tâches']);
      expect(find.byTooltip('Options de la feuille Personnes'), findsOne);
    });

    testWidgets('le menu de l\'onglet ouvre le champ', (tester) async {
      await openTasks(tester);

      await tester.tap(find.byTooltip('Options de la feuille Tâches'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Renommer'));
      await tester.pumpAndSettle();
      expectRenaming(tester, 'Tâches');
      await submit(tester, 'Suivi');

      expect(await sheetNames(), ['Équipe', 'Suivi']);
    });

    testWidgets(
      'le menu Fichier ouvre le champ dans l\'onglet',
      (tester) async {
        await openTasks(tester);
        await tester.tap(cell('A1'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Fichier'));
        await tester.pumpAndSettle();
        await tester.tap(inPanel('Renommer la feuille'));
        await tester.pumpAndSettle();
        expectRenaming(tester, 'Tâches');
        await submit(tester, 'Suivi');

        expect(await sheetNames(), ['Équipe', 'Suivi']);
        // The cell is still selected, and the workbook shortcuts work again.
        expect(editReference('Tâche:1'), findsOne);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(await sheetNames(), ['Équipe', 'Tâches']);
      },
      // The focus of a field follows other rules on desktop than on Android,
      // the default mode of the tests (see menu_focus_test.dart).
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('depuis le menu Fichier, un onglet hors de vue est amené à '
        'l\'écran', (tester) async {
      for (var i = 0; i < 12; i++) {
        await book.service.createSheet(name: 'Feuille numéro $i');
      }
      container = await pumpApp(tester, book.store, size: const Size(700, 900));
      await tester.tap(find.text('Fichier'));
      await tester.pumpAndSettle();
      container
          .read(chosenSheetIdProvider.notifier)
          .choose((await book.store.sheets.getSheets()).last.id);
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Renommer la feuille'));
      await tester.pumpAndSettle();

      expectRenaming(tester, 'Feuille numéro 11');
      final rect = tester.getRect(field);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(700));
    });

    testWidgets('Échap abandonne le renommage', (tester) async {
      await openTasks(tester);
      await doubleClick(tester, 'Tâches');
      await tester.enterText(field, 'Projets');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(field, findsNothing);
      expect(await sheetNames(), ['Équipe', 'Tâches']);
      expect(canUndo(tester), isFalse);
    });

    testWidgets('cliquer ailleurs enregistre : une cellule, un autre onglet, '
        'le vide', (tester) async {
      await openTasks(tester);

      await doubleClick(tester, 'Tâches');
      await tester.enterText(field, 'Un');
      await tester.tap(cell('A2'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(await sheetNames(), ['Équipe', 'Un']);
      expect(editReference('Tâche:2'), findsOne);

      await doubleClick(tester, 'Un');
      await tester.enterText(field, 'Deux');
      await tester.tapAt(const Offset(1500, 600));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(await sheetNames(), ['Équipe', 'Deux']);

      await doubleClick(tester, 'Deux');
      await tester.enterText(field, 'Trois');
      await tester.tap(find.text('Équipe'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(await sheetNames(), ['Équipe', 'Trois']);
      expect(find.byTooltip('Options de la feuille Équipe'), findsOne);
    });

    testWidgets('cliquer dans le champ, même au bord, continue la saisie', (
      tester,
    ) async {
      await openTasks(tester);
      await doubleClick(tester, 'Tâches');
      final rect = tester.getRect(field);

      for (final at in [
        rect.center,
        rect.topLeft + const Offset(2, 2),
        rect.bottomRight - const Offset(2, 2),
      ]) {
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(field, findsOne, reason: 'clic en $at');
        expect(editable(tester).focusNode.hasFocus, isTrue);
      }
    });

    testWidgets('un nom vide, ou le même, ne change rien', (tester) async {
      await openTasks(tester);

      for (final name in ['  ', 'Tâches']) {
        await doubleClick(tester, 'Tâches');
        await submit(tester, name);

        expect(field, findsNothing);
        expect(await sheetNames(), ['Équipe', 'Tâches']);
        expect(canUndo(tester), isFalse, reason: 'nom « $name »');
      }
    });

    testWidgets('la fin d\'un renommage n\'interrompt pas le suivant', (
      tester,
    ) async {
      await openTasks(tester);
      final sheets = await book.store.sheets.getSheets();
      final renaming = container.read(renamingSheetProvider.notifier);

      renaming.start(sheets.first.id);
      renaming.start(sheets.last.id);
      renaming.stop(sheets.first.id);
      await tester.pumpAndSettle();

      expectRenaming(tester, 'Tâches');
      renaming.stop(sheets.last.id);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
    });

    testWidgets('un renommage s\'annule d\'un coup', (tester) async {
      await openTasks(tester);
      await doubleClick(tester, 'Tâches');
      await submit(tester, 'Projets');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(await sheetNames(), ['Équipe', 'Tâches']);
      expect(canUndo(tester), isFalse);
    });

    testWidgets('le champ s\'élargit avec le texte, jusqu\'à une limite', (
      tester,
    ) async {
      await openTasks(tester);
      await doubleClick(tester, 'Tâches');
      final start = tester.getSize(field).width;

      await tester.enterText(field, 'Suivi des tâches');
      await tester.pumpAndSettle();
      final wider = tester.getSize(field).width;
      expect(wider, greaterThan(start));

      await tester.enterText(field, 'Un nom vraiment interminable ' * 6);
      await tester.pumpAndSettle();
      expect(tester.getSize(field).width, 240);

      // Shorter than the initial name, it does not shrink.
      await tester.enterText(field, 'T');
      await tester.pumpAndSettle();
      expect(tester.getSize(field).width, start);
    });

    testWidgets('le menu de l\'onglet s\'ouvre au-dessus de la barre', (
      tester,
    ) async {
      await openTasks(tester);

      await tester.tap(find.byTooltip('Options de la feuille Tâches'));
      await tester.pumpAndSettle();

      final panel = tester.getRect(find.byKey(const Key('popover-panel')));
      final tab = tester.getRect(
        find.byTooltip('Options de la feuille Tâches'),
      );
      expect(panel.bottom, lessThanOrEqualTo(tab.top));
      expect(panel.top, greaterThan(0));
    });

    testWidgets('chaque onglet montre la flèche de son menu, actif ou non', (
      tester,
    ) async {
      await openTasks(tester);

      expect(find.byTooltip('Options de la feuille Tâches'), findsOne);
      expect(find.byTooltip('Options de la feuille Équipe'), findsOne);
    });

    testWidgets('le menu d\'un onglet inactif renomme et supprime sa feuille '
        'sans l\'afficher', (tester) async {
      await openTasks(tester);

      await tester.tap(find.byTooltip('Options de la feuille Équipe'));
      await tester.pumpAndSettle();
      expect(container.read(activeSheetProvider)!.name, 'Tâches');
      await tester.tap(inPanel('Renommer'));
      await tester.pumpAndSettle();
      expectRenaming(tester, 'Équipe');
      await submit(tester, 'Personnes');
      expect(await sheetNames(), ['Personnes', 'Tâches']);
      expect(container.read(activeSheetProvider)!.name, 'Tâches');

      await tester.tap(find.byTooltip('Options de la feuille Personnes'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Supprimer la feuille'));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer la feuille « Personnes » ?'), findsOneWidget);
      await confirm(tester);

      expect(await sheetNames(), ['Tâches']);
      expect(container.read(activeSheetProvider)!.name, 'Tâches');
      expect(cell('A1'), findsOneWidget);
    });

    group('clic droit', () {
      final menu = find.byKey(const Key('popover-panel'));

      Finder nameOfTab(String name) => find.descendant(
        of: find.byType(SheetTabs),
        matching: find.text(name),
      );

      Future<void> rightClick(WidgetTester tester, Finder target) async {
        await tester.tap(
          target,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
      }

      testWidgets('sur le nom d\'un onglet, ouvre son menu là où sa flèche '
          'l\'ouvre', (tester) async {
        await openTasks(tester);
        await tester.tap(find.byTooltip('Options de la feuille Tâches'));
        await tester.pumpAndSettle();
        final openedByTheArrow = tester.getRect(menu);
        await tester.tap(find.byTooltip('Options de la feuille Tâches'));
        await tester.pumpAndSettle();
        expect(menu, findsNothing);

        await rightClick(tester, nameOfTab('Tâches'));

        expect(tester.getRect(menu), openedByTheArrow);
        expect(inPanel('Renommer'), findsOne);
        expect(inPanel('Supprimer la feuille'), findsOne);
      });

      testWidgets('sur un onglet inactif, ouvre son menu sans afficher sa '
          'feuille, et ce menu agit sur elle', (tester) async {
        await openTasks(tester);

        await rightClick(tester, nameOfTab('Équipe'));
        expect(container.read(activeSheetProvider)!.name, 'Tâches');
        await tester.tap(inPanel('Renommer'));
        await tester.pumpAndSettle();
        expectRenaming(tester, 'Équipe');
        await submit(tester, 'Personnes');

        expect(await sheetNames(), ['Personnes', 'Tâches']);
        expect(container.read(activeSheetProvider)!.name, 'Tâches');
      });

      testWidgets('sur la flèche, ouvre le menu, et le referme la fois '
          'suivante', (tester) async {
        await openTasks(tester);
        final arrow = find.byTooltip('Options de la feuille Tâches');

        await rightClick(tester, arrow);
        expect(inPanel('Renommer'), findsOne);

        await rightClick(tester, arrow);
        expect(menu, findsNothing);
      });

      testWidgets('sur le nom d\'un onglet dont le menu est déjà ouvert, le '
          'laisse ouvert', (tester) async {
        await openTasks(tester);
        await rightClick(tester, nameOfTab('Tâches'));
        expect(menu, findsOne);

        await rightClick(tester, nameOfTab('Tâches'));

        expect(inPanel('Renommer'), findsOne);
      });

      testWidgets('sur un autre onglet, ferme le menu ouvert et ouvre le '
          'sien', (tester) async {
        await openTasks(tester);
        await rightClick(tester, nameOfTab('Tâches'));
        final first = tester.getRect(menu);

        await rightClick(tester, nameOfTab('Équipe'));

        expect(menu, findsOne);
        expect(tester.getRect(menu).left, lessThan(first.left));
      });

      testWidgets('un clic gauche sur le nom affiche toujours la feuille, '
          'sans ouvrir de menu', (tester) async {
        await openTasks(tester);

        await tester.tap(nameOfTab('Équipe'));
        await tester.pumpAndSettle();

        expect(menu, findsNothing);
        expect(container.read(activeSheetProvider)!.name, 'Équipe');
      });
    });

    testWidgets('supprimer une feuille demande confirmation', (tester) async {
      await openTasks(tester);

      await tester.tap(find.byTooltip('Options de la feuille Tâches'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Supprimer la feuille'));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer la feuille « Tâches » ?'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
      await tester.pumpAndSettle();
      expect(await sheetNames(), ['Équipe', 'Tâches']);

      await tester.tap(find.byTooltip('Options de la feuille Tâches'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Supprimer la feuille'));
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(await sheetNames(), ['Équipe']);
      expect(find.text('Camille Martin'), findsOneWidget);
      expect(find.text('Tâches'), findsNothing);
    });

    testWidgets('la confirmation annonce les références qui seront vidées', (
      tester,
    ) async {
      container = await pumpApp(tester, book.store);

      await tester.tap(find.byTooltip('Options de la feuille Équipe'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Supprimer la feuille'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('La colonne « Responsable » (Tâches)'),
        findsOneWidget,
      );
      await confirm(tester);

      expect(await sheetNames(), ['Tâches']);
      final column = await book.column('Responsable');
      expect(column.reference?.targetSheetId, isNull);
      expect(await book.cell(0, 'Responsable'), isNull);
    });

    testWidgets('la dernière feuille ne se supprime pas', (tester) async {
      await book.service.deleteSheet(book.team.id);
      container = await pumpApp(tester, book.store);

      await tester.tap(find.byTooltip('Options de la feuille Tâches'));
      await tester.pumpAndSettle();
      expect(
        inPanel('Un classeur garde toujours au moins une feuille.'),
        findsOneWidget,
      );
      await tester.tap(inPanel('Supprimer la feuille'));
      await tester.pumpAndSettle();

      expect(find.text('Supprimer la feuille « Tâches » ?'), findsNothing);
      expect(await sheetNames(), ['Tâches']);
    });
  });

  group('colonne', () {
    Future<void> deleteFromMenu(WidgetTester tester, String column) async {
      await openColumnMenu(tester, column);
      await tester.ensureVisible(inPanel('Supprimer la colonne'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Supprimer la colonne'));
      await tester.pumpAndSettle();
    }

    testWidgets('supprimer une colonne depuis son menu', (tester) async {
      await openTasks(tester);

      await deleteFromMenu(tester, 'Budget');
      expect(find.text('Supprimer la colonne « Budget » ?'), findsOneWidget);
      expect(
        find.textContaining(
          'Les 3 valeurs qu\'elle contient seront supprimées',
        ),
        findsOneWidget,
      );
      await confirm(tester);

      expect([
        for (final c in await book.columns()) c.name,
      ], isNot(contains('Budget')));
      expect(find.text('Budget'), findsNothing);
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
    });

    testWidgets('annuler garde la colonne', (tester) async {
      await openTasks(tester);

      await deleteFromMenu(tester, 'Budget');
      await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
      await tester.pumpAndSettle();

      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    });

    testWidgets('la colonne supprimée sort de la vue en cours', (tester) async {
      await openTasks(tester);
      final budget = await book.column('Budget');
      container.read(viewSpecProvider(book.tasks.id).notifier)
        ..toggleSort(budget.id, ascending: true)
        ..setFilter(budget.id, const NumberRange(min: 800));
      await tester.pumpAndSettle();
      expect(find.text('Budget ≥ 800'), findsOneWidget);

      await deleteFromMenu(tester, 'Budget');
      await confirm(tester);

      expect(container.read(viewSpecProvider(book.tasks.id)).isFull, isTrue);
      expect(find.text('Vue : complète'), findsOneWidget);
      // All the rows are displayed again, in their order.
      expect(
        [
          for (final row in container.read(visibleRowsProvider(book.tasks.id)))
            row.position,
        ],
        [0, 1, 2],
      );
    });

    testWidgets('supprimer la colonne des étapes quitte proprement le kanban', (
      tester,
    ) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Statut');
      await tester.tap(find.text('Utiliser comme vue Kanban'));
      await tester.pumpAndSettle();
      // Back to the grid to reach the menu of the column.
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setLayout(const ViewLayout.grid());
      await tester.pumpAndSettle();

      await deleteFromMenu(tester, 'Statut');
      await confirm(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setLayout(const ViewLayout.kanban());
      await tester.pumpAndSettle();

      // The 1 – n reference left provides the steps instead.
      expect(find.text('Étapes : Responsable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('la dernière colonne ne se supprime pas', (tester) async {
      final columns = await book.columns(book.team);
      await book.service.deleteColumn(columns[1]);
      container = await pumpApp(tester, book.store);

      await openColumnMenu(tester, 'Nom');
      await tester.ensureVisible(inPanel('Supprimer la colonne'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Supprimer la colonne'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Supprimer la colonne « Nom »'), findsNothing);
      expect(await book.columns(book.team), hasLength(1));
    });
  });

  group('ligne', () {
    testWidgets('supprimer une ligne remplie demande confirmation', (
      tester,
    ) async {
      await openTasks(tester);

      await openRowMenu(tester, 2);
      await tester.tap(inPanel('Supprimer la ligne 2'));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer la ligne 2 ?'), findsOneWidget);
      await confirm(tester);

      final rows = await book.rows();
      expect(rows, hasLength(2));
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
      expect(await book.cell(1, 'Tâche'), const TextValue('Atelier client'));
      expect(find.text('Import CSV'), findsNothing);
    });

    testWidgets('une ligne vide se supprime sans confirmation', (tester) async {
      await book.store.rows.addRow(book.tasks.id);
      await openTasks(tester);

      await openRowMenu(tester, 4);
      await tester.tap(inPanel('Supprimer la ligne 4'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('la ligne supprimée sort des références qui la visaient', (
      tester,
    ) async {
      container = await pumpApp(tester, book.store);
      // "Équipe" sheet: Camille Martin is in charge of "Maquette".
      await openRowMenu(tester, 1);
      await tester.tap(inPanel('Supprimer la ligne 1'));
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(await book.cell(0, 'Responsable'), isNull);
      final people = await book.rows(book.team);
      expect(await book.cell(1, 'Responsable'), ReferenceValue([people[0].id]));
    });

    testWidgets('Édition › Supprimer la ligne : la ligne entière '
        'sélectionnée', (tester) async {
      await openTasks(tester);
      await tester.tap(rowNumber(2));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Édition'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Supprimer la ligne 2'));
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(await book.rows(), hasLength(2));
      expect(find.text('Import CSV'), findsNothing);
      expect(find.byKey(const Key('edit-reference')), findsNothing);
    });

    testWidgets('supprimer la ligne sélectionnée vide la barre d\'édition', (
      tester,
    ) async {
      await openTasks(tester);
      await tester.tap(cell('A2'));
      await tester.pumpAndSettle();
      expect(editReference('Tâche:2'), findsOneWidget);

      await openRowMenu(tester, 2);
      await tester.tap(inPanel('Supprimer la ligne 2'));
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(find.byKey(const Key('edit-reference')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
