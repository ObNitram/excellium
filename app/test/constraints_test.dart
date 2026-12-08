import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/constraints/constraint_mark.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The sample workbook: "Budget" (B) holds 1 200, 850 and 600, "Validé" (E)
/// is checked on rows 1 and 3, "Échéance" (F) is 04/12, 11/12 and 27/11/2026,
/// "Avancement" (H) is 60, 0 and 100 %. Today is 07/12/2026.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  const quote = 'Au-delà de 1 000, il faut un devis.';

  Future<ProviderContainer> open(WidgetTester tester) async {
    final container = await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> constrain(
    String columnName,
    List<ConstraintCondition> conditions,
  ) async {
    final column = await book.column(columnName);
    await book.service.setColumnConstraints(
      column,
      column.constraints.withConditions(conditions),
    );
  }

  Future<List<ConstraintCondition>> conditionsOf(String columnName) async =>
      (await book.column(columnName)).constraints.conditions;

  Future<void> openConstraints(WidgetTester tester, String columnName) async {
    await openColumnMenu(tester, columnName);
    await tester.tap(find.byKey(const Key('column-constraints')));
    await tester.pumpAndSettle();
  }

  Finder fieldWithHint(String hint) => find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.hintText == hint,
    description: 'champ « $hint »',
  );
  final formulaFields = fieldWithHint('=Fin >= Début');
  final messageFields = fieldWithHint('Message, facultatif');
  final addCondition = find.byKey(const Key('constraint-add-condition'));

  String fieldText(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  Future<void> submit(WidgetTester tester, Finder field, String text) async {
    await tester.enterText(field, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  /// The explanation of the mark of the cell, `null` without a mark.
  String? markOf(WidgetTester tester, String reference) {
    final mark = find.descendant(
      of: cell(reference),
      matching: find.byType(ConstraintMark),
    );
    if (mark.evaluate().isEmpty) return null;
    return tester
        .widget<Tooltip>(
          find.ancestor(of: mark, matching: find.byType(Tooltip)),
        )
        .message;
  }

  /// What the counter of the title bar says, `null` when it is not shown.
  String? counter(WidgetTester tester) {
    final button = find.byKey(const Key('constraint-violations'));
    if (button.evaluate().isEmpty) return null;
    return tester
        .widget<Tooltip>(
          find.ancestor(of: button, matching: find.byType(Tooltip)).first,
        )
        .message;
  }

  Finder checkboxOf(String reference) =>
      find.descendant(of: cell(reference), matching: find.byType(AppCheckbox));

  Future<void> typeInCell(
    WidgetTester tester,
    String reference,
    String text,
  ) async {
    await tester.tap(cell(reference));
    await tester.pumpAndSettle();
    await tester.enterText(cellField(reference), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  group('panneau des contraintes', () {
    testWidgets('Obligatoire et Unique se règlent, et le menu compte les '
        'contraintes', (tester) async {
      await open(tester);
      await openConstraints(tester, 'Tâche');
      expect(find.text('Aucune'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('constraint-not-empty')),
          matching: find.text('Erreur'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('constraint-unique')),
          matching: find.text('Avertissement'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        (await book.column('Tâche')).constraints,
        const ColumnConstraints(
          notEmpty: ConstraintSeverity.error,
          unique: ConstraintSeverity.warning,
        ),
      );
      expect(find.text('2 actives'), findsOneWidget);
    });

    testWidgets('ni minimum ni maximum ; pas d\'unicité pour une colonne '
        'Booléen', (tester) async {
      // The column menu beside it has its own minimum, that of its filter.
      Finder inConstraintsPanel(String text) => find.descendant(
        of: find
            .ancestor(
              of: find.text('Conditions'),
              matching: find.byKey(const Key('popover-panel')),
            )
            .first,
        matching: find.text(text),
      );
      await open(tester);
      await openConstraints(tester, 'Budget');
      expect(inConstraintsPanel('Conditions'), findsOneWidget);
      expect(inConstraintsPanel('Obligatoire'), findsOneWidget);
      expect(inConstraintsPanel('Minimum'), findsNothing);
      expect(inConstraintsPanel('Maximum'), findsNothing);
      await closePanel(tester);

      await openConstraints(tester, 'Validé');
      expect(find.byKey(const Key('constraint-unique')), findsNothing);
      expect(inConstraintsPanel('Conditions'), findsOneWidget);
    });

    testWidgets('une colonne Formule n\'a pas de contraintes', (tester) async {
      final added = await book.service.addColumn(book.tasks.id);
      await book.service.renameColumn(added, 'Total');
      await book.service.changeColumnType(
        await book.column('Total'),
        ColumnType.formula,
      );
      await open(tester);

      await openColumnMenu(tester, 'Total');

      expect(find.byKey(const Key('column-constraints')), findsNothing);
    });

    testWidgets('une condition ajoutée n\'est enregistrée que si sa formule '
        'donne vrai ou faux ; sinon la raison s\'affiche', (tester) async {
      await open(tester);
      await openConstraints(tester, 'Budget');
      expect(formulaFields, findsNothing);

      await tester.tap(addCondition);
      await tester.pumpAndSettle();
      expect(formulaFields, findsOneWidget);
      expect(
        tester.widget<TextField>(formulaFields).focusNode!.hasFocus,
        isTrue,
      );

      await submit(tester, formulaFields, '=Budget × 2');
      expect(
        find.textContaining(
          'Ce calcul donne un résultat de type Nombre ; une condition '
          'donne Vrai ou Faux',
        ),
        findsOneWidget,
      );
      await submit(tester, formulaFields, '=Budget <= Plafond');
      expect(find.text('Colonne inconnue : « Plafond ».'), findsOneWidget);
      expect(await conditionsOf('Budget'), isEmpty);

      // The leading "=" is optional.
      await submit(tester, formulaFields, 'Budget <= 1000');
      expect(find.textContaining('Colonne inconnue'), findsNothing);
      expect(await conditionsOf('Budget'), const [
        ConstraintCondition('Budget <= 1000', ConstraintSeverity.warning),
      ]);
      expect(find.text('1 active'), findsOneWidget);
    });

    testWidgets('le message et le niveau d\'une condition s\'enregistrent', (
      tester,
    ) async {
      await open(tester);
      await openConstraints(tester, 'Budget');
      await tester.tap(addCondition);
      await tester.pumpAndSettle();
      await submit(tester, formulaFields, '=Budget <= 1000');

      await submit(tester, messageFields, '  $quote ');
      final budget = await book.column('Budget');
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('constraint-conditions-${budget.id.value}')),
          matching: find.text('Erreur'),
        ),
      );
      await tester.pumpAndSettle();

      expect(await conditionsOf('Budget'), const [
        ConstraintCondition(
          'Budget <= 1000',
          ConstraintSeverity.error,
          message: quote,
        ),
      ]);
    });

    testWidgets('une condition en cours de saisie, puis un clic sur '
        'Obligatoire : les deux sont enregistrées', (tester) async {
      await open(tester);
      await openConstraints(tester, 'Budget');
      await tester.tap(addCondition);
      await tester.pumpAndSettle();
      await tester.enterText(formulaFields, '=Budget <= 1000');

      // On a desktop, the click takes the focus from the field, which saves
      // the condition, before Obligatoire changes.
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('constraint-not-empty')),
          matching: find.text('Erreur'),
        ),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(
        (await book.column('Budget')).constraints,
        const ColumnConstraints(
          notEmpty: ConstraintSeverity.error,
          conditions: [
            ConstraintCondition('Budget <= 1000', ConstraintSeverity.warning),
          ],
        ),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('le niveau choisi avant la formule est gardé pour elle', (
      tester,
    ) async {
      await open(tester);
      await openConstraints(tester, 'Budget');
      await tester.tap(addCondition);
      await tester.pumpAndSettle();
      final budget = await book.column('Budget');
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('constraint-conditions-${budget.id.value}')),
          matching: find.text('Erreur'),
        ),
      );
      await tester.pumpAndSettle();
      expect(await conditionsOf('Budget'), isEmpty);

      await submit(tester, formulaFields, '=Budget > 0');

      expect(await conditionsOf('Budget'), const [
        ConstraintCondition('Budget > 0', ConstraintSeverity.error),
      ]);
    });

    testWidgets('plusieurs conditions ; la corbeille retire la sienne, Échap '
        'rétablit le champ', (tester) async {
      await constrain('Budget', const [
        ConstraintCondition('Budget > 0', ConstraintSeverity.error),
        ConstraintCondition(
          'Budget <= 1000',
          ConstraintSeverity.warning,
          message: quote,
        ),
      ]);
      await open(tester);
      await openConstraints(tester, 'Budget');
      expect(formulaFields, findsNWidgets(2));
      expect(fieldText(tester, formulaFields.first), '=Budget > 0');
      expect(fieldText(tester, messageFields.last), quote);
      expect(find.text('2 actives'), findsOneWidget);

      await tester.enterText(formulaFields.first, '=Budget >');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(fieldText(tester, formulaFields.first), '=Budget > 0');

      await tester.tap(find.byTooltip('Retirer la condition').first);
      await tester.pumpAndSettle();

      expect(await conditionsOf('Budget'), const [
        ConstraintCondition(
          'Budget <= 1000',
          ConstraintSeverity.warning,
          message: quote,
        ),
      ]);
      expect(formulaFields, findsOneWidget);
      expect(fieldText(tester, formulaFields), '=Budget <= 1000');
      expect(fieldText(tester, messageFields), quote);
    });

    testWidgets('vider la formule retire la condition', (tester) async {
      await constrain('Budget', const [
        ConstraintCondition('Budget > 0', ConstraintSeverity.error),
      ]);
      await open(tester);
      await openConstraints(tester, 'Budget');

      await submit(tester, formulaFields, '');

      expect(await conditionsOf('Budget'), isEmpty);
    });

    testWidgets('une condition en cours de saisie est enregistrée à la '
        'fermeture du panneau', (tester) async {
      await open(tester);
      await openConstraints(tester, 'Budget');
      await tester.tap(addCondition);
      await tester.pumpAndSettle();
      await tester.enterText(formulaFields, '=Budget > 0');

      await closePanel(tester);

      expect(await conditionsOf('Budget'), const [
        ConstraintCondition('Budget > 0', ConstraintSeverity.warning),
      ]);
    });

    testWidgets('un changement annulé : le panneau suit', (tester) async {
      final container = await open(tester);
      await openConstraints(tester, 'Budget');
      await tester.tap(addCondition);
      await tester.pumpAndSettle();
      await submit(tester, formulaFields, '=Budget > 0');
      await submit(tester, messageFields, 'Positif.');

      await container.read(workbookServiceProvider).undo();
      await tester.pumpAndSettle();
      expect(fieldText(tester, messageFields), '');

      await container.read(workbookServiceProvider).undo();
      await tester.pumpAndSettle();
      expect(formulaFields, findsNothing);
      expect(await conditionsOf('Budget'), isEmpty);
    });

    testWidgets('les listes des fonctions et des colonnes écrivent au '
        'curseur, sans signaler la formule à moitié écrite', (tester) async {
      await open(tester);
      await openConstraints(tester, 'Budget');
      await tester.tap(addCondition);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Toutes les fonctions').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        fieldWithHint('Rechercher une fonction'),
        'Vrai si toutes',
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(fieldText(tester, formulaFields), '=Et(');

      await tester.tap(find.byTooltip('Toutes les colonnes').last);
      await tester.pumpAndSettle();
      await tester.enterText(fieldWithHint('Rechercher une colonne'), 'Valid');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(fieldText(tester, formulaFields), '=Et(Validé');
      expect(find.text('La formule est incomplète.'), findsNothing);
      expect(
        tester.widget<TextField>(formulaFields).focusNode!.hasFocus,
        isTrue,
      );

      await submit(tester, formulaFields, '=Et(Validé; Budget > 0)');
      expect(await conditionsOf('Budget'), const [
        ConstraintCondition(
          'Et(Validé; Budget > 0)',
          ConstraintSeverity.warning,
        ),
      ]);
    });
  });

  group('bouton de la barre d\'édition', () {
    final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
    final button = find.byKey(const Key('edit-bar-constraints'));

    IconBtn buttonWidget(WidgetTester tester) => tester.widget<IconBtn>(button);

    Future<void> select(WidgetTester tester, String reference) async {
      await tester.tap(cell(reference), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    testWidgets('à droite du type, il ouvre les contraintes de la colonne de '
        'la cellule', (tester) async {
      await open(tester);
      await select(tester, 'B1');

      // Right after the type, left of the input.
      final type = tester.getRect(find.byKey(const Key('edit-type')));
      expect(tester.getRect(button).left - type.right, lessThan(4));
      expect(
        tester.getRect(button).right,
        lessThan(tester.getRect(find.byTooltip('Diminuer de 1')).left),
      );
      expect(
        buttonWidget(tester).tooltip,
        'Contraintes de la colonne : aucune',
      );
      expect(buttonWidget(tester).color, AppColors.textSubtle);

      await tester.tap(button, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(inPanel('Conditions'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('constraint-not-empty')),
          matching: find.text('Erreur'),
        ),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(
        (await book.column('Budget')).constraints.notEmpty,
        ConstraintSeverity.error,
      );
      expect(inPanel('Conditions'), findsNothing);
      expect(
        buttonWidget(tester).tooltip,
        'Contraintes de la colonne : 1 active',
      );
      expect(buttonWidget(tester).color, AppColors.accent);
    }, variant: desktop);

    testWidgets('aussi quand toute la colonne est sélectionnée', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Budget'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();

      expect(editReference('Budget'), findsOneWidget);
      expect(button, findsOneWidget);
      expect(
        tester.getRect(button).left -
            tester.getRect(find.byKey(const Key('edit-type'))).right,
        lessThan(4),
      );
    }, variant: desktop);

    testWidgets('une saisie en cours reste quand le panneau s\'ouvre et se '
        'ferme', (tester) async {
      await open(tester);
      await select(tester, 'B1');
      await tester.enterText(cellField('B1'), '999');
      await tester.pump();

      await tester.tap(button, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(fieldText(tester, cellField('B1')), '999');
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    }, variant: desktop);

    testWidgets('pas de bouton pour une colonne Formule', (tester) async {
      final added = await book.service.addColumn(book.tasks.id);
      await book.service.renameColumn(added, 'Total');
      await book.service.changeColumnType(
        await book.column('Total'),
        ColumnType.formula,
      );
      await book.service.setFormula(await book.column('Total'), 'Budget × 2');
      await open(tester);

      await select(tester, 'J1');
      expect(editReference('Total:1'), findsOneWidget);
      expect(button, findsNothing);

      // The header, the bar also showing the name.
      await tester.tap(find.text('Total').last, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(editReference('Total'), findsOneWidget);
      expect(button, findsNothing);
    }, variant: desktop);
  });

  group('cellules signalées', () {
    testWidgets('une cellule qui ne respecte pas une condition porte une '
        'marque, son infobulle l\'explique, le compteur la compte', (
      tester,
    ) async {
      await constrain('Budget', const [
        ConstraintCondition(
          'Budget <= 1000',
          ConstraintSeverity.warning,
          message: quote,
        ),
      ]);
      await constrain('Échéance', const [
        ConstraintCondition(
          'Échéance >= Aujourdhui()',
          ConstraintSeverity.error,
        ),
      ]);
      await open(tester);

      expect(markOf(tester, 'B1'), 'Avertissement : $quote');
      expect(markOf(tester, 'B2'), isNull);
      expect(
        markOf(tester, 'F1'),
        'Erreur : condition non vérifiée, =Échéance >= Aujourdhui().',
      );
      expect(markOf(tester, 'F2'), isNull);
      expect(markOf(tester, 'F3'), isNotNull);
      expect(
        counter(tester),
        startsWith(
          '1 cellule en avertissement et 2 cellules en erreur dans '
          '« Tâches »',
        ),
      );
    });

    testWidgets('une cellule vide n\'est pas vérifiée', (tester) async {
      await constrain('Validé', const [
        ConstraintCondition('Avancement > 50', ConstraintSeverity.warning),
      ]);
      await open(tester);

      // Row 2 is unchecked, but its box is empty, not false.
      expect(markOf(tester, 'E2'), isNull);
      expect(markOf(tester, 'E1'), isNull);
      expect(counter(tester), isNull);
    });

    testWidgets('plusieurs conditions fausses : une ligne chacune dans '
        'l\'infobulle, et la marque du plus grave', (tester) async {
      await constrain('Budget', const [
        ConstraintCondition('Budget <= 1000', ConstraintSeverity.warning),
        ConstraintCondition(
          'Budget < 1100',
          ConstraintSeverity.error,
          message: 'Trop cher.',
        ),
      ]);
      await open(tester);

      expect(
        markOf(tester, 'B1'),
        'Avertissement : condition non vérifiée, =Budget <= 1000.\n'
        'Erreur : Trop cher.',
      );
      expect(
        tester
            .widget<ConstraintMark>(
              find.descendant(
                of: cell('B1'),
                matching: find.byType(ConstraintMark),
              ),
            )
            .severity,
        ConstraintSeverity.error,
      );
      expect(counter(tester), startsWith('1 cellule en erreur'));
    });

    testWidgets('le compteur sélectionne tour à tour chaque cellule '
        'signalée, et la barre d\'édition montre son signe', (tester) async {
      await constrain('Budget', const [
        ConstraintCondition('Budget <= 1000', ConstraintSeverity.warning),
      ]);
      await constrain('Échéance', const [
        ConstraintCondition(
          'Échéance >= Aujourdhui()',
          ConstraintSeverity.error,
        ),
      ]);
      await open(tester);
      final button = find.byKey(const Key('constraint-violations'));
      final status = find.byKey(const Key('cell-constraint-status'));

      for (final reference in [
        'Budget:1',
        'Échéance:1',
        'Échéance:3',
        'Budget:1',
      ]) {
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(editReference(reference), findsOneWidget, reason: reference);
        expect(status, findsOneWidget, reason: reference);
      }

      await tester.tap(cell('B2'));
      await tester.pumpAndSettle();
      expect(status, findsNothing);
    });
  });

  group('une condition suit les colonnes qu\'elle cite', () {
    testWidgets('cocher ou décocher la colonne citée met à jour la marque et '
        'le compteur', (tester) async {
      await constrain('Budget', const [
        ConstraintCondition(
          'Ou(Non(Validé); Budget <= 1000)',
          ConstraintSeverity.warning,
        ),
      ]);
      await open(tester);
      expect(markOf(tester, 'B1'), isNotNull);
      expect(counter(tester), isNotNull);

      await tester.tap(checkboxOf('E1'));
      await tester.pumpAndSettle();
      expect(markOf(tester, 'B1'), isNull);
      expect(counter(tester), isNull);

      await tester.tap(checkboxOf('E1'));
      await tester.pumpAndSettle();
      expect(markOf(tester, 'B1'), isNotNull);
      expect(counter(tester), isNotNull);
    });

    testWidgets('saisir dans la colonne citée met à jour la marque', (
      tester,
    ) async {
      await constrain('Avancement', const [
        ConstraintCondition(
          'Avancement <= Budget / 10',
          ConstraintSeverity.error,
        ),
      ]);
      await open(tester);
      expect(markOf(tester, 'H3'), isNotNull);
      expect(markOf(tester, 'H1'), isNull);

      await typeInCell(tester, 'B3', '2000');
      expect(markOf(tester, 'H3'), isNull);

      await typeInCell(tester, 'B1', '500');
      expect(markOf(tester, 'H1'), isNotNull);
    });

    testWidgets('le signe de la cellule sélectionnée suit une colonne qu\'elle '
        'cite, changée ailleurs', (tester) async {
      await constrain('Avancement', const [
        ConstraintCondition(
          'Avancement <= Budget / 10',
          ConstraintSeverity.error,
        ),
      ]);
      final container = await open(tester);
      final status = find.byKey(const Key('cell-constraint-status'));
      await tester.tap(cell('H3'));
      await tester.pumpAndSettle();
      expect(status, findsOneWidget);

      // By the assistant, for example.
      final rows = await book.rows();
      await container
          .read(workbookServiceProvider)
          .setValue(
            rows[2],
            await book.column('Budget'),
            const NumberValue(2000),
          );
      await tester.pumpAndSettle();

      expect(status, findsNothing);
      expect(markOf(tester, 'H3'), isNull);
    });

    testWidgets('une condition qui lit une autre feuille, par une colonne '
        'Référence, suit cette feuille', (tester) async {
      // Responsable points to Équipe: Camille (Design) on row 1, Hugo
      // (Développement) on row 2, nobody on row 3.
      await constrain('Budget', const [
        ConstraintCondition(
          'Responsable.Pôle <> "Développement"',
          ConstraintSeverity.warning,
        ),
      ]);
      final container = await open(tester);
      expect(markOf(tester, 'B1'), isNull);
      expect(markOf(tester, 'B2'), isNotNull);
      expect(markOf(tester, 'B3'), isNull);

      final hugo = (await book.rows(book.team))[1];
      await container
          .read(workbookServiceProvider)
          .setValue(
            hugo,
            await book.column('Pôle', book.team),
            const TextValue('Design'),
          );
      await tester.pumpAndSettle();

      expect(markOf(tester, 'B2'), isNull);
      expect(counter(tester), isNull);
    });

    testWidgets('une condition qui lit toute la colonne suit les autres '
        'lignes', (tester) async {
      await constrain('Budget', const [
        ConstraintCondition(
          'Budget <= Moyenne(Budget) × 1,2',
          ConstraintSeverity.warning,
        ),
      ]);
      await open(tester);
      // Average 883: 1 200 is over 1 060.
      expect(markOf(tester, 'B1'), isNotNull);
      expect(markOf(tester, 'B3'), isNull);

      await typeInCell(tester, 'B3', '1500');

      // Average 1 183: the limit is 1 420.
      expect(markOf(tester, 'B1'), isNull);
      expect(markOf(tester, 'B3'), isNotNull);
    });

    testWidgets('écrire la colonne citée n\'est pas refusé, même quand la '
        'condition en erreur d\'une autre colonne devient fausse', (
      tester,
    ) async {
      await constrain('Budget', const [
        ConstraintCondition(
          'Ou(Non(Validé); Budget <= 1000)',
          ConstraintSeverity.error,
          message: quote,
        ),
      ]);
      await open(tester);
      await typeInCell(tester, 'B2', '1100');
      expect(await book.cell(1, 'Budget'), const NumberValue(1100));
      expect(markOf(tester, 'B2'), isNull);

      await tester.tap(checkboxOf('E2'));
      await tester.pumpAndSettle();

      expect(await book.cell(1, 'Validé'), const BoolValue(true));
      expect(markOf(tester, 'B2'), 'Erreur : $quote');
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('saisies refusées', () {
    testWidgets('une saisie qui rend fausse une condition en erreur est '
        'refusée : le texte reste, la raison s\'affiche', (tester) async {
      await constrain('Budget', const [
        ConstraintCondition(
          'Budget >= 0',
          ConstraintSeverity.error,
          message: 'Un budget n\'est pas négatif.',
        ),
      ]);
      await open(tester);

      await typeInCell(tester, 'B1', '-5');

      expect(find.text('Un budget n\'est pas négatif.'), findsOneWidget);
      expect(fieldText(tester, cellField('B1')), '-5');
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));

      await tester.enterText(cellField('B1'), '5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Un budget n\'est pas négatif.'), findsNothing);
      expect(await book.cell(0, 'Budget'), const NumberValue(5));
    });

    testWidgets('une saisie est refusée d\'après une autre feuille', (
      tester,
    ) async {
      await constrain('Budget', const [
        ConstraintCondition(
          'Responsable.Pôle <> "Développement"',
          ConstraintSeverity.error,
          message: 'Le développement n\'a plus de budget.',
        ),
      ]);
      await open(tester);

      // Row 2 is Hugo's, in Développement.
      await typeInCell(tester, 'B2', '900');
      expect(
        find.text('Le développement n\'a plus de budget.'),
        findsOneWidget,
      );
      expect(await book.cell(1, 'Budget'), const NumberValue(850));

      await tester.tap(cell('A1'));
      await tester.pumpAndSettle();
      await typeInCell(tester, 'B1', '900');
      expect(await book.cell(0, 'Budget'), const NumberValue(900));
    });

    testWidgets('sans message, la raison cite la formule', (tester) async {
      await constrain('Échéance', const [
        ConstraintCondition(
          'Échéance >= Aujourdhui()',
          ConstraintSeverity.error,
        ),
      ]);
      await open(tester);

      await typeInCell(tester, 'F2', '01/12/2026');

      expect(
        find.text(
          'La colonne « Échéance » n\'accepte que des dates qui '
          'vérifient =Échéance >= Aujourdhui().',
        ),
        findsOneWidget,
      );
      expect(await book.cell(1, 'Échéance'), DateValue(2026, 12, 11));
    });

    testWidgets('un avertissement laisse passer la valeur, signalée', (
      tester,
    ) async {
      await constrain('Budget', const [
        ConstraintCondition('Budget >= 0', ConstraintSeverity.warning),
      ]);
      await open(tester);

      await typeInCell(tester, 'B1', '-5');

      expect(await book.cell(0, 'Budget'), const NumberValue(-5));
      expect(markOf(tester, 'B1'), isNotNull);
    });

    testWidgets('une case cochée refusée reste décochée, avec la raison', (
      tester,
    ) async {
      await constrain('Validé', const [
        ConstraintCondition(
          'Ou(Non(Validé); Avancement = 100)',
          ConstraintSeverity.error,
          message: 'Une tâche validée est terminée.',
        ),
      ]);
      await open(tester);

      await tester.tap(checkboxOf('E2'));
      await tester.pumpAndSettle();

      expect(find.text('Une tâche validée est terminée.'), findsOneWidget);
      expect(tester.widget<AppCheckbox>(checkboxOf('E2')).value, isFalse);
      expect(await book.cell(1, 'Validé'), isNull);
    });
  });
}
