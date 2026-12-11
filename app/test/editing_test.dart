import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/editing/cell_entry.dart';
import 'package:excellium_app/features/editing/edit_bar.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/styling/style_bar.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/shared/app_icons.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_app/shared/popover.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> select(WidgetTester tester, String reference) async {
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await tester.tap(cell(reference));
    await tester.pumpAndSettle();
  }

  group('saisie immédiate', () {
    // As in the desktop application: mouse, and focus and selection rules of a
    // desktop.
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

    /// With the mouse: a click outside a field takes its focus away.
    Future<void> click(WidgetTester tester, Finder target) async {
      await tester.tap(target, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester) async {
      await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
    }

    EditableText? focusedField(WidgetTester tester) {
      for (final field in tester.widgetList<EditableText>(
        find.byType(EditableText),
      )) {
        if (field.focusNode.hasFocus) return field;
      }
      return null;
    }

    testWidgets('un clic sur une cellule ouvre la saisie, texte sélectionné', (
      tester,
    ) async {
      await open(tester);
      expect(focusedField(tester), isNull);

      await click(tester, cell('A2'));

      final field = focusedField(tester)!;
      expect(field.controller.text, 'Import CSV');
      // The field that took the input is in the cell, not in the bar.
      expect(
        tester.widget<TextField>(cellField('A2')).focusNode?.hasFocus,
        isTrue,
      );
      // Everything is selected: typing replaces the value.
      expect(
        field.controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 10),
      );

      // The user types without having clicked in the edit bar.
      tester.testTextInput.enterText('Export');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await book.cell(1, 'Tâche'), const TextValue('Export'));
    }, variant: desktop);

    testWidgets('après Entrée, la ligne suivante est prête à être remplacée', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('B1'));

      tester.testTextInput.enterText('1500');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await book.cell(0, 'Budget'), const NumberValue(1500));
      expect(editReference('Budget:2'), findsOneWidget);
      final field = focusedField(tester)!;
      expect(field.controller.text, '850');
      expect(
        field.controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 3),
      );
    }, variant: desktop);

    testWidgets('triée, la ligne qui change de place après Entrée laisse la '
        'saisie prête dans la ligne affichée suivante', (tester) async {
      // The sheet read again after the save arrives after the selection has
      // moved.
      final container = await pumpApp(
        tester,
        book.store,
        overrides: [rowsReadAgainLater(book.store)],
      );
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      // Budget ascending: Atelier client (600), Import CSV (850), Maquette.
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .toggleSort((await book.column('Budget')).id, ascending: true);
      await tester.pumpAndSettle();
      await click(tester, cell('B3'));

      // Atelier client goes to the end, after Maquette.
      tester.testTextInput.enterText('5000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(editReference('Budget:2'), findsOneWidget);
      expect(focusedField(tester)?.controller.text, '850');
      tester.testTextInput.enterText('900');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await book.cell(1, 'Budget'), const NumberValue(900));
    }, variant: desktop);

    testWidgets('regroupée, Entrée passe à la ligne affichée suivante, '
        'jamais à celle d\'un groupe replié', (tester) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      // À faire: Import CSV (row 2); En cours: Maquette (row 1); Terminé:
      // Atelier client (row 3).
      final statut = await book.column('Statut');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setGroupBy(statut.id);
      await tester.pumpAndSettle();
      await click(tester, cell('B2'));

      tester.testTextInput.enterText('900');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(editReference('Budget:1'), findsOneWidget);

      // With "En cours" collapsed, Import CSV is followed by Atelier client.
      await tester.tap(find.text('En cours').first);
      await tester.pumpAndSettle();
      await click(tester, cell('B2'));
      tester.testTextInput.enterText('950');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(editReference('Budget:3'), findsOneWidget);
    }, variant: desktop);

    testWidgets('le texte ne bouge pas quand la case passe en saisie', (
      tester,
    ) async {
      await open(tester);

      /// Left and right edges of the characters and baseline, on screen.
      ({double left, double right, double baseline}) shown(String reference) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(of: cell(reference), matching: find.byType(RichText)),
        );
        final boxes = text.getBoxesForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: text.text.toPlainText().length,
          ),
        );
        final origin = text.localToGlobal(Offset.zero);
        return (
          left: origin.dx + boxes.first.left,
          right: origin.dx + boxes.last.right,
          baseline:
              origin.dy +
              text.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        );
      }

      ({double left, double right, double baseline}) typed(String reference) {
        final field = tester.state<EditableTextState>(
          find.descendant(
            of: cell(reference),
            matching: find.byType(EditableText),
          ),
        );
        final text = field.renderEditable;
        final ends = text.getEndpointsForSelection(
          TextSelection(
            baseOffset: 0,
            extentOffset: field.textEditingValue.text.length,
          ),
        );
        final origin = text.localToGlobal(Offset.zero);
        return (
          left: origin.dx + ends.first.point.dx,
          right: origin.dx + ends.last.point.dx,
          baseline:
              origin.dy +
              text.computeDistanceToActualBaseline(TextBaseline.alphabetic),
        );
      }

      // A left-aligned text, then a right-aligned number.
      for (final reference in ['A2', 'B2']) {
        final before = shown(reference);
        await click(tester, cell(reference));
        final after = typed(reference);

        expect(after.left, closeTo(before.left, 0.2), reason: reference);
        expect(after.right, closeTo(before.right, 0.2), reason: reference);
        expect(
          after.baseline,
          closeTo(before.baseline, 0.2),
          reason: reference,
        );
      }
    }, variant: desktop);

    testWidgets('une ligne qui change de place garde la saisie en cours', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A2'));
      tester.testTextInput.enterText('Export');
      await tester.pump();
      EditableTextState stateOf(EditableText field) =>
          tester.state(find.byWidget(field));
      double topOf(EditableText field) =>
          tester.getTopLeft(find.byWidget(field)).dy;
      final typedIn = focusedField(tester)!;
      final stateTypedIn = stateOf(typedIn);
      final topBefore = topOf(typedIn);

      // Import CSV, the second row, goes last.
      final [_, second, _] = await book.store.rows.getRowIds(book.tasks.id);
      await book.store.rows.moveRowsTo(book.tasks.id, {second: 2});
      await tester.pumpAndSettle();

      final field = focusedField(tester)!;
      expect(stateOf(field), same(stateTypedIn));
      expect(field.controller.text, 'Export');
      expect(topOf(field), greaterThan(topBefore));
    }, variant: desktop);

    testWidgets('ce qu\'on tape dans la case se voit dans la barre', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A2'));

      tester.testTextInput.enterText('Export');
      await tester.pump();

      expect(tester.widget<TextField>(barField()).controller?.text, 'Export');
      // Nothing is saved before the confirmation.
      expect(await book.cell(1, 'Tâche'), const TextValue('Import CSV'));
    }, variant: desktop);

    testWidgets('cliquer une autre cellule valide ce qui vient d\'être tapé', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A2'));
      tester.testTextInput.enterText('Export');
      await tester.pump();

      await click(tester, cell('B1'));

      expect(await book.cell(1, 'Tâche'), const TextValue('Export'));
      // The new cell took the input, with its own value.
      expect(focusedField(tester)?.controller.text, '1200');
      expect(
        tester.widget<TextField>(cellField('B1')).focusNode?.hasFocus,
        isTrue,
      );
    }, variant: desktop);

    testWidgets('Entrée n\'enregistre la saisie qu\'une seule fois', (
      tester,
    ) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      await click(tester, cell('A2'));
      tester.testTextInput.enterText('Export');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      // The selection moved to A3: leaving A2 did not write anything again, a
      // single undo is enough to revert everything.
      final service = container.read(workbookServiceProvider);
      await service.undo();
      await tester.pumpAndSettle();
      expect(await book.cell(1, 'Tâche'), const TextValue('Import CSV'));
      expect(service.history.canUndo, isFalse);
    }, variant: desktop);

    testWidgets('Entrée prépare la ligne suivante sans attendre que la saisie '
        'soit enregistrée', (tester) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      final rows = await book.rows();
      await click(tester, cell('B1'));
      tester.testTextInput.enterText('1500');
      await tester.pump();

      // A large sheet takes long to save: what is typed next must not be lost
      // meanwhile.
      final field = FocusNode();
      addTearDown(field.dispose);
      final saved = container
          .read(cellEntryProvider.notifier)
          .submit(container.read(selectedCellProvider)!, field);
      expect(
        (container.read(selectionProvider)! as CellSelected).rowId,
        rows[1].id,
      );

      await saved;
      await tester.pumpAndSettle();
      expect(await book.cell(0, 'Budget'), const NumberValue(1500));
      expect(focusedField(tester)?.controller.text, '850');
    }, variant: desktop);

    testWidgets('quitter la case sur une saisie refusée la laisse intacte', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('B1'));
      tester.testTextInput.enterText('beaucoup');
      await tester.pump();

      await click(tester, cell('A1'));

      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
      expect(focusedField(tester)?.controller.text, 'Maquette');
      expect(find.textContaining('Saisissez un nombre'), findsNothing);
    }, variant: desktop);

    testWidgets('Échap abandonne ce qui vient d\'être tapé', (tester) async {
      await open(tester);
      await click(tester, cell('A2'));
      tester.testTextInput.enterText('Export');
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      final field = focusedField(tester)!;
      expect(field.controller.text, 'Import CSV');
      expect(
        field.controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 10),
      );
      // Leaving the cell saves nothing more.
      await click(tester, cell('B1'));
      expect(await book.cell(1, 'Tâche'), const TextValue('Import CSV'));
    }, variant: desktop);

    testWidgets('changer le style pendant la saisie garde ce qui est tapé', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A2'));
      tester.testTextInput.enterText('Export');
      await tester.pump();

      await click(tester, find.byTooltip('Gras'));

      expect(
        tester.widget<TextField>(cellField('A2')).controller?.text,
        'Export',
      );
      expect(await book.cell(1, 'Tâche'), const TextValue('Import CSV'));
    }, variant: desktop);

    testWidgets('recliquer sur la cellule sélectionnée rend la saisie', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A1'));
      await click(tester, cell('A1'));

      expect(focusedField(tester)?.controller.text, 'Maquette');
    }, variant: desktop);

    testWidgets('passer d\'un type de colonne à l\'autre garde la saisie', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A1'));
      await click(tester, cell('F2'));
      expect(focusedField(tester)?.controller.text, '11/12/2026');

      await click(tester, cell('G3'));
      tester.testTextInput.enterText('2h15');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        await book.cell(2, 'Durée'),
        const DurationValue(Duration(hours: 2, minutes: 15)),
      );
    }, variant: desktop);

    testWidgets('catégorie ou référence : le clic donne la saisie à la case, '
        'où l\'on cherche', (tester) async {
      await open(tester);
      // Coming from a Text cell, whose field has just disappeared.
      await click(tester, cell('A1'));
      await click(tester, cell('C2'));

      expect(focusedField(tester)?.controller.text, '');
      expect(
        find.descendant(of: cell('C2'), matching: find.byType(EditableText)),
        findsOneWidget,
      );
      tester.testTextInput.enterText('Bloqué');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await book.categoryNamesAt(1, 'Statut'), ['Bloqué']);

      await click(tester, cell('I2'));
      expect(editReference('Responsable:2'), findsOneWidget);
      expect(focusedField(tester)?.controller.text, '');
      expect(
        find.descendant(of: cell('I2'), matching: find.byType(EditableText)),
        findsOneWidget,
      );
    }, variant: desktop);

    testWidgets('booléen : pas de champ, rien ne prend la saisie', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A1'));

      // Beside the checkbox, which a click would tick.
      await tester.tapAt(
        tester.getRect(cell('E2')).centerLeft + const Offset(6, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(editReference('Validé:2'), findsOneWidget);
      expect(focusedField(tester), isNull);
    }, variant: desktop);
  });

  group('la case montre sa nouvelle valeur sans attendre que la base la '
      'renvoie', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

    Future<void> open(WidgetTester tester) async {
      await pumpApp(
        tester,
        book.store,
        overrides: [rowsReadAgainLater(book.store)],
      );
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
    }

    Finder inCell(String reference, String text) =>
        find.descendant(of: cell(reference), matching: find.text(text));

    /// A frame, then most of the time the base takes to send the rows back.
    Future<void> beforeTheBaseSendsTheRowsBack(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
    }

    Future<void> onceTheBaseSendsTheRowsBack(WidgetTester tester) async {
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
    }

    testWidgets('une saisie validée par Entrée', (tester) async {
      await open(tester);
      await tester.tap(cell('A2'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();

      tester.testTextInput.enterText('Export');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await beforeTheBaseSendsTheRowsBack(tester);

      expect(inCell('A2', 'Export'), findsOne);
      expect(inCell('A2', 'Import CSV'), findsNothing);
      await onceTheBaseSendsTheRowsBack(tester);
      expect(inCell('A2', 'Export'), findsOne);
      expect(await book.cell(1, 'Tâche'), const TextValue('Export'));
    }, variant: desktop);

    testWidgets('une case cochée dans la grille', (tester) async {
      await open(tester);
      final checkbox = find.descendant(
        of: cell('E2'),
        matching: find.byType(AppCheckbox),
      );
      bool checked() => tester.widget<AppCheckbox>(checkbox).value;
      final before = checked();

      await tester.tap(checkbox);
      await beforeTheBaseSendsTheRowsBack(tester);

      expect(checked(), !before);
      await onceTheBaseSendsTheRowsBack(tester);
      expect(checked(), !before);
      expect(await book.cell(1, 'Validé'), BoolValue(!before));
    });

    testWidgets('une catégorie choisie dans la barre d\'édition', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(cell('C2'));
      await tester.pumpAndSettle();
      expect(inCell('C2', 'À faire'), findsOne);

      await tester.tap(find.byKey(const Key('category-Terminé')));
      await beforeTheBaseSendsTheRowsBack(tester);

      expect(inCell('C2', 'Terminé'), findsOne);
      expect(inCell('C2', 'À faire'), findsNothing);
      await onceTheBaseSendsTheRowsBack(tester);
      expect(inCell('C2', 'Terminé'), findsOne);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
    });

    testWidgets('« + » cliqué deux fois de suite compte deux fois', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(cell('B1'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Augmenter de 1'));
      await beforeTheBaseSendsTheRowsBack(tester);
      await tester.tap(find.byTooltip('Augmenter de 1'));
      await onceTheBaseSendsTheRowsBack(tester);

      expect(await book.cell(0, 'Budget'), const NumberValue(1202));
    });
  });

  testWidgets('nombre : les boutons − et + changent la valeur de 1', (
    tester,
  ) async {
    await select(tester, 'B1');

    await tester.tap(find.byTooltip('Augmenter de 1'));
    await tester.pumpAndSettle();
    expect(await book.cell(0, 'Budget'), const NumberValue(1201));

    await tester.tap(find.byTooltip('Diminuer de 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Diminuer de 1'));
    await tester.pumpAndSettle();
    expect(await book.cell(0, 'Budget'), const NumberValue(1199));
  });

  testWidgets('pourcentage : la saisie accepte le signe %', (tester) async {
    await select(tester, 'H2');

    await enterInEditBar(tester, '45 %');

    expect(await book.cell(1, 'Avancement'), const NumberValue(45));
  });

  testWidgets('date : la saisie JJ/MM/AAAA est enregistrée', (tester) async {
    await select(tester, 'F1');

    await enterInEditBar(tester, '24/12/2026');

    expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 24));
  });

  testWidgets('date : « Aujourd\'hui » met la date du jour', (tester) async {
    await select(tester, 'F1');

    await tester.tap(find.text('Aujourd\'hui'));
    await tester.pumpAndSettle();

    expect(await book.cell(0, 'Échéance'), DateValue.fromDateTime(testNow));
  });

  testWidgets('durée : plusieurs écritures sont comprises', (tester) async {
    await select(tester, 'G1');

    await enterInEditBar(tester, '1h15');

    expect(
      await book.cell(0, 'Durée'),
      const DurationValue(Duration(hours: 1, minutes: 15)),
    );
  });

  testWidgets('catégorie unique : choisir une pastille remplace la valeur', (
    tester,
  ) async {
    await select(tester, 'C2');

    await tester.tap(find.byKey(const Key('category-Terminé')));
    await tester.pumpAndSettle();
    expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));

    // Picking the same pill again empties the cell.
    await tester.tap(find.byKey(const Key('category-Terminé')));
    await tester.pumpAndSettle();
    expect(await book.cell(1, 'Statut'), isNull);
  });

  testWidgets('catégorie multiple : chaque pastille s\'ajoute ou se retire', (
    tester,
  ) async {
    await select(tester, 'D2');

    await tester.tap(find.byKey(const Key('category-Urgent')));
    await tester.pumpAndSettle();
    expect(
      await book.cell(1, 'Étiquettes'),
      CategoryValue(['Technique', 'Urgent']),
    );

    await tester.tap(find.byKey(const Key('category-Technique')));
    await tester.pumpAndSettle();
    expect(await book.cell(1, 'Étiquettes'), CategoryValue(['Urgent']));
  });

  group('supprimer une catégorie depuis sa pastille', () {
    /// From the menu of its pill, which a right click opens.
    Future<void> askToDelete(WidgetTester tester, String category) async {
      await tester.tap(
        find.byKey(Key('category-$category')),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer la catégorie'));
      await tester.pumpAndSettle();
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      '« Supprimer la catégorie » demande confirmation ; « Annuler » ne '
      'change rien, et la pastille coche toujours la catégorie',
      (tester) async {
        await select(tester, 'C1');

        await askToDelete(tester, 'À faire');
        expect(
          find.text('Supprimer la catégorie « À faire » ?'),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
        await tester.pumpAndSettle();

        expect((await book.column('Statut')).categoryNames, [
          'À faire',
          'En cours',
          'Terminé',
        ]);
        expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
        await tester.tap(find.byKey(const Key('category-À faire')));
        await tester.pumpAndSettle();
        expect(await book.cell(0, 'Statut'), CategoryValue.single('À faire'));
      },
    );

    testWidgets('une catégorie unique supprimée disparaît des pastilles, et '
        'les lignes qui la portaient n\'ont plus de catégorie', (tester) async {
      await book.service.setValue(
        (await book.rows())[2],
        await book.column('Statut'),
        CategoryValue.single('À faire'),
      );
      await select(tester, 'C1');

      await askToDelete(tester, 'À faire');
      expect(
        find.text(
          'Les 2 lignes qui la portent n\'auront plus de catégorie. Ctrl+Z '
          'annule la suppression.',
        ),
        findsOneWidget,
      );
      await confirm(tester);

      expect(find.byKey(const Key('category-À faire')), findsNothing);
      expect(find.byKey(const Key('category-Terminé')), findsOneWidget);
      expect((await book.column('Statut')).categoryNames, [
        'En cours',
        'Terminé',
      ]);
      expect(await book.categoryNamesAt(0, 'Statut'), ['En cours']);
      expect(await book.categoryNamesAt(1, 'Statut'), isEmpty);
      expect(await book.categoryNamesAt(2, 'Statut'), isEmpty);
    });

    testWidgets('dans une colonne à catégories multiples, elle est retirée '
        'des cellules, qui gardent les autres', (tester) async {
      await select(tester, 'D2');

      await askToDelete(tester, 'Urgent');
      expect(
        find.text(
          'Elle sera retirée de la ligne qui la porte. Ctrl+Z annule la '
          'suppression.',
        ),
        findsOneWidget,
      );
      await confirm(tester);

      expect(find.byKey(const Key('category-Urgent')), findsNothing);
      expect(await book.categoryNamesAt(0, 'Étiquettes'), ['Design']);
      expect(await book.categoryNamesAt(1, 'Étiquettes'), ['Technique']);
    });

    testWidgets('elle sort aussi du filtre de la vue en cours', (tester) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      final statusId = (await book.column('Statut')).id;
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(statusId, CategoryAnyOf(['À faire', 'Terminé']));
      await tester.pumpAndSettle();
      await tester.tap(cell('C3'));
      await tester.pumpAndSettle();

      await askToDelete(tester, 'À faire');
      await confirm(tester);

      expect(
        container.read(viewSpecProvider(book.tasks.id)).query.filters[statusId],
        CategoryAnyOf(['Terminé']),
      );
    });
  });

  group('renommer et déplacer une catégorie depuis sa pastille', () {
    Finder pill(String category) => find.byKey(Key('category-$category'));

    final renameField = find.descendant(
      of: find.byType(EditBar),
      matching: find.byType(NameField),
    );

    Future<List<String>> statusCategories() async =>
        (await book.column('Statut')).categoryNames;

    /// By a right click on the pill.
    Future<void> openMenuOf(WidgetTester tester, String category) async {
      await tester.tap(
        pill(category),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String action) async {
      await tester.tap(inPanel(action));
      await tester.pumpAndSettle();
    }

    Future<void> rename(
      WidgetTester tester,
      String category,
      String newName,
    ) async {
      await openMenuOf(tester, category);
      await choose(tester, 'Renommer');
      await tester.enterText(renameField, newName);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    /// With the mouse, in several moves, as a user does.
    Future<TestGesture> startDragging(
      WidgetTester tester,
      String dragged,
      String target,
    ) async {
      final from = tester.getCenter(pill(dragged));
      final to = tester.getCenter(pill(target));
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 50));
      return gesture;
    }

    Future<void> dragOnto(
      WidgetTester tester,
      String dragged,
      String target,
    ) async {
      final gesture = await startDragging(tester, dragged, target);
      await gesture.up();
      await tester.pumpAndSettle();
    }

    void expectPillsInOrder(WidgetTester tester, List<String> categories) {
      final lefts = [
        for (final category in categories) tester.getTopLeft(pill(category)).dx,
      ];
      expect(lefts, orderedEquals([...lefts]..sort()));
    }

    testWidgets('« Renommer » remplace la pastille par un champ qui a le '
        'focus, son nom tout sélectionné', (tester) async {
      await select(tester, 'C1');

      await openMenuOf(tester, 'À faire');
      await choose(tester, 'Renommer');

      final editable = tester.widget<EditableText>(
        find.descendant(of: renameField, matching: find.byType(EditableText)),
      );
      expect(editable.controller.text, 'À faire');
      expect(
        editable.controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 'À faire'.length),
      );
      expect(editable.focusNode.hasFocus, isTrue);
      expect(
        find.descendant(of: pill('À faire'), matching: renameField),
        findsOneWidget,
      );
    });

    testWidgets('Entrée enregistre le nouveau nom : la pastille, la colonne '
        'et les cellules le portent, à la même place', (tester) async {
      await select(tester, 'C1');

      await rename(tester, 'À faire', 'À trier');

      expect(renameField, findsNothing);
      expect(pill('À faire'), findsNothing);
      expectPillsInOrder(tester, ['À trier', 'En cours', 'Terminé']);
      expect(await statusCategories(), ['À trier', 'En cours', 'Terminé']);
      expect(await book.categoryNamesAt(1, 'Statut'), ['À trier']);
      expect(await book.categoryNamesAt(0, 'Statut'), ['En cours']);
    });

    testWidgets('Échap abandonne : la catégorie garde son nom', (tester) async {
      await select(tester, 'C1');
      await openMenuOf(tester, 'À faire');
      await choose(tester, 'Renommer');

      await tester.enterText(renameField, 'À trier');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(renameField, findsNothing);
      expect(pill('À faire'), findsOneWidget);
      expect(await statusCategories(), ['À faire', 'En cours', 'Terminé']);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
    });

    testWidgets('le nom d\'une autre catégorie est refusé : la pastille garde '
        'le sien', (tester) async {
      await select(tester, 'C1');

      await rename(tester, 'À faire', 'Terminé');

      expect(renameField, findsNothing);
      expect(pill('À faire'), findsOneWidget);
      expect(await statusCategories(), ['À faire', 'En cours', 'Terminé']);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
      expect(await book.cell(2, 'Statut'), CategoryValue.single('Terminé'));
    });

    testWidgets('le filtre de la vue en cours la cite toujours', (
      tester,
    ) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      final statusId = (await book.column('Statut')).id;
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(statusId, CategoryAnyOf(['À faire', 'Terminé']));
      await tester.pumpAndSettle();
      await tester.tap(cell('C3'));
      await tester.pumpAndSettle();

      await rename(tester, 'À faire', 'À trier');

      expect(
        container.read(viewSpecProvider(book.tasks.id)).query.filters[statusId],
        CategoryAnyOf(['À faire', 'Terminé']),
      );
      // The row that held it is still shown.
      expect(cell('A2'), findsOneWidget);
    });

    testWidgets('un groupe replié le reste une fois sa catégorie renommée', (
      tester,
    ) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      final status = await book.column('Statut');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setGroupBy(status.id);
      await tester.pumpAndSettle();
      // The categories of the test workbook are known by their first name.
      RowGroup toDoGroup() => container
          .read(rowGroupsProvider(book.tasks.id))!
          .firstWhere((group) => group.categoryId == 'À faire');
      container
          .read(collapsedGroupsProvider.notifier)
          .toggle(status, toDoGroup());
      await tester.pumpAndSettle();
      expect(cell('A2'), findsNothing);
      await tester.tap(cell('C1'));
      await tester.pumpAndSettle();

      await rename(tester, 'À faire', 'À trier');

      expect(find.text('À trier'), findsWidgets);
      expect(container.read(collapsedGroupsProvider), {
        CollapsedGroups.idOf(status, toDoGroup()),
      });
      expect(cell('A2'), findsNothing);
    });

    testWidgets('« Déplacer vers la droite » ou « vers la gauche » échange '
        'la pastille avec sa voisine ; au bord, l\'entrée est grisée', (
      tester,
    ) async {
      PanelItem item(String label) =>
          tester.widget<PanelItem>(find.widgetWithText(PanelItem, label));
      await select(tester, 'C1');

      await openMenuOf(tester, 'À faire');
      expect(item('Déplacer vers la gauche').onTap, isNull);
      await choose(tester, 'Déplacer vers la droite');

      expect(await statusCategories(), ['En cours', 'À faire', 'Terminé']);
      expectPillsInOrder(tester, ['En cours', 'À faire', 'Terminé']);

      await openMenuOf(tester, 'Terminé');
      expect(item('Déplacer vers la droite').onTap, isNull);
      await choose(tester, 'Déplacer vers la gauche');

      expect(await statusCategories(), ['En cours', 'Terminé', 'À faire']);
      expectPillsInOrder(tester, ['En cours', 'Terminé', 'À faire']);
    });

    testWidgets('glisser une pastille sur une autre lui fait prendre sa '
        'place, vers la droite comme vers la gauche, sans toucher à la '
        'cellule', (tester) async {
      await select(tester, 'C1');

      await dragOnto(tester, 'À faire', 'Terminé');

      expect(await statusCategories(), ['En cours', 'Terminé', 'À faire']);
      expectPillsInOrder(tester, ['En cours', 'Terminé', 'À faire']);

      await dragOnto(tester, 'À faire', 'En cours');

      expect(await statusCategories(), ['À faire', 'En cours', 'Terminé']);
      expectPillsInOrder(tester, ['À faire', 'En cours', 'Terminé']);
      expect(await book.cell(0, 'Statut'), CategoryValue.single('En cours'));
    });

    testWidgets('pendant le glisser, une barre montre de quel côté de la '
        'pastille survolée l\'autre va se poser', (tester) async {
      Finder dropLineIn(String category) => find.descendant(
        of: pill(category),
        matching: find.byWidgetPredicate(
          (widget) => widget is ColoredBox && widget.color == AppColors.accent,
        ),
      );
      await select(tester, 'C1');

      final towardsTheRight = await startDragging(tester, 'À faire', 'Terminé');
      expect(
        tester.getCenter(dropLineIn('Terminé')).dx,
        greaterThan(tester.getTopRight(pill('Terminé')).dx),
      );
      await towardsTheRight.up();
      await tester.pumpAndSettle();
      expect(dropLineIn('Terminé'), findsNothing);

      final towardsTheLeft = await startDragging(tester, 'À faire', 'En cours');
      expect(
        tester.getCenter(dropLineIn('En cours')).dx,
        lessThan(tester.getTopLeft(pill('En cours')).dx),
      );
      await towardsTheLeft.up();
      await tester.pumpAndSettle();
    });
  });

  testWidgets(
    'catégorie : en créer une l\'ajoute à la colonne et à la cellule',
    (tester) async {
      await select(tester, 'C1');

      await tester.enterText(
        find.widgetWithText(TextField, 'Nouvelle catégorie'),
        'Bloqué',
      );
      await tester.tap(find.text('Ajouter'));
      await tester.pumpAndSettle();

      expect(await book.categoryNamesAt(0, 'Statut'), ['Bloqué']);
      expect((await book.column('Statut')).categoryNames, contains('Bloqué'));
      expect(find.byKey(const Key('category-Bloqué')), findsOneWidget);
    },
  );

  testWidgets('booléen : Vrai ou Faux depuis la barre d\'édition', (
    tester,
  ) async {
    await select(tester, 'E2');

    await tester.tap(find.text('Vrai'));
    await tester.pumpAndSettle();
    expect(await book.cell(1, 'Validé'), const BoolValue(true));

    await tester.tap(find.text('Faux'));
    await tester.pumpAndSettle();
    expect(await book.cell(1, 'Validé'), const BoolValue(false));
  });

  testWidgets('la croix vide la cellule', (tester) async {
    await select(tester, 'A1');

    await tester.tap(find.byTooltip('Vider la cellule'));
    await tester.pumpAndSettle();

    expect(await book.cell(0, 'Tâche'), isNull);
  });

  testWidgets('la barre d\'édition garde sa hauteur d\'un type à l\'autre', (
    tester,
  ) async {
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    // Without a selection, both bars already have their final height.
    final height = tester.getSize(find.byType(EditBar)).height;
    final styleHeight = tester.getSize(find.byType(StyleBar)).height;

    await tester.tap(cell('A1'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(EditBar)).height, height);
    expect(tester.getSize(find.byType(StyleBar)).height, styleHeight);

    for (final column in ['B', 'C', 'D', 'E', 'F', 'G', 'H', 'I']) {
      await tester.tap(cell('${column}1'));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(EditBar)).height,
        height,
        reason: 'colonne $column',
      );
    }
  });

  group('référence', () {
    testWidgets('chercher puis choisir une ligne de la feuille liée', (
      tester,
    ) async {
      await select(tester, 'I3');
      expect(find.text('Aucune référence'), findsOneWidget);

      await tester.tap(find.text('Rechercher dans Équipe'));
      await tester.pumpAndSettle();
      expect(inPanel('Camille Martin'), findsOneWidget);
      expect(inPanel('Hugo Petit'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Rechercher une ligne'),
        'inès',
      );
      await tester.pumpAndSettle();
      expect(inPanel('Camille Martin'), findsNothing);

      await tester.tap(inPanel('Inès Moreau'));
      await tester.pumpAndSettle();

      final people = await book.rows(book.team);
      expect(await book.cell(2, 'Responsable'), ReferenceValue([people[2].id]));
      // In 1–n, the panel closes and the selection shows.
      expect(find.byKey(const Key('popover-panel')), findsNothing);
      expect(find.text('Inès Moreau'), findsWidgets);
    });

    testWidgets('en 1–n, choisir une autre ligne remplace la référence', (
      tester,
    ) async {
      await select(tester, 'I1');

      await tester.tap(find.text('Rechercher dans Équipe'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Hugo Petit'));
      await tester.pumpAndSettle();

      final people = await book.rows(book.team);
      expect(await book.cell(0, 'Responsable'), ReferenceValue([people[1].id]));
    });

    testWidgets('en n–n, plusieurs lignes peuvent être choisies', (
      tester,
    ) async {
      final column = await book.column('Responsable');
      await book.service.configureReference(
        column,
        column.reference!.copyWith(cardinality: Cardinality.many),
      );
      await select(tester, 'I1');

      await tester.tap(find.text('Rechercher dans Équipe'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Hugo Petit'));
      await tester.pumpAndSettle();

      final people = await book.rows(book.team);
      expect(
        await book.cell(0, 'Responsable'),
        ReferenceValue([people[0].id, people[1].id]),
      );
      // The panel stays open to keep picking.
      expect(find.byKey(const Key('popover-panel')), findsOneWidget);
    });

    testWidgets('en n–n, la cellule et la barre d\'édition montrent les lignes '
        'dans l\'ordre de leur feuille, pas dans celui de leur choix', (
      tester,
    ) async {
      final column = await book.column('Responsable');
      await book.service.configureReference(
        column,
        column.reference!.copyWith(cardinality: Cardinality.many),
      );
      final people = await book.rows(book.team);
      await book.store.rows.setCell(
        (await book.rows(book.tasks)).first.id,
        column.id,
        ReferenceValue([people[2].id, people[0].id]),
      );
      await select(tester, 'I1');

      final camille = find.text('Camille Martin');
      final ines = find.text('Inès Moreau');
      expect(camille, findsNWidgets(2));
      expect(ines, findsNWidgets(2));
      for (final shown in [0, 1]) {
        expect(
          tester.getTopLeft(camille.at(shown)).dx,
          lessThan(tester.getTopLeft(ines.at(shown)).dx),
        );
      }
    });

    testWidgets('en n–n, après un clic sur une ligne, la saisie va toujours '
        'dans le champ de recherche', (tester) async {
      final column = await book.column('Responsable');
      await book.service.configureReference(
        column,
        column.reference!.copyWith(cardinality: Cardinality.many),
      );
      await select(tester, 'I1');
      await tester.tap(find.text('Rechercher dans Équipe'));
      await tester.pumpAndSettle();

      await tester.tap(inPanel('Hugo Petit'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();

      final search = find.descendant(
        of: find.widgetWithText(TextField, 'Rechercher une ligne'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(search).focusNode.hasFocus, isTrue);
      tester.testTextInput.enterText('inès');
      await tester.pumpAndSettle();
      expect(inPanel('Camille Martin'), findsNothing);
      expect(inPanel('Inès Moreau'), findsOne);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('la loupe règle les colonnes de recherche', (tester) async {
      await select(tester, 'I3');

      await tester.tap(find.byTooltip('Paramétrer la recherche'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Pôle'));
      await tester.pumpAndSettle();
      await closePanel(tester);

      final teamColumns = await book.columns(book.team);
      expect((await book.column('Responsable')).reference?.searchColumnIds, [
        teamColumns[0].id,
        teamColumns[1].id,
      ]);

      // The search now matches on the "Pôle" column.
      await tester.tap(find.text('Rechercher dans Équipe'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Rechercher une ligne'),
        'design',
      );
      await tester.pumpAndSettle();
      expect(inPanel('Camille Martin'), findsOneWidget);
      expect(inPanel('Inès Moreau'), findsOneWidget);
      expect(inPanel('Hugo Petit'), findsNothing);
    });

    testWidgets('la loupe du champ de recherche garde sa taille', (
      tester,
    ) async {
      await select(tester, 'I3');
      await tester.tap(find.text('Rechercher dans Équipe'));
      await tester.pumpAndSettle();

      final magnifier = find.descendant(
        of: find.widgetWithText(TextField, 'Rechercher une ligne'),
        matching: find.byType(AppIcon),
      );
      expect(tester.getSize(magnifier), const Size.square(14));
    });

    testWidgets('la grille affiche le libellé de la ligne référencée', (
      tester,
    ) async {
      await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();

      expect(find.text('Camille Martin'), findsOneWidget);

      // Renaming the person in "Équipe" updates the reference.
      final teamColumns = await book.columns(book.team);
      final people = await book.rows(book.team);
      await book.store.rows.setCell(
        people[0].id,
        teamColumns[0].id,
        const TextValue('Camille Durand'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Camille Durand'), findsOneWidget);
      expect(find.text('Camille Martin'), findsNothing);
    });
  });
}
