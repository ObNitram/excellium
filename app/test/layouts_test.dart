import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/calendar/calendar_view.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/grid/grid_scrollbar.dart';
import 'package:excellium_app/features/kanban/kanban_board.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/shared/drag_data.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> openTasks(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    container = await pumpApp(tester, book.store, overrides: overrides);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseLayout(WidgetTester tester, String name) async {
    await tester.tap(find.textContaining('Affichage : '));
    await tester.pumpAndSettle();
    await tester.tap(inPanel(name));
    await tester.pumpAndSettle();
  }

  Future<void> dragTo(WidgetTester tester, Offset from, Offset to) async {
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(to);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();
  }

  group('kanban', () {
    testWidgets('les catégories deviennent des étapes, les lignes des cartes', (
      tester,
    ) async {
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');

      expect(find.text('Affichage : Kanban'), findsOneWidget);
      expect(find.text('Étapes : Statut'), findsOneWidget);
      // The steps follow the order defined on the column.
      final lanes = ['À faire', 'En cours', 'Terminé'];
      final xs = [
        for (final lane in lanes) tester.getTopLeft(find.text(lane)).dx,
      ];
      expect(xs, orderedEquals([...xs]..sort()));
      expect(find.bySemanticsLabel(RegExp('^Carte Maquette')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Carte Import CSV')),
        findsOneWidget,
      );
      // The other values of the row are on the card, with their name. Thousands
      // are separated by a non-breaking space.
      expect(find.text('Budget : 1\u00a0200'), findsOneWidget);
      expect(find.text('Échéance : 04/12/2026'), findsOneWidget);
      // Every displayed column is on the card, the last ones included.
      expect(find.text('Responsable : Camille Martin'), findsOneWidget);
    });

    testWidgets('glisser une carte vers une étape change la catégorie', (
      tester,
    ) async {
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');
      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));

      await dragTo(
        tester,
        tester.getCenter(find.text('Import CSV')),
        tester.getCenter(find.text('Terminé')) + const Offset(0, 60),
      );

      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
    });

    testWidgets('lâchée dans une étape, une carte ne revient pas dans la '
        'sienne le temps que la base la renvoie', (tester) async {
      await openTasks(tester, overrides: [rowsReadAgainLater(book.store)]);
      await chooseLayout(tester, 'Kanban');
      bool inDone() {
        final card = tester.getCenter(
          find.bySemanticsLabel(RegExp('^Carte Import CSV')),
        );
        final done = tester.getCenter(find.text('Terminé')).dx;
        final toDo = tester.getCenter(find.text('À faire')).dx;
        return (card.dx - done).abs() < (card.dx - toDo).abs();
      }

      final from = tester.getCenter(find.text('Import CSV'));
      final gesture = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(
        tester.getCenter(find.text('Terminé')) + const Offset(0, 60),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pump();
      expect(inDone(), isTrue);

      await tester.pumpAndSettle();
      expect(inDone(), isTrue);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
    });

    /// Cards titled "Longue 0", "Longue 1"… in [step], enough of them to make
    /// it taller than the window.
    Future<void> addLongCards(String step, {int count = 12}) async {
      final status = await book.column('Statut');
      final title = await book.column('Tâche');
      for (var index = 0; index < count; index++) {
        final row = await book.service.addRow(book.tasks.id);
        await book.service.setValue(row, title, TextValue('Longue $index'));
        await book.service.setValue(row, status, CategoryValue.single(step));
      }
    }

    testWidgets(
      'une longue étape défile seule ; une carte de son bas se dépose '
      'à sa hauteur dans une étape courte, qui s\'allume jusque sous le '
      'pointeur',
      (tester) async {
        await addLongCards('À faire');
        await openTasks(tester);
        await chooseLayout(tester, 'Kanban');
        final doneHeader = tester.getRect(find.text('Terminé'));
        // With the mouse wheel, over the cards of "À faire".
        final wheel = TestPointer(1, PointerDeviceKind.mouse)
          ..hover(tester.getCenter(find.text('Import CSV')));
        while (find.text('Longue 11').hitTestable().evaluate().isEmpty) {
          await tester.sendEventToBinding(wheel.scroll(const Offset(0, 200)));
          await tester.pumpAndSettle();
        }
        // The other steps and the headers stay in place.
        expect(tester.getRect(find.text('Terminé')), doneHeader);
        expect(find.text('À faire').hitTestable(), findsOneWidget);
        final from = tester.getCenter(find.text('Longue 11'));
        final besideInDone = Offset(doneHeader.center.dx, from.dy);

        final gesture = await tester.startGesture(from);
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.moveTo(besideInDone + const Offset(0, 5));
        await tester.pump(const Duration(milliseconds: 50));
        await gesture.moveTo(besideInDone);
        await tester.pump(const Duration(milliseconds: 50));
        final litStep = find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.decoration is BoxDecoration &&
              (widget.decoration! as BoxDecoration).color ==
                  AppColors.accentTint12,
        );
        expect(litStep, findsOneWidget);
        expect(tester.getRect(litStep).contains(besideInDone), isTrue);
        await gesture.up();
        await tester.pumpAndSettle();

        final title = await book.column('Tâche');
        final moved = (await book.rows()).indexWhere(
          (row) => row[title.id] == const TextValue('Longue 11'),
        );
        expect(
          await book.cell(moved, 'Statut'),
          CategoryValue.single('Terminé'),
        );
      },
    );

    testWidgets('une étape plus haute que la fenêtre ne déborde pas quand des '
        'cartes y arrivent', (tester) async {
      await addLongCards('À faire');
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');

      await addLongCards('À faire', count: 3);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // Import CSV, then 12 and 3 long cards.
      expect(find.text('16'), findsOneWidget);
    });

    testWidgets('un titre long tient sur une ligne : toutes les cartes ont la '
        'même hauteur', (tester) async {
      final title = await book.column('Tâche');
      await book.store.rows.setCell(
        (await book.rows())[0].id,
        title.id,
        const TextValue(
          'Maquette de la page d\'accueil, avec le menu, la recherche et le '
          'pied de page revus',
        ),
      );
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');

      final long = tester.getRect(find.bySemanticsLabel(RegExp('^Carte Maq')));
      final short = tester.getRect(
        find.bySemanticsLabel(RegExp('^Carte Import CSV')),
      );
      expect(long.height, short.height);
    });

    testWidgets('déplacer une étape change l\'ordre des catégories', (
      tester,
    ) async {
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');

      await tester.tap(
        find.byTooltip('Déplacer l\'étape À faire vers la droite'),
      );
      await tester.pumpAndSettle();

      expect((await book.column('Statut')).categoryNames, [
        'En cours',
        'À faire',
        'Terminé',
      ]);
    });

    testWidgets('une ligne sans catégorie va dans « Sans étape »', (
      tester,
    ) async {
      final status = await book.column('Statut');
      await book.store.rows.setCell((await book.rows())[2].id, status.id, null);
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');

      expect(find.text('Sans étape'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Carte Atelier client')),
        findsOneWidget,
      );
    });

    testWidgets('les filtres de la vue s\'appliquent aux cartes', (
      tester,
    ) async {
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(
            (await book.column('Budget')).id,
            const NumberRange(min: 1000),
          );
      await chooseLayout(tester, 'Kanban');

      expect(find.bySemanticsLabel(RegExp('^Carte Maquette')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Carte Import CSV')), findsNothing);
      // The step stays displayed even if the filter empties it.
      expect(find.text('À faire'), findsOneWidget);
    });

    testWidgets('« Utiliser comme vue Kanban » depuis le menu de la colonne', (
      tester,
    ) async {
      await openTasks(tester);

      await openColumnMenu(tester, 'Statut');
      await tester.tap(find.text('Utiliser comme vue Kanban'));
      await tester.pumpAndSettle();

      expect(find.text('Affichage : Kanban'), findsOneWidget);
      expect(find.text('Étapes : Statut'), findsOneWidget);
    });

    testWidgets('sans colonne catégorie ni référence 1 – n, un message '
        'explique quoi faire', (tester) async {
      container = await pumpApp(tester, book.store);
      // The "Équipe" sheet only has Text columns.
      await chooseLayout(tester, 'Kanban');

      expect(
        find.text(
          'Aucune colonne de type « Catégorie unique », ni de référence '
          '1 – n, dans cette feuille. Donnez ce type, ou une référence 1 – n, '
          'à une colonne pour l\'utiliser comme étapes du kanban.',
        ),
        findsOneWidget,
      );
    });
  });

  group('étapes du kanban', () {
    Future<void> openKanban(WidgetTester tester) async {
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');
    }

    Future<void> askToDelete(WidgetTester tester, String step) async {
      await tester.tap(find.byTooltip('Supprimer l\'étape $step'));
      await tester.pumpAndSettle();
    }

    Future<void> answer(WidgetTester tester, String buttonLabel) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(buttonLabel),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('une étape reste affichée quand sa dernière carte la '
        'quitte', (tester) async {
      // As the assistant does, or a change of type: a category the column did
      // not have is written in a cell.
      await book.service.setValue(
        (await book.rows())[1],
        await book.column('Statut'),
        CategoryValue.ofNewCategories(['Bloqué']),
      );
      await openKanban(tester);
      expect(find.text('Bloqué'), findsOneWidget);

      await dragTo(
        tester,
        tester.getCenter(find.text('Import CSV')),
        tester.getCenter(find.text('Terminé')) + const Offset(0, 60),
      );

      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
      expect(find.text('Bloqué'), findsOneWidget);
      expect((await book.column('Statut')).categoryNames, [
        'À faire',
        'En cours',
        'Terminé',
        'Bloqué',
      ]);
    });

    testWidgets('chaque étape a sa corbeille, sauf « Sans étape »', (
      tester,
    ) async {
      final status = await book.column('Statut');
      await book.store.rows.setCell((await book.rows())[2].id, status.id, null);
      await openKanban(tester);

      for (final step in ['À faire', 'En cours', 'Terminé']) {
        expect(find.byTooltip('Supprimer l\'étape $step'), findsOneWidget);
      }
      expect(find.text('Sans étape'), findsOneWidget);
      expect(find.byTooltip('Supprimer l\'étape Sans étape'), findsNothing);
    });

    testWidgets('la question annonce ce que devient la carte de l\'étape ; '
        '« Annuler » garde l\'étape', (tester) async {
      await openKanban(tester);

      await askToDelete(tester, 'À faire');
      expect(find.text('Supprimer la catégorie « À faire » ?'), findsOneWidget);
      expect(
        find.text(
          'La ligne qui la porte n\'aura plus de catégorie. Ctrl+Z annule la '
          'suppression.',
        ),
        findsOneWidget,
      );
      expect((await book.column('Statut')).categoryNames, contains('À faire'));

      await answer(tester, 'Annuler');
      expect(find.text('À faire'), findsOneWidget);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
    });

    testWidgets('« Supprimer » retire l\'étape ; sa carte passe dans « Sans '
        'étape », et annuler rend le tout', (tester) async {
      await openKanban(tester);
      await askToDelete(tester, 'À faire');

      await answer(tester, 'Supprimer');

      expect(find.text('À faire'), findsNothing);
      expect((await book.column('Statut')).categoryNames, [
        'En cours',
        'Terminé',
      ]);
      expect(await book.categoryNamesAt(1, 'Statut'), isEmpty);
      expect(find.text('Sans étape'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Carte Import CSV')),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Annuler (Ctrl+Z)'));
      await tester.pumpAndSettle();
      expect(find.text('À faire'), findsOneWidget);
      expect(find.text('Sans étape'), findsNothing);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
      expect((await book.column('Statut')).categoryNames, [
        'À faire',
        'En cours',
        'Terminé',
      ]);
    });

    Future<void> doubleClick(WidgetTester tester, Finder target) async {
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    testWidgets('un double-clic sur le nom d\'une étape la renomme sur place '
        'et à la même place ; ses cartes la suivent', (tester) async {
      await openKanban(tester);

      await doubleClick(tester, find.text('À faire'));
      expect(find.byType(NameField), findsOneWidget);
      await tester.enterText(find.byType(NameField), 'À trier');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byType(NameField), findsNothing);
      expect(find.text('À faire'), findsNothing);
      expect((await book.column('Statut')).categoryNames, [
        'À trier',
        'En cours',
        'Terminé',
      ]);
      expect(await book.categoryNamesAt(1, 'Statut'), ['À trier']);
      final lanes = ['À trier', 'En cours', 'Terminé'];
      final xs = [
        for (final lane in lanes) tester.getTopLeft(find.text(lane)).dx,
      ];
      expect(xs, orderedEquals([...xs]..sort()));
      // The card stands under the name of its step.
      expect(
        tester
            .getTopLeft(find.bySemanticsLabel(RegExp('^Carte Import CSV')))
            .dx,
        closeTo(xs.first, 4),
      );
    });

    testWidgets('« Sans étape » ne se renomme pas', (tester) async {
      final status = await book.column('Statut');
      await book.store.rows.setCell((await book.rows())[2].id, status.id, null);
      await openKanban(tester);

      await doubleClick(tester, find.text('Sans étape'));

      expect(find.byType(NameField), findsNothing);
    });

    testWidgets('une étape sans carte se supprime en le disant', (
      tester,
    ) async {
      await book.service.addCategory(await book.column('Statut'), 'Bloqué');
      await openKanban(tester);

      await askToDelete(tester, 'Bloqué');
      expect(
        find.text('Aucune ligne ne la porte. Ctrl+Z annule la suppression.'),
        findsOneWidget,
      );
      await answer(tester, 'Supprimer');

      expect(find.text('Bloqué'), findsNothing);
      expect((await book.column('Statut')).categoryNames, [
        'À faire',
        'En cours',
        'Terminé',
      ]);
    });
  });

  group('menu d\'une carte du kanban', () {
    final menu = find.byKey(const Key('popover-panel'));

    Finder card(String title) => find.bySemanticsLabel(RegExp('^Carte $title'));

    Future<void> openKanban(
      WidgetTester tester, {
      Size size = const Size(1600, 1000),
    }) async {
      container = await pumpApp(tester, book.store, size: size);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      await chooseLayout(tester, 'Kanban');
    }

    Future<void> rightClickAt(WidgetTester tester, Offset at) async {
      await tester.tapAt(
        at,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    Future<void> chooseInMenuOf(
      WidgetTester tester,
      String title,
      String entry,
    ) async {
      await rightClickAt(tester, tester.getCenter(card(title)));
      await tester.tap(inPanel(entry));
      await tester.pumpAndSettle();
    }

    /// Where the rows of the grid scroll.
    Rect rowsWindow(WidgetTester tester) =>
        tester.getRect(find.byType(CustomScrollView).first);

    testWidgets('un clic droit sur une carte ouvre son menu, là où est le '
        'pointeur', (tester) async {
      await openKanban(tester);
      final pointer = tester.getCenter(card('Import CSV'));

      await rightClickAt(tester, pointer);

      expect(tester.getTopLeft(menu), pointer);
      expect(inPanel('Afficher dans la grille'), findsOneWidget);
      expect(inPanel('Supprimer la carte'), findsOneWidget);
      // The card is neither selected nor moved by it.
      expect(container.read(selectionProvider), isNull);
    });

    testWidgets('près du bord droit de la fenêtre, le menu s\'ouvre à gauche '
        'du pointeur', (tester) async {
      await openKanban(tester, size: const Size(900, 700));
      final pointer = tester
          .getRect(card('Atelier client'))
          .centerRight
          .translate(-6, 0);

      await rightClickAt(tester, pointer);

      final panel = tester.getRect(menu);
      expect(panel.right, lessThanOrEqualTo(900));
      expect(panel.right, closeTo(pointer.dx, 3));
      expect(panel.top, pointer.dy);
    });

    testWidgets('un clic droit sur une autre carte déplace le menu vers '
        'elle', (tester) async {
      await openKanban(tester);
      await rightClickAt(tester, tester.getCenter(card('Import CSV')));
      final other = tester.getCenter(card('Maquette'));

      await rightClickAt(tester, other);

      expect(menu, findsOneWidget);
      expect(tester.getTopLeft(menu), other);
    });

    testWidgets('un clic gauche sur la carte referme le menu et la '
        'sélectionne', (tester) async {
      await openKanban(tester);
      await rightClickAt(tester, tester.getCenter(card('Import CSV')));

      // On its title: a click on one of its values would select that value.
      await tester.tap(find.text('Import CSV'));
      await tester.pumpAndSettle();

      expect(menu, findsNothing);
      expect(
        container.read(selectionProvider),
        CellSelected(
          (await book.rows())[1].id,
          (await book.column('Tâche')).id,
        ),
      );
    });

    testWidgets('« Supprimer la carte » demande la même confirmation que '
        'dans la grille ; « Annuler » garde la carte', (tester) async {
      await openKanban(tester);

      await chooseInMenuOf(tester, 'Import CSV', 'Supprimer la carte');

      expect(menu, findsNothing);
      expect(find.text('Supprimer la ligne 2 ?'), findsOneWidget);
      expect(
        find.textContaining('Ctrl+Z annule la suppression.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
      await tester.pumpAndSettle();
      expect(card('Import CSV'), findsOneWidget);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('confirmée, la suppression retire la carte et sa ligne ; '
        'annuler les rend', (tester) async {
      await openKanban(tester);
      await chooseInMenuOf(tester, 'Import CSV', 'Supprimer la carte');

      await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
      await tester.pumpAndSettle();

      expect(card('Import CSV'), findsNothing);
      expect(await book.rows(), hasLength(2));
      expect(card('Maquette'), findsOneWidget);

      await tester.tap(find.byTooltip('Annuler (Ctrl+Z)'));
      await tester.pumpAndSettle();
      expect(card('Import CSV'), findsOneWidget);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('« Afficher dans la grille » repasse en grille et y '
        'sélectionne la ligne de la carte', (tester) async {
      await openKanban(tester);

      await chooseInMenuOf(tester, 'Import CSV', 'Afficher dans la grille');

      expect(find.text('Affichage : Grille'), findsOneWidget);
      expect(editReference('Tâche:2'), findsOneWidget);
      expect(
        container.read(selectionProvider),
        CellSelected(
          (await book.rows())[1].id,
          (await book.column('Tâche')).id,
        ),
      );
      expect(container.read(rowToRevealProvider), isNull);
    });

    testWidgets('la grille défile jusqu\'à une ligne qui était hors de la '
        'fenêtre', (tester) async {
      for (var index = 0; index < 60; index++) {
        await book.service.addRow(book.tasks.id);
      }
      final far = (await book.rows())[50];
      await book.service.setValue(
        far,
        await book.column('Tâche'),
        const TextValue('Livraison'),
      );
      await book.service.setValue(
        far,
        await book.column('Statut'),
        CategoryValue.single('Terminé'),
      );
      await openKanban(tester);

      await chooseInMenuOf(tester, 'Livraison', 'Afficher dans la grille');

      expect(editReference('Tâche:51'), findsOneWidget);
      final shown = tester.getRect(cell('A51'));
      final window = rowsWindow(tester);
      expect(shown.top, greaterThanOrEqualTo(window.top));
      expect(shown.bottom, lessThanOrEqualTo(window.bottom));
    });

    testWidgets('une ligne dans un groupe replié : son groupe est déplié', (
      tester,
    ) async {
      await openTasks(tester);
      final status = await book.column('Statut');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setGroupBy(status.id);
      await tester.pumpAndSettle();
      final done = container
          .read(rowGroupsProvider(book.tasks.id))!
          .firstWhere((group) => group.categoryId == 'Terminé');
      container.read(collapsedGroupsProvider.notifier).toggle(status, done);
      await tester.pumpAndSettle();
      expect(cell('A3'), findsNothing);
      await chooseLayout(tester, 'Kanban');

      await chooseInMenuOf(tester, 'Atelier client', 'Afficher dans la grille');

      expect(cell('A3'), findsOneWidget);
      expect(container.read(collapsedGroupsProvider), isEmpty);
      expect(container.read(rowToRevealProvider), isNull);
    });
  });

  group('valeurs d\'une carte du kanban', () {
    Future<void> openKanban(
      WidgetTester tester, {
      Size size = const Size(1600, 1000),
    }) async {
      container = await pumpApp(tester, book.store, size: size);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      await chooseLayout(tester, 'Kanban');
    }

    /// On the cards: the edit bar may show the same text.
    Finder onACard(String value) => find.descendant(
      of: find.byType(KanbanBoard),
      matching: find.text(value),
    );

    /// The background of the line a value is written on.
    Color backgroundOf(WidgetTester tester, String value) {
      final line = tester.widget<Ink>(
        find.ancestor(of: onACard(value), matching: find.byType(Ink)).first,
      );
      return (line.decoration as BoxDecoration?)?.color ?? Colors.transparent;
    }

    Future<void> typeInEditBar(WidgetTester tester, String text) async {
      await tester.enterText(barField(), text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    testWidgets('une carte montre la valeur de chaque colonne affichée, y '
        'compris celles qui sont vides', (tester) async {
      await openKanban(tester);

      for (final value in [
        'Budget : 850',
        'Étiquettes : Technique',
        // The box was never ticked: the cell is empty.
        'Validé : —',
        'Échéance : 11/12/2026',
        'Durée : 4\u00a0h',
        'Avancement : 0\u00a0%',
        'Responsable : Hugo Petit',
      ]) {
        expect(find.text(value), findsOneWidget, reason: value);
      }
      expect(find.text('Validé : Vrai'), findsNWidgets(2));
      // "Atelier client" has nobody in charge.
      expect(find.text('Responsable : —'), findsOneWidget);
      // The step is the column of the card, not one of its values.
      expect(find.textContaining('Statut : '), findsNothing);
    });

    testWidgets('une colonne masquée dans la vue n\'est pas sur les '
        'cartes', (tester) async {
      await openKanban(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setHidden((await book.column('Budget')).id, hidden: true);
      await tester.pumpAndSettle();

      expect(find.textContaining('Budget : '), findsNothing);
      expect(find.text('Durée : 4\u00a0h'), findsOneWidget);
    });

    testWidgets('un clic sur une valeur sélectionne sa cellule, et la barre '
        'd\'édition prend la saisie pour la modifier', (tester) async {
      await openKanban(tester);

      await tester.tap(find.text('Budget : 850'));
      await tester.pumpAndSettle();

      expect(
        container.read(selectionProvider),
        CellSelected(
          (await book.rows())[1].id,
          (await book.column('Budget')).id,
        ),
      );
      expect(editReference('Budget:2'), findsOneWidget);
      expect(tester.widget<TextField>(barField()).focusNode?.hasFocus, isTrue);

      await typeInEditBar(tester, '900');
      expect(await book.cell(1, 'Budget'), const NumberValue(900));
      expect(find.text('Budget : 900'), findsOneWidget);
    });

    testWidgets('une valeur vide se remplit de la même façon', (tester) async {
      await book.store.rows.setCell(
        (await book.rows())[2].id,
        (await book.column('Budget')).id,
        null,
      );
      await openKanban(tester);

      await tester.tap(find.text('Budget : —'));
      await tester.pumpAndSettle();
      await typeInEditBar(tester, '42');

      expect(await book.cell(2, 'Budget'), const NumberValue(42));
      expect(find.text('Budget : 42'), findsOneWidget);
      expect(find.text('Budget : —'), findsNothing);
    });

    testWidgets('des catégories se cochent depuis la barre d\'édition', (
      tester,
    ) async {
      await openKanban(tester);

      await tester.tap(find.text('Étiquettes : Technique'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('category-Urgent')));
      await tester.pumpAndSettle();

      expect(
        await book.cell(1, 'Étiquettes'),
        CategoryValue(['Technique', 'Urgent']),
      );
      // In the order of the column, not in the order they were checked.
      expect(find.text('Étiquettes : Urgent, Technique'), findsOneWidget);
    });

    testWidgets('la valeur sélectionnée est surlignée sur sa carte, et elle '
        'seule', (tester) async {
      await openKanban(tester);

      await tester.tap(find.text('Budget : 850'));
      await tester.pumpAndSettle();

      expect(backgroundOf(tester, 'Budget : 850'), AppColors.accentTint12);
      expect(backgroundOf(tester, 'Durée : 4\u00a0h'), Colors.transparent);
      expect(backgroundOf(tester, 'Import CSV'), Colors.transparent);
      // The same column on another card is not selected.
      expect(backgroundOf(tester, 'Budget : 600'), Colors.transparent);
    });

    testWidgets('un clic sur le titre sélectionne la cellule du titre', (
      tester,
    ) async {
      await openKanban(tester);

      await tester.tap(find.text('Import CSV'));
      await tester.pumpAndSettle();

      expect(editReference('Tâche:2'), findsOneWidget);
      expect(backgroundOf(tester, 'Import CSV'), AppColors.accentTint12);
    });

    testWidgets('un clic droit sur une valeur ouvre le menu de la carte', (
      tester,
    ) async {
      await openKanban(tester);

      await tester.tap(
        find.text('Budget : 850'),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(inPanel('Supprimer la carte'), findsOneWidget);
      expect(container.read(selectionProvider), isNull);
    });

    testWidgets('une carte se déplace aussi en la tenant par une valeur', (
      tester,
    ) async {
      await openKanban(tester);

      await dragTo(
        tester,
        tester.getCenter(find.text('Budget : 850')),
        tester.getCenter(find.text('Terminé')) + const Offset(0, 60),
      );

      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
    });
  });

  group('défilement du kanban', () {
    /// The board scrolls sideways; each step scrolls its own cards.
    final board = find.descendant(
      of: find.byType(KanbanBoard),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal &&
            widget.controller != null,
      ),
    );

    ScrollPosition sideways(WidgetTester tester) =>
        tester.widget<SingleChildScrollView>(board).controller!.position;

    Finder step(String name) => find.ancestor(
      of: find.text(name),
      matching: find.byType(DragTarget<RowDrag>),
    );

    Finder cardsOf(String name) =>
        find.descendant(of: step(name), matching: find.byType(ListView));

    ScrollPosition cardsScroll(WidgetTester tester, String name) => tester
        .state<ScrollableState>(
          find.descendant(of: cardsOf(name), matching: find.byType(Scrollable)),
        )
        .position;

    /// A step that holds more cards than a small window is tall.
    Future<void> openTallBoard(WidgetTester tester) async {
      final title = await book.column('Tâche');
      final status = await book.column('Statut');
      for (var index = 0; index < 6; index++) {
        await book.service.addRowWith(book.tasks.id, {
          title.id: TextValue('Carte ${index + 1}'),
          status.id: CategoryValue.single('À faire'),
        });
      }
      container = await pumpApp(tester, book.store, size: const Size(900, 600));
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      await chooseLayout(tester, 'Kanban');
    }

    testWidgets('une étape plus haute que la fenêtre fait défiler ses cartes '
        'jusqu\'à la dernière ; les autres étapes ne bougent pas', (
      tester,
    ) async {
      await openTallBoard(tester);
      expect(tester.takeException(), isNull);
      final inProgress = tester.getRect(find.text('En cours'));

      final cards = cardsScroll(tester, 'À faire');
      expect(cards.maxScrollExtent, greaterThan(0));
      cards.jumpTo(cards.maxScrollExtent);
      await tester.pumpAndSettle();

      final list = tester.getRect(cardsOf('À faire'));
      final last = tester.getRect(
        find.bySemanticsLabel(RegExp('^Carte Carte 6')),
      );
      expect(last.bottom, lessThanOrEqualTo(list.bottom));
      expect(last.top, greaterThanOrEqualTo(list.top));
      expect(find.text('À faire').hitTestable(), findsOneWidget);
      expect(tester.getRect(find.text('En cours')), inProgress);
    });

    testWidgets('dans une étape plus haute que la fenêtre, « Ajouter une '
        'carte » reste en bas, en vue, et la carte créée apparaît', (
      tester,
    ) async {
      await openTallBoard(tester);
      expect(
        find.byKey(const Key('add-card-À faire')).hitTestable(),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('add-card-À faire')));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Dernière');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsLabel(RegExp('^Carte Dernière')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('new-card-À faire')).hitTestable(),
        findsOneWidget,
      );
    });

    testWidgets('des étapes plus larges que la fenêtre : le tableau défile '
        'de côté', (tester) async {
      await openTallBoard(tester);

      final horizontal = sideways(tester);
      expect(horizontal.maxScrollExtent, greaterThan(0));
      horizontal.jumpTo(horizontal.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.text('Ajouter une étape')).right,
        lessThanOrEqualTo(tester.getRect(board).right),
      );
    });

    testWidgets('il a la barre horizontale de la grille, dans sa bande : le '
        'tableau s\'arrête où elle commence', (tester) async {
      await openTallBoard(tester);

      expect(
        find.descendant(
          of: find.byType(KanbanBoard),
          matching: find.byType(GridScrollbar),
        ),
        findsOneWidget,
      );
      final whole = tester.getRect(find.byType(KanbanBoard));
      final scrolled = tester.getRect(board);
      expect(scrolled.right, whole.right);
      expect(scrolled.bottom, whole.bottom - GridScrollbar.thickness);
    });

    testWidgets('chaque étape descend jusqu\'en bas du tableau, où elle reçoit '
        'encore les cartes', (tester) async {
      container = await pumpApp(tester, book.store, size: const Size(900, 900));
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      await chooseLayout(tester, 'Kanban');

      final bottom = tester.getRect(board).bottom - 16;
      for (final name in ['À faire', 'En cours', 'Terminé']) {
        expect(tester.getRect(step(name)).bottom, bottom, reason: name);
      }
    });
  });

  group('amener une ligne dans la fenêtre de la grille', () {
    ScrollPosition rowsPosition(WidgetTester tester) => tester
        .widget<CustomScrollView>(find.byType(CustomScrollView).first)
        .controller!
        .position;

    Future<void> openLongTable(WidgetTester tester) async {
      for (var index = 0; index < 60; index++) {
        await book.service.addRow(book.tasks.id);
      }
      await openTasks(tester);
    }

    Future<void> reveal(WidgetTester tester, int rowIndex) async {
      container
          .read(rowToRevealProvider.notifier)
          .reveal((await book.rows())[rowIndex].id);
      await tester.pumpAndSettle();
    }

    testWidgets('une ligne plus bas arrive en bas de la fenêtre', (
      tester,
    ) async {
      await openLongTable(tester);

      await reveal(tester, 50);

      final position = rowsPosition(tester);
      expect(position.pixels, greaterThan(0));
      final row = tester.getRect(cell('A51'));
      final window = tester.getRect(find.byType(CustomScrollView).first);
      expect(row.bottom, closeTo(window.bottom, 1));
      expect(container.read(rowToRevealProvider), isNull);
    });

    testWidgets('une ligne plus haut arrive en haut de la fenêtre', (
      tester,
    ) async {
      await openLongTable(tester);
      rowsPosition(tester).jumpTo(rowsPosition(tester).maxScrollExtent);
      await tester.pumpAndSettle();

      await reveal(tester, 4);

      final row = tester.getRect(cell('A5'));
      final window = tester.getRect(find.byType(CustomScrollView).first);
      expect(row.top, closeTo(window.top, 1));
    });

    testWidgets('une ligne déjà visible ne fait rien défiler', (tester) async {
      await openLongTable(tester);
      rowsPosition(tester).jumpTo(100);
      await tester.pumpAndSettle();
      final before = rowsPosition(tester).pixels;

      await reveal(tester, 8);

      expect(rowsPosition(tester).pixels, before);
      expect(container.read(rowToRevealProvider), isNull);
    });

    testWidgets('une ligne qui n\'est pas affichée ne bloque rien', (
      tester,
    ) async {
      await openLongTable(tester);

      container
          .read(rowToRevealProvider.notifier)
          .reveal(const RowId('inconnue'));
      await tester.pumpAndSettle();

      expect(rowsPosition(tester).pixels, 0);
      expect(container.read(rowToRevealProvider), isNull);
    });
  });

  group('créer depuis le kanban', () {
    Future<void> openKanban(WidgetTester tester) async {
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');
    }

    testWidgets('ajouter une carte crée une ligne dans l\'étape', (
      tester,
    ) async {
      await openKanban(tester);

      await tester.tap(find.byKey(const Key('add-card-Terminé')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('new-card-Terminé')),
        'Recette',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final rows = await book.rows();
      expect(rows, hasLength(4));
      expect(await book.cell(3, 'Tâche'), const TextValue('Recette'));
      expect(await book.cell(3, 'Statut'), CategoryValue.single('Terminé'));
      expect(find.bySemanticsLabel(RegExp('^Carte Recette')), findsOneWidget);
      // The created card is selected, ready to be completed.
      expect(editReference('Tâche:4'), findsOneWidget);
    });

    testWidgets('le champ reste ouvert pour enchaîner les cartes', (
      tester,
    ) async {
      await openKanban(tester);
      await tester.tap(find.byKey(const Key('add-card-À faire')));
      await tester.pumpAndSettle();

      // Keyboard input, card after card, without clicking again.
      for (final title in ['Un', 'Deux']) {
        tester.testTextInput.enterText(title);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.hasAnyClients, isTrue, reason: title);
      }

      expect(await book.rows(), hasLength(5));
      expect(await book.cell(3, 'Tâche'), const TextValue('Un'));
      expect(await book.cell(4, 'Tâche'), const TextValue('Deux'));
      expect(await book.cell(4, 'Statut'), CategoryValue.single('À faire'));
      expect(find.byKey(const Key('new-card-À faire')), findsOneWidget);
    });

    testWidgets('une carte réutilise la première ligne vide', (tester) async {
      final status = await book.column('Statut');
      final rows = await book.rows();
      for (final column in await book.columns()) {
        await book.store.rows.setCell(rows[1].id, column.id, null);
      }
      expect((await book.rows())[1].isEmpty, isTrue);
      await openKanban(tester);

      await tester.tap(find.byKey(const Key('add-card-En cours')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('new-card-En cours')),
        'Revue',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(3));
      expect(await book.cell(1, 'Tâche'), const TextValue('Revue'));
      expect(
        (await book.rows())[1][status.id],
        CategoryValue.single('En cours'),
      );
    });

    testWidgets('un titre vide ou Échap ne crée rien', (tester) async {
      await openKanban(tester);

      await tester.tap(find.byKey(const Key('add-card-Terminé')));
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('new-card-Terminé')), findsNothing);

      await tester.tap(find.byKey(const Key('add-card-Terminé')));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Brouillon');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('new-card-Terminé')), findsNothing);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('ajouter une étape crée une catégorie dans la colonne', (
      tester,
    ) async {
      await openKanban(tester);

      await tester.tap(find.byKey(const Key('add-step')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('new-step')), 'En recette');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect((await book.column('Statut')).categoryNames, [
        'À faire',
        'En cours',
        'Terminé',
        'En recette',
      ]);
      // The new step is displayed, empty, after the others.
      expect(find.text('En recette'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('En recette')).dx,
        greaterThan(tester.getTopLeft(find.text('Terminé')).dx),
      );
      final added = (await book.column('Statut')).categoryNamed('En recette')!;
      expect(find.byKey(Key('add-card-${added.id}')), findsOneWidget);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('une étape qui existe déjà est refusée avec un message', (
      tester,
    ) async {
      await openKanban(tester);

      await tester.tap(find.byKey(const Key('add-step')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('new-step')), 'Terminé');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('L\'étape « Terminé » existe déjà.'), findsOneWidget);
      expect((await book.column('Statut')).categoryNames, hasLength(3));
    });

    testWidgets('une carte créée mais filtrée est signalée dans son étape', (
      tester,
    ) async {
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(
            (await book.column('Budget')).id,
            const NumberRange(min: 1000),
          );
      await chooseLayout(tester, 'Kanban');
      // "Import CSV" (850) is hidden in "À faire", "Atelier client" (600) in
      // "Terminé".
      expect(find.text('1 carte masquée par les filtres'), findsNWidgets(2));

      await tester.tap(find.byKey(const Key('add-card-À faire')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('new-card-À faire')),
        'Sans budget',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Tâche'), const TextValue('Sans budget'));
      expect(find.text('2 cartes masquées par les filtres'), findsOneWidget);
      expect(find.text('1 carte masquée par les filtres'), findsOneWidget);
    });
  });

  group('kanban d\'une référence 1 – n', () {
    Finder card(String title) => find.bySemanticsLabel(RegExp('^Carte $title'));

    /// The Tâches sheet as a kanban of its Responsable column, which links to
    /// the Équipe sheet.
    Future<void> openKanban(WidgetTester tester) async {
      final responsible = await book.column('Responsable');
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setLayout(ViewLayout.kanban(responsible.id));
      await tester.pumpAndSettle();
    }

    /// The step, among [steps], under whose name the card titled [title]
    /// stands.
    String stepOfCard(WidgetTester tester, String title, List<String> steps) {
      final left = tester.getTopLeft(card(title)).dx;
      double distance(String step) =>
          (tester.getTopLeft(find.text(step)).dx - left).abs();
      return steps.reduce((a, b) => distance(a) <= distance(b) ? a : b);
    }

    const people = ['Camille Martin', 'Hugo Petit', 'Inès Moreau'];

    testWidgets('« Utiliser comme vue Kanban » fait des lignes de la feuille '
        'liée les étapes, dans leur ordre, et range chaque carte sous la '
        'sienne', (tester) async {
      await openTasks(tester);

      await openColumnMenu(tester, 'Responsable');
      await tester.tap(find.text('Utiliser comme vue Kanban'));
      await tester.pumpAndSettle();

      expect(find.text('Affichage : Kanban'), findsOneWidget);
      expect(find.text('Étapes : Responsable'), findsOneWidget);
      final steps = [...people, 'Sans étape'];
      final xs = [
        for (final step in steps) tester.getTopLeft(find.text(step)).dx,
      ];
      expect(xs, orderedEquals([...xs]..sort()));
      expect(stepOfCard(tester, 'Maquette', steps), 'Camille Martin');
      expect(stepOfCard(tester, 'Import CSV', steps), 'Hugo Petit');
      expect(stepOfCard(tester, 'Atelier client', steps), 'Sans étape');
      expect(find.text('Aucune carte'), findsOneWidget);
      // The step tells it already: the reference is not repeated on the card.
      expect(find.textContaining('Responsable :'), findsNothing);
    });

    testWidgets('glisser une carte vers une étape la lie à sa ligne ; vers '
        '« Sans étape », elle n\'est plus liée', (tester) async {
      final members = await book.rows(book.team);
      await openKanban(tester);

      await dragTo(
        tester,
        tester.getCenter(find.text('Atelier client')),
        tester.getCenter(find.text('Inès Moreau')) + const Offset(0, 60),
      );
      expect(
        await book.cell(2, 'Responsable'),
        ReferenceValue([members[2].id]),
      );
      expect(find.text('Sans étape'), findsNothing);
      expect(stepOfCard(tester, 'Atelier client', people), 'Inès Moreau');

      await dragTo(
        tester,
        tester.getCenter(find.text('Maquette')),
        tester.getCenter(find.text('Hugo Petit')) + const Offset(0, 160),
      );
      expect(
        await book.cell(0, 'Responsable'),
        ReferenceValue([members[1].id]),
      );

      // "Sans étape" shows only once a card has no step.
      await book.service.setValue(
        (await book.rows())[1],
        await book.column('Responsable'),
        null,
      );
      await tester.pumpAndSettle();
      await dragTo(
        tester,
        tester.getCenter(find.text('Maquette')),
        tester.getCenter(find.text('Sans étape')) + const Offset(0, 160),
      );
      expect(await book.cell(0, 'Responsable'), isNull);
    });

    testWidgets('une carte ajoutée dans une étape est liée à sa ligne', (
      tester,
    ) async {
      final members = await book.rows(book.team);
      final hugo = members[1].id.value;
      await openKanban(tester);

      await tester.tap(find.byKey(Key('add-card-$hugo')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(Key('new-card-$hugo')), 'Relecture');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Tâche'), const TextValue('Relecture'));
      expect(
        await book.cell(3, 'Responsable'),
        ReferenceValue([members[1].id]),
      );
      expect(stepOfCard(tester, 'Relecture', people), 'Hugo Petit');
    });

    testWidgets('les étapes appartiennent à la feuille liée : elles ne se '
        'déplacent, ne se suppriment ni ne se renomment pas ici', (
      tester,
    ) async {
      await openKanban(tester);

      for (final step in people) {
        expect(
          find.byTooltip('Déplacer l\'étape $step vers la gauche'),
          findsNothing,
        );
        expect(
          find.byTooltip('Déplacer l\'étape $step vers la droite'),
          findsNothing,
        );
        expect(find.byTooltip('Supprimer l\'étape $step'), findsNothing);
      }
      await tester.tap(find.text('Hugo Petit'));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(find.text('Hugo Petit'));
      await tester.pumpAndSettle();
      expect(find.byType(NameField), findsNothing);
    });

    Future<CellValue?> nameOfMember(int index) async => (await book.rows(
      book.team,
    ))[index][(await book.column('Nom', book.team)).id];

    Future<void> addStep(WidgetTester tester, String name) async {
      await tester.tap(find.byKey(const Key('add-step')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('new-step')), name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    testWidgets('ajouter une étape crée une ligne dans la feuille liée, '
        'nommée dans sa première colonne', (tester) async {
      await openKanban(tester);

      await addStep(tester, 'Léa Roux');

      final members = await book.rows(book.team);
      expect(members, hasLength(4));
      expect(await nameOfMember(3), const TextValue('Léa Roux'));
      // The new step is displayed, empty, after the others.
      expect(find.byKey(const Key('new-step')), findsNothing);
      expect(
        tester.getTopLeft(find.text('Léa Roux')).dx,
        greaterThan(tester.getTopLeft(find.text('Inès Moreau')).dx),
      );
      expect(
        find.byKey(Key('add-card-${members[3].id.value}')),
        findsOneWidget,
      );
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('une étape qui existe déjà est refusée avec un message', (
      tester,
    ) async {
      await openKanban(tester);

      await addStep(tester, 'Hugo Petit');

      expect(find.text('L\'étape « Hugo Petit » existe déjà.'), findsOneWidget);
      expect(await book.rows(book.team), hasLength(3));
    });

    testWidgets('un nom que la première colonne de la feuille liée ne peut '
        'pas recevoir est refusé avec un message', (tester) async {
      final members = await book.rows(book.team);
      final name = (await book.columns(book.team)).first;
      await book.service.changeColumnType(name, ColumnType.number);
      for (final (index, member) in members.indexed) {
        await book.service.setValue(
          member,
          await book.column('Nom', book.team),
          NumberValue(index + 1),
        );
      }
      await openKanban(tester);

      await addStep(tester, 'Léa Roux');
      expect(
        find.text('Saisissez un nombre, par exemple 12,5.'),
        findsOneWidget,
      );
      expect(await book.rows(book.team), hasLength(3));

      // The steps are named as the cells of the column show their numbers.
      await tester.enterText(find.byKey(const Key('new-step')), '2,0');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('L\'étape « 2 » existe déjà.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('new-step')), '4');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await nameOfMember(3), const NumberValue(4));
    });

    testWidgets('une étape porte le nom de sa ligne, et le suit', (
      tester,
    ) async {
      final members = await book.rows(book.team);
      final name = (await book.columns(book.team)).first;
      await openKanban(tester);

      await book.service.setValue(
        members[0],
        name,
        const TextValue('Camille M.'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Camille Martin'), findsNothing);
      expect(
        stepOfCard(tester, 'Maquette', [
          'Camille M.',
          'Hugo Petit',
          'Inès Moreau',
        ]),
        'Camille M.',
      );
    });

    testWidgets('une ligne vide de la feuille liée n\'est une étape que si '
        'une carte la lie', (tester) async {
      await book.service.addRow(book.team.id);
      final linkedEmptyRow = await book.service.addRow(book.team.id);
      await book.store.rows.setCell(
        (await book.rows())[2].id,
        (await book.column('Responsable')).id,
        ReferenceValue([linkedEmptyRow.id]),
      );
      await openKanban(tester);

      // Named by their place in the Équipe sheet, as in a reference cell.
      expect(find.text('Ligne 4'), findsNothing);
      expect(find.text('Ligne 5'), findsOneWidget);
      expect(
        stepOfCard(tester, 'Atelier client', [...people, 'Ligne 5']),
        'Ligne 5',
      );
    });

    testWidgets('une carte liée à une ligne qui n\'existe plus va dans « Sans '
        'étape »', (tester) async {
      await book.store.rows.setCell(
        (await book.rows())[1].id,
        (await book.column('Responsable')).id,
        ReferenceValue([const RowId('ligne-disparue')]),
      );
      await openKanban(tester);

      expect(
        stepOfCard(tester, 'Import CSV', [...people, 'Sans étape']),
        'Sans étape',
      );
    });

    testWidgets('« Étapes » propose la référence avec les catégories', (
      tester,
    ) async {
      await openTasks(tester);
      await chooseLayout(tester, 'Kanban');
      expect(find.text('Étapes : Statut'), findsOneWidget);

      await tester.tap(find.text('Étapes : Statut'));
      await tester.pumpAndSettle();
      expect(inPanel('Statut'), findsOneWidget);
      // Étiquettes is a Multiple category column.
      expect(inPanel('Étiquettes'), findsNothing);
      await tester.tap(inPanel('Responsable'));
      await tester.pumpAndSettle();

      expect(find.text('Étapes : Responsable'), findsOneWidget);
      expect(find.text('Camille Martin'), findsOneWidget);
    });

    testWidgets('une référence n – n ne s\'offre pas comme étapes', (
      tester,
    ) async {
      await book.service.configureReference(
        await book.column('Responsable'),
        ReferenceConfig(
          targetSheetId: book.team.id,
          cardinality: Cardinality.many,
        ),
      );
      await openTasks(tester);

      await openColumnMenu(tester, 'Responsable');
      expect(find.text('Utiliser comme vue Kanban'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await chooseLayout(tester, 'Kanban');
      await tester.tap(find.text('Étapes : Statut'));
      await tester.pumpAndSettle();
      expect(inPanel('Responsable'), findsNothing);
    });

    test(
      'seule une référence 1 – n liée à une feuille fournit des étapes',
      () async {
        final responsible = await book.column('Responsable');
        bool candidate(ReferenceConfig config) => isLayoutKeyCandidate(
          LayoutKind.kanban,
          responsible.copyWith(reference: config),
        );

        expect(candidate(ReferenceConfig(targetSheetId: book.team.id)), isTrue);
        expect(
          candidate(
            ReferenceConfig(
              targetSheetId: book.team.id,
              cardinality: Cardinality.many,
            ),
          ),
          isFalse,
        );
        expect(candidate(const ReferenceConfig()), isFalse);
        expect(isLayoutKeyCandidate(LayoutKind.calendar, responsible), isFalse);
      },
    );
  });

  group('calendrier', () {
    Future<void> openDecember(WidgetTester tester) async {
      await openTasks(tester);
      await chooseLayout(tester, 'Calendrier');
      container
          .read(calendarPeriodProvider(book.tasks.id).notifier)
          .show(DateTime(2026, 12));
      await tester.pumpAndSettle();
    }

    testWidgets('les lignes sont placées sur le jour de leur date', (
      tester,
    ) async {
      await openDecember(tester);

      expect(find.text('Affichage : Calendrier'), findsOneWidget);
      expect(find.text('Date : Échéance'), findsOneWidget);
      expect(find.text('Décembre 2026'), findsOneWidget);
      expect(find.text('Maquette'), findsOneWidget);
      expect(find.text('Import CSV'), findsOneWidget);
      // "Atelier client" is on November 27, outside the December grid.
      expect(find.text('Atelier client'), findsNothing);

      // The label is in the cell of the 4th.
      final label = tester.getCenter(find.text('Maquette'));
      final day = tester.getRect(find.bySemanticsLabel('04/12/2026'));
      expect((label.dx - day.center.dx).abs(), lessThan(120));
      expect(label.dy, greaterThan(day.top));
    });

    testWidgets('naviguer d\'un mois à l\'autre', (tester) async {
      await openDecember(tester);

      await tester.tap(find.byTooltip('Mois précédent'));
      await tester.pumpAndSettle();

      expect(find.text('Novembre 2026'), findsOneWidget);
      expect(find.text('Atelier client'), findsOneWidget);
      expect(find.text('Import CSV'), findsNothing);
    });

    testWidgets('glisser une ligne vers un autre jour change sa date', (
      tester,
    ) async {
      await openDecember(tester);

      await dragTo(
        tester,
        tester.getCenter(find.text('Maquette')),
        tester.getCenter(find.bySemanticsLabel('17/12/2026')) +
            const Offset(20, 30),
      );

      expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 17));
    });

    testWidgets('une case trop basse annonce les lignes qui ne tiennent pas', (
      tester,
    ) async {
      final due = await book.column('Échéance');
      for (final row in await book.rows()) {
        await book.store.rows.setCell(row.id, due.id, DateValue(2026, 12, 4));
      }

      // In a large window, all three fit.
      await openDecember(tester);
      expect(find.text('Maquette'), findsOneWidget);
      expect(find.text('Atelier client'), findsOneWidget);
      expect(find.textContaining('autre'), findsNothing);

      // In a low window, the cell announces them without overflowing.
      tester.view.physicalSize = const Size(1440, 700);
      await tester.pumpAndSettle();
      expect(find.text('+ 3 autres'), findsOneWidget);
      expect(find.text('Maquette'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('les lignes sans date sont comptées à part', (tester) async {
      final due = await book.column('Échéance');
      await book.store.rows.setCell((await book.rows())[1].id, due.id, null);
      await openDecember(tester);

      expect(find.text('1 ligne sans date'), findsOneWidget);
      expect(find.text('Import CSV'), findsNothing);
    });

    testWidgets(
      '« Utiliser comme vue Calendrier » depuis le menu de la colonne',
      (tester) async {
        await openTasks(tester);

        await openColumnMenu(tester, 'Échéance');
        await tester.tap(find.text('Utiliser comme vue Calendrier'));
        await tester.pumpAndSettle();

        expect(find.text('Affichage : Calendrier'), findsOneWidget);
        expect(find.text('Date : Échéance'), findsOneWidget);
      },
    );
  });
}
