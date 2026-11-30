import 'package:excellium_app/features/editing/edit_bar.dart';
import 'package:excellium_app/features/styling/style_bar.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
    // Comme dans l'application de bureau : souris, et règles de focus et de
    // sélection d'un ordinateur.
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

    /// Clique à la souris : un clic hors d'un champ lui retire le focus.
    Future<void> click(WidgetTester tester, Finder target) async {
      await tester.tap(target, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    Future<void> open(WidgetTester tester) async {
      await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
    }

    /// Le champ qui reçoit ce qu'on tape, s'il y en a un.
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
      // Le champ qui a pris la saisie est dans la case, pas dans la barre.
      expect(
        tester.widget<TextField>(cellField('A2')).focusNode?.hasFocus,
        isTrue,
      );
      // Tout est sélectionné : taper remplace la valeur.
      expect(
        field.controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 10),
      );

      // On tape sans avoir cliqué dans la barre d'édition.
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

    testWidgets('le texte ne bouge pas quand la case passe en saisie', (
      tester,
    ) async {
      await open(tester);

      /// Bords gauche et droit des caractères et ligne de base, à l'écran.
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

      // Un texte aligné à gauche, puis un nombre aligné à droite.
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

    testWidgets('ce qu\'on tape dans la case se voit dans la barre', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A2'));

      tester.testTextInput.enterText('Export');
      await tester.pump();

      expect(tester.widget<TextField>(barField()).controller?.text, 'Export');
      // Rien n'est enregistré avant la validation.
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
      // La nouvelle case a pris la saisie, avec sa propre valeur.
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

      // La sélection est passée en A3 : quitter A2 n'a rien réécrit, une
      // seule annulation suffit à tout défaire.
      final service = container.read(workbookServiceProvider);
      await service.undo();
      await tester.pumpAndSettle();
      expect(await book.cell(1, 'Tâche'), const TextValue('Import CSV'));
      expect(service.history.canUndo, isFalse);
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
      // Quitter la case n'enregistre plus rien.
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

    testWidgets('catégorie : le clic ouvre le champ « Nouvelle catégorie »', (
      tester,
    ) async {
      await open(tester);
      // En venant d'une cellule Texte, dont le champ vient de disparaître.
      await click(tester, cell('A1'));
      await click(tester, cell('C2'));

      expect(focusedField(tester)?.controller.text, '');
      tester.testTextInput.enterText('Bloqué');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Bloqué'));
    }, variant: desktop);

    testWidgets(
      'booléen ou référence : pas de champ, rien ne prend la saisie',
      (tester) async {
        await open(tester);
        await click(tester, cell('A1'));

        await click(tester, cell('I2'));
        expect(editReference('Responsable:2'), findsOneWidget);
        expect(focusedField(tester), isNull);
      },
      variant: desktop,
    );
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

    expect(
      await book.cell(0, 'Échéance'),
      DateValue.fromDateTime(DateTime.now()),
    );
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

    // Rechoisir la même pastille vide la cellule.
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

      expect(await book.cell(0, 'Statut'), CategoryValue.single('Bloqué'));
      expect((await book.column('Statut')).options, contains('Bloqué'));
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
    // Sans sélection, les deux barres ont déjà leur hauteur définitive.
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
      // En 1–n le panneau se referme et la sélection s'affiche.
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
      // Le panneau reste ouvert pour continuer à choisir.
      expect(find.byKey(const Key('popover-panel')), findsOneWidget);
    });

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

      // La recherche trouve maintenant par le pôle.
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

    testWidgets('la grille affiche le libellé de la ligne référencée', (
      tester,
    ) async {
      await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();

      expect(find.text('Camille Martin'), findsOneWidget);

      // Renommer la personne dans « Équipe » met à jour la référence.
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
