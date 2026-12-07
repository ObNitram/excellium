import 'package:excellium_app/shared/app_icons.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The selected category or reference cell is a search field: the first
/// character typed opens, below the cell, the categories or the rows of the
/// linked sheet that match it. The arrow of the cell opens them all.
///
/// "Statut" (C) has À faire, En cours, Terminé: Maquette is in progress, Import
/// CSV to do, Atelier client done. "Étiquettes" (D) has Design, Urgent,
/// Technique, Client: Maquette has Design and Urgent, Import CSV Technique.
/// "Responsable" (I) links to "Équipe": Camille Martin, Hugo Petit, Inès
/// Moreau; Atelier client has nobody.
///
/// In Linux mode and with the mouse, where a click outside a field takes its
/// focus away.
void main() {
  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> open(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    await pumpApp(tester, book.store, overrides: overrides);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    tester.testTextInput.enterText(text);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> pressEnter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  final choices = find.byKey(const Key('cell-choices'));

  Finder inChoices(String text) =>
      find.descendant(of: choices, matching: find.text(text));

  bool shownInChoices(Element element) {
    var inside = false;
    element.visitAncestorElements((ancestor) {
      inside = ancestor.widget.key == const Key('cell-choices');
      return !inside;
    });
    return inside;
  }

  bool showsText(Widget widget, String text) => switch (widget) {
    Text(:final data) => data == text,
    EditableText(:final controller) => controller.text == text,
    _ => false,
  };

  /// The list, though drawn above the grid, is in the tree of its cell.
  Finder inCell(String reference, String text) => find.descendant(
    of: cell(reference),
    matching: find.byElementPredicate(
      (element) => showsText(element.widget, text) && !shownInChoices(element),
    ),
  );

  Finder arrowOf(String reference) => find.descendant(
    of: cell(reference),
    matching: find.bySemanticsLabel('Ouvrir la liste'),
  );

  EditableText searchFieldOf(WidgetTester tester, String reference) =>
      tester.widget<EditableText>(
        find.descendant(
          of: cell(reference),
          matching: find.byType(EditableText),
        ),
      );

  bool checkedInChoices(String label) => find
      .descendant(
        of: find
            .ancestor(of: inChoices(label), matching: find.byType(Row))
            .first,
        matching: find.byWidgetPredicate(
          (widget) => widget is AppIcon && widget.icon == AppIcons.check,
        ),
      )
      .evaluate()
      .isNotEmpty;

  List<String> shownChoices(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(of: choices, matching: find.byType(Text)),
    ))
      text.data!,
  ];

  group('la case sert de champ de recherche', () {
    testWidgets('un clic sur la case lui donne la saisie, sans ouvrir la '
        'liste ni cacher ses pastilles', (tester) async {
      await open(tester);

      await click(tester, cell('C2'));

      expect(searchFieldOf(tester, 'C2').focusNode.hasFocus, isTrue);
      expect(choices, findsNothing);
      expect(inCell('C2', 'À faire'), findsOne);
    }, variant: desktop);

    testWidgets('le premier caractère ouvre sous la case la liste de ce qui '
        'lui correspond', (tester) async {
      await open(tester);
      await click(tester, cell('C2'));

      await type(tester, 't');

      expect(choices, findsOne);
      final list = tester.getRect(choices);
      final below = tester.getRect(cell('C2'));
      expect(list.top - below.bottom, inInclusiveRange(0, 6));
      expect(list.left, moreOrLessEquals(below.left, epsilon: 1));
      expect(shownChoices(tester), ['Terminé', 'Ajouter « t »']);
      // The cell shows what is typed, instead of its pills.
      expect(inCell('C2', 't'), findsOne);
      expect(inCell('C2', 'À faire'), findsNothing);
    }, variant: desktop);

    testWidgets('la recherche ignore les majuscules et les accents', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('C1'));

      await type(tester, 'TERMINE');

      expect(shownChoices(tester), ['Terminé']);
    }, variant: desktop);

    testWidgets('effacer ce qui est tapé laisse la liste ouverte, entière', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('C2'));
      await type(tester, 'ter');

      await type(tester, '');

      expect(shownChoices(tester), ['À faire', 'En cours', 'Terminé']);
      expect(inCell('C2', 'À faire'), findsOne);
    }, variant: desktop);

    testWidgets('Échap referme la liste et rend à la case sa valeur', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('C2'));
      await type(tester, 'ter');

      await press(tester, LogicalKeyboardKey.escape);

      expect(choices, findsNothing);
      expect(inCell('C2', 'À faire'), findsOne);
      expect(searchFieldOf(tester, 'C2').controller.text, isEmpty);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
    }, variant: desktop);

    testWidgets('cliquer une autre case referme la liste sans rien changer', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('C2'));
      await type(tester, 'ter');

      await click(tester, cell('A1'));

      expect(choices, findsNothing);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
    }, variant: desktop);

    testWidgets('Ctrl+Z annule la dernière modification du classeur tant que '
        'rien n\'est tapé', (tester) async {
      await open(tester);
      await click(tester, cell('C2'));
      await type(tester, 'ter');
      await pressEnter(tester);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
    }, variant: desktop);
  });

  group('choisir une catégorie', () {
    testWidgets('Entrée choisit la première proposition ; les flèches en '
        'désignent une autre', (tester) async {
      await open(tester);
      await click(tester, cell('C1'));
      await type(tester, 'e');
      expect(shownChoices(tester), [
        'À faire',
        'En cours',
        'Terminé',
        'Ajouter « e »',
      ]);

      // From the first one, up goes to the last one, then back.
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await pressEnter(tester);

      expect(await book.cell(0, 'Statut'), CategoryValue.single('Terminé'));
    }, variant: desktop);

    testWidgets('un clic sur une proposition la choisit, et la liste se '
        'referme', (tester) async {
      await open(tester);
      await click(tester, cell('C2'));
      await type(tester, 'ter');

      await click(tester, inChoices('Terminé'));

      expect(choices, findsNothing);
      expect(inCell('C2', 'Terminé'), findsOne);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
    }, variant: desktop);

    testWidgets('la catégorie de la case est cochée ; la choisir la retire', (
      tester,
    ) async {
      await open(tester);
      await click(tester, arrowOf('C2'));
      expect(checkedInChoices('À faire'), isTrue);
      expect(checkedInChoices('En cours'), isFalse);

      await click(tester, inChoices('À faire'));

      expect(await book.cell(1, 'Statut'), isNull);
    }, variant: desktop);

    testWidgets('un nom nouveau est proposé à l\'ajout ; Entrée l\'ajoute à la '
        'colonne et à la case', (tester) async {
      await open(tester);
      await click(tester, cell('C2'));

      await type(tester, 'Bloqué');
      expect(shownChoices(tester), ['Ajouter « Bloqué »']);
      await pressEnter(tester);

      expect(await book.cell(1, 'Statut'), CategoryValue.single('Bloqué'));
      expect((await book.column('Statut')).options, contains('Bloqué'));
      expect(inCell('C2', 'Bloqué'), findsOne);
    }, variant: desktop);

    testWidgets('un nom que la colonne a déjà, autrement écrit, n\'est pas '
        'proposé à l\'ajout', (tester) async {
      await open(tester);
      await click(tester, cell('C2'));

      await type(tester, 'en COURS');

      expect(shownChoices(tester), ['En cours']);
    }, variant: desktop);

    testWidgets('en catégories multiples, la liste reste ouverte et la case '
        'attend la catégorie suivante', (tester) async {
      await open(tester);
      await click(tester, cell('D2'));

      await type(tester, 'cli');
      await click(tester, inChoices('Client'));
      expect(
        await book.cell(1, 'Étiquettes'),
        CategoryValue(['Technique', 'Client']),
      );
      expect(choices, findsOne);
      final field = searchFieldOf(tester, 'D2');
      expect(field.focusNode.hasFocus, isTrue);
      expect(field.controller.text, isEmpty);

      await type(tester, 'des');
      await pressEnter(tester);
      expect(
        await book.cell(1, 'Étiquettes'),
        CategoryValue(['Technique', 'Client', 'Design']),
      );
      expect(checkedInChoices('Design'), isTrue);
    }, variant: desktop);

    testWidgets('la case montre la catégorie choisie sans attendre que la base '
        'la renvoie', (tester) async {
      await open(tester, overrides: [rowsReadAgainLater(book.store)]);
      await click(tester, cell('C2'));
      await type(tester, 'ter');

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(inCell('C2', 'Terminé'), findsOne);

      // The rows sent back by the base.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(inCell('C2', 'Terminé'), findsOne);
    }, variant: desktop);

    testWidgets('une colonne sans catégorie invite à en taper une', (
      tester,
    ) async {
      final added = await book.service.addColumn(book.tasks.id);
      await book.service.changeColumnType(added, ColumnType.singleCategory);
      await open(tester);

      await click(tester, arrowOf('${added.letter}1'));

      expect(
        find.descendant(
          of: choices,
          matching: find.textContaining('Aucune catégorie dans cette colonne'),
        ),
        findsOne,
      );
    }, variant: desktop);
  });

  group('la flèche', () {
    testWidgets('sélectionne la case et ouvre toute la liste dessous', (
      tester,
    ) async {
      await open(tester);

      await click(tester, arrowOf('C2'));

      expect(editReference('Statut:2'), findsOne);
      expect(shownChoices(tester), ['À faire', 'En cours', 'Terminé']);
      expect(searchFieldOf(tester, 'C2').focusNode.hasFocus, isTrue);
      expect(inCell('C2', 'À faire'), findsOne);
    }, variant: desktop);

    testWidgets('sur la case sélectionnée, elle ouvre puis referme la liste', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('C2'));

      await click(tester, arrowOf('C2'));
      expect(choices, findsOne);
      await click(tester, arrowOf('C2'));
      expect(choices, findsNothing);
    }, variant: desktop);

    testWidgets('la liste est au moins aussi large que la case', (
      tester,
    ) async {
      await book.service.resizeColumn(await book.column('Statut'), 420);
      await open(tester);

      await click(tester, arrowOf('C2'));

      expect(
        tester.getRect(choices).width,
        greaterThanOrEqualTo(tester.getRect(cell('C2')).width),
      );
    }, variant: desktop);

    testWidgets('les autres types de colonne n\'en ont pas', (tester) async {
      await open(tester);

      for (final reference in ['A1', 'B1', 'E1', 'F1', 'G1', 'H1']) {
        expect(arrowOf(reference), findsNothing, reason: reference);
      }
      for (final reference in ['C1', 'D1', 'I1']) {
        expect(arrowOf(reference), findsOne, reason: reference);
      }
    });
  });

  group('référence', () {
    testWidgets('taper cherche dans la feuille liée ; choisir une ligne la '
        'référence et referme la liste', (tester) async {
      await open(tester);
      await click(tester, cell('I3'));

      await type(tester, 'inès');
      expect(shownChoices(tester), ['Inès Moreau']);
      await click(tester, inChoices('Inès Moreau'));

      final people = await book.rows(book.team);
      expect(await book.cell(2, 'Responsable'), ReferenceValue([people[2].id]));
      expect(choices, findsNothing);
      expect(inCell('I3', 'Inès Moreau'), findsOne);
    }, variant: desktop);

    testWidgets('la ligne référencée est cochée', (tester) async {
      await open(tester);

      await click(tester, arrowOf('I2'));

      expect(checkedInChoices('Hugo Petit'), isTrue);
      expect(checkedInChoices('Camille Martin'), isFalse);
    }, variant: desktop);

    testWidgets('en n–n, la liste reste ouverte pour la ligne suivante', (
      tester,
    ) async {
      final column = await book.column('Responsable');
      await book.service.configureReference(
        column,
        column.reference!.copyWith(cardinality: Cardinality.many),
      );
      await open(tester);
      await click(tester, cell('I1'));

      await type(tester, 'hugo');
      await pressEnter(tester);

      final people = await book.rows(book.team);
      expect(
        await book.cell(0, 'Responsable'),
        ReferenceValue([people[0].id, people[1].id]),
      );
      expect(choices, findsOne);
    }, variant: desktop);

    testWidgets('sans résultat, la liste le dit', (tester) async {
      await open(tester);
      await click(tester, cell('I3'));

      await type(tester, 'zzz');

      expect(shownChoices(tester), ['Aucun résultat pour « zzz ».']);
    }, variant: desktop);

    testWidgets('sans feuille liée, la liste le signale', (tester) async {
      final added = await book.service.addColumn(book.tasks.id);
      await book.service.changeColumnType(added, ColumnType.reference);
      await open(tester);

      await click(tester, arrowOf('${added.letter}1'));

      expect(
        find.descendant(
          of: choices,
          matching: find.textContaining('Aucune feuille liée'),
        ),
        findsOne,
      );
    }, variant: desktop);
  });
}
