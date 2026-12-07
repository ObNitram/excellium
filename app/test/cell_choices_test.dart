import 'package:excellium_app/shared/app_icons.dart';
import 'package:excellium_app/shared/popover.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The arrow of a category or reference cell opens, below the cell, the
/// categories of the column or the search of the rows to reference.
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

  Finder arrowOf(String reference) => find.descendant(
    of: cell(reference),
    matching: find.bySemanticsLabel('Ouvrir la liste'),
  );
  final panel = find.byKey(const Key('popover-panel'));

  Finder inCell(String reference, String text) =>
      find.descendant(of: cell(reference), matching: find.text(text));

  bool checkedInPanel(String label) => find
      .descendant(
        of: find.ancestor(of: inPanel(label), matching: find.byType(PanelItem)),
        matching: find.byWidgetPredicate(
          (widget) => widget is AppIcon && widget.icon == AppIcons.check,
        ),
      )
      .evaluate()
      .isNotEmpty;

  bool searchFieldHasFocus(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(of: panel, matching: find.byType(EditableText)),
      )
      .focusNode
      .hasFocus;

  Future<void> typeInSearch(WidgetTester tester, String text) async {
    tester.testTextInput.enterText(text);
    await tester.pumpAndSettle();
  }

  Future<void> pressEnter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  group('la flèche', () {
    testWidgets('ouvre un panneau sous la case, sur son bord gauche, et '
        'sélectionne la case', (tester) async {
      await open(tester);

      await click(tester, arrowOf('C2'));

      expect(panel, findsOne);
      final shown = tester.getRect(panel);
      final below = tester.getRect(cell('C2'));
      expect(shown.top - below.bottom, inInclusiveRange(0, 6));
      expect(shown.left, moreOrLessEquals(below.left, epsilon: 1));
      // The column is narrower than the list.
      expect(shown.width, greaterThanOrEqualTo(260));
      expect(editReference('Statut:2'), findsOne);
      // Typing goes to the search, without a click in its field.
      expect(searchFieldHasFocus(tester), isTrue);
    }, variant: desktop);

    testWidgets('le panneau d\'une colonne large est aussi large qu\'elle', (
      tester,
    ) async {
      await book.service.resizeColumn(await book.column('Statut'), 420);
      await open(tester);

      await click(tester, arrowOf('C2'));

      expect(
        tester.getRect(panel).width,
        greaterThanOrEqualTo(tester.getRect(cell('C2')).width),
      );
    }, variant: desktop);

    testWidgets('elle referme le panneau, comme Échap ou un clic ailleurs', (
      tester,
    ) async {
      await open(tester);

      await click(tester, arrowOf('C2'));
      await click(tester, arrowOf('C2'));
      expect(panel, findsNothing);

      await click(tester, arrowOf('C2'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(panel, findsNothing);

      await click(tester, arrowOf('C2'));
      await closePanel(tester);
      expect(panel, findsNothing);
    }, variant: desktop);
  });

  group('catégorie unique', () {
    testWidgets('la catégorie de la case est cochée ; en choisir une autre la '
        'remplace et referme le panneau', (tester) async {
      await open(tester);
      await click(tester, arrowOf('C2'));

      expect(checkedInPanel('À faire'), isTrue);
      expect(checkedInPanel('En cours'), isFalse);
      expect(checkedInPanel('Terminé'), isFalse);

      await click(tester, inPanel('Terminé'));

      expect(panel, findsNothing);
      expect(inCell('C2', 'Terminé'), findsOne);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
    }, variant: desktop);

    testWidgets('choisir la catégorie déjà choisie vide la case', (
      tester,
    ) async {
      await open(tester);
      await click(tester, arrowOf('C2'));

      await click(tester, inPanel('À faire'));

      expect(await book.cell(1, 'Statut'), isNull);
    }, variant: desktop);

    testWidgets('la case montre la catégorie choisie sans attendre que la base '
        'la renvoie', (tester) async {
      await open(tester, overrides: [rowsReadAgainLater(book.store)]);
      await click(tester, arrowOf('C2'));

      await tester.tap(inPanel('Terminé'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(inCell('C2', 'Terminé'), findsOne);

      // The rows sent back by the base.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
      expect(inCell('C2', 'Terminé'), findsOne);
    }, variant: desktop);
  });

  group('catégories multiples', () {
    testWidgets('chaque clic ajoute ou retire une catégorie, et le panneau '
        'reste ouvert', (tester) async {
      await open(tester);
      await click(tester, arrowOf('D1'));
      expect(checkedInPanel('Design'), isTrue);
      expect(checkedInPanel('Urgent'), isTrue);
      expect(checkedInPanel('Client'), isFalse);

      await click(tester, inPanel('Client'));
      expect(
        await book.cell(0, 'Étiquettes'),
        CategoryValue(['Design', 'Urgent', 'Client']),
      );
      expect(panel, findsOne);
      expect(checkedInPanel('Client'), isTrue);

      await click(tester, inPanel('Design'));
      expect(
        await book.cell(0, 'Étiquettes'),
        CategoryValue(['Urgent', 'Client']),
      );
      expect(panel, findsOne);
    }, variant: desktop);

    testWidgets('après un clic dans la liste, la saisie va toujours dans le '
        'champ de recherche', (tester) async {
      await open(tester);
      await click(tester, arrowOf('D2'));

      await click(tester, inPanel('Client'));

      expect(searchFieldHasFocus(tester), isTrue);
      await typeInSearch(tester, 'tech');
      expect(inPanel('Technique'), findsOne);
      expect(inPanel('Design'), findsNothing);
    }, variant: desktop);

    testWidgets('Entrée vide le champ pour la catégorie suivante', (
      tester,
    ) async {
      await open(tester);
      await click(tester, arrowOf('D2'));

      await typeInSearch(tester, 'urg');
      await pressEnter(tester);

      expect(
        await book.cell(1, 'Étiquettes'),
        CategoryValue(['Technique', 'Urgent']),
      );
      expect(panel, findsOne);
      final field = find.descendant(
        of: panel,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
      expect(inPanel('Design'), findsOne);
    }, variant: desktop);
  });

  group('rechercher ou ajouter', () {
    testWidgets('la recherche ignore les majuscules et les accents ; Entrée '
        'choisit la première catégorie trouvée', (tester) async {
      await open(tester);
      await click(tester, arrowOf('C1'));

      await typeInSearch(tester, 'TERMINE');
      expect(inPanel('Terminé'), findsOne);
      expect(inPanel('À faire'), findsNothing);
      expect(inPanel('En cours'), findsNothing);

      await pressEnter(tester);
      expect(await book.cell(0, 'Statut'), CategoryValue.single('Terminé'));
      expect(panel, findsNothing);
    }, variant: desktop);

    testWidgets('un nom nouveau est proposé à l\'ajout ; Entrée l\'ajoute à la '
        'colonne et à la case', (tester) async {
      await open(tester);
      await click(tester, arrowOf('C2'));

      await typeInSearch(tester, 'Bloqué');
      expect(inPanel('Ajouter « Bloqué »'), findsOne);

      await pressEnter(tester);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Bloqué'));
      expect((await book.column('Statut')).options, contains('Bloqué'));
      expect(inCell('C2', 'Bloqué'), findsOne);
    }, variant: desktop);

    testWidgets('« Ajouter » est aussi un choix de la liste', (tester) async {
      await open(tester);
      await click(tester, arrowOf('D2'));

      await typeInSearch(tester, 'Recette');
      await click(tester, inPanel('Ajouter « Recette »'));

      expect(
        await book.cell(1, 'Étiquettes'),
        CategoryValue(['Technique', 'Recette']),
      );
      expect((await book.column('Étiquettes')).options, contains('Recette'));
    }, variant: desktop);

    testWidgets('un nom que la colonne a déjà, autrement écrit, n\'est pas '
        'proposé à l\'ajout', (tester) async {
      await open(tester);
      await click(tester, arrowOf('C2'));

      await typeInSearch(tester, 'en COURS');

      expect(inPanel('En cours'), findsOne);
      expect(
        find.descendant(of: panel, matching: find.textContaining('Ajouter')),
        findsNothing,
      );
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
          of: panel,
          matching: find.textContaining('Aucune catégorie dans cette colonne'),
        ),
        findsOne,
      );
    }, variant: desktop);
  });

  group('référence', () {
    testWidgets('la flèche ouvre la recherche dans la feuille liée ; choisir '
        'une ligne la référence et referme le panneau', (tester) async {
      await open(tester);
      await click(tester, arrowOf('I3'));

      expect(inPanel('Camille Martin'), findsOne);
      expect(inPanel('Hugo Petit'), findsOne);
      expect(searchFieldHasFocus(tester), isTrue);
      await typeInSearch(tester, 'inès');
      expect(inPanel('Camille Martin'), findsNothing);

      await click(tester, inPanel('Inès Moreau'));

      final people = await book.rows(book.team);
      expect(await book.cell(2, 'Responsable'), ReferenceValue([people[2].id]));
      expect(panel, findsNothing);
      expect(inCell('I3', 'Inès Moreau'), findsOne);
    }, variant: desktop);

    testWidgets('la ligne référencée est cochée', (tester) async {
      await open(tester);
      await click(tester, arrowOf('I2'));

      expect(checkedInPanel('Hugo Petit'), isTrue);
      expect(checkedInPanel('Camille Martin'), isFalse);
    }, variant: desktop);

    testWidgets('sans feuille liée, le panneau le signale', (tester) async {
      final added = await book.service.addColumn(book.tasks.id);
      await book.service.changeColumnType(added, ColumnType.reference);
      await open(tester);

      await click(tester, arrowOf('${added.letter}1'));

      expect(
        find.descendant(
          of: panel,
          matching: find.textContaining('Aucune feuille liée'),
        ),
        findsOne,
      );
    }, variant: desktop);
  });

  testWidgets('les autres types de colonne n\'ont pas de flèche', (
    tester,
  ) async {
    await open(tester);

    for (final reference in ['A1', 'B1', 'E1', 'F1', 'G1', 'H1']) {
      expect(arrowOf(reference), findsNothing, reason: reference);
    }
    for (final reference in ['C1', 'D1', 'I1']) {
      expect(arrowOf(reference), findsOne, reason: reference);
    }
  });
}
