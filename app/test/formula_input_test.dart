import 'package:excellium_app/features/editing/formula_entry.dart';
import 'package:excellium_app/shared/app_icons.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The help to write a formula or a calculation in the edit bar: the
/// suggestions while a name is typed, and the lists of every function and
/// every column next to the field.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  // As in the desktop application: a click outside a field takes its focus
  // away, except on what belongs to the field.
  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// In tenth position (letter J), selected, its formula field focused.
  Future<void> openFormulaColumn(
    WidgetTester tester, {
    String formula = '',
  }) async {
    final column = await book.store.columns.addColumn(
      book.tasks.id,
      name: 'Reste',
      type: ColumnType.formula,
    );
    if (formula.isNotEmpty) await book.service.setFormula(column, formula);
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await click(tester, cell('J1'));
  }

  /// The first calc cell under Budget, selected, its field focused.
  Future<void> openCalcCell(WidgetTester tester) async {
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Déplier les cases de calcul'));
    await tester.pumpAndSettle();
    await click(
      tester,
      find.bySemanticsLabel(RegExp('^Case de calcul 1, colonne Budget')),
    );
  }

  Future<void> type(WidgetTester tester, String text) async {
    tester.testTextInput.enterText(text);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  TextEditingController? focused(WidgetTester tester) {
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    )) {
      if (field.focusNode.hasFocus) return field.controller;
    }
    return null;
  }

  /// With `|` at the caret.
  String? focusedText(WidgetTester tester) {
    final field = focused(tester);
    if (field == null) return null;
    final caret = field.selection.baseOffset;
    return '${field.text.substring(0, caret)}|${field.text.substring(caret)}';
  }

  final suggestions = find.byKey(const Key('formula-suggestions'));
  Finder suggested(String text) =>
      find.descendant(of: suggestions, matching: find.text(text));

  group('suggestions pendant la saisie', () {
    testWidgets('un nom tapé fait proposer les fonctions, puis les colonnes, '
        'qui commencent par lui', (tester) async {
      await openFormulaColumn(tester);
      await type(tester, 'Budget + A');

      for (final text in [
        'FONCTIONS',
        'Arrondi',
        'Abs',
        'COLONNES',
        'Avancement',
      ]) {
        expect(suggested(text), findsOneWidget, reason: text);
      }
      expect(suggested('Budget'), findsNothing);
      expect(
        tester.getTopLeft(suggested('Abs')).dy,
        lessThan(tester.getTopLeft(suggested('Avancement')).dy),
      );
      // Every function shows its signature and its description, as in the
      // list of every function.
      expect(
        suggested(
          'Arrondit chaque valeur à l\'entier, ou au nombre de décimales '
          'donné en second.',
        ),
        findsOneWidget,
      );
      expect(
        suggested(
          '(valeur\u00a0:\u00a0Numérique; '
          '[décimales\u00a0:\u00a0Entier]) '
          '→\u00a0même\u00a0type\u00a0que\u00a0valeur',
        ),
        // Arrondi, Arrondi.Sup and Arrondi.Inf.
        findsNWidgets(3),
      );
      expect(
        suggested('Retire le signe de chaque valeur : -3 devient 3.'),
        findsOneWidget,
      );
    }, variant: desktop);

    testWidgets('une suggestion s\'affiche comme dans la liste des fonctions '
        'ou des colonnes', (tester) async {
      await openFormulaColumn(tester);
      final panel = find.byKey(const Key('popover-panel'));
      // Everything a tile shows.
      Object shownIn(Finder area, String name) {
        final entry = tester
            .widgetList<FormulaEntryTile>(
              find.descendant(
                of: area,
                matching: find.byType(FormulaEntryTile),
              ),
            )
            .map((tile) => tile.entry)
            .firstWhere((entry) => entry.name == name);
        return (
          entry.icon,
          entry.name,
          entry.parameters?.toPlainText(),
          entry.typeLabel,
          entry.description,
        );
      }

      await type(tester, 'A');
      final suggestedFunction = shownIn(suggestions, 'Arrondi');
      final suggestedColumn = shownIn(suggestions, 'Avancement');
      await type(tester, '');

      await click(tester, find.byTooltip('Toutes les fonctions'));
      expect(shownIn(panel, 'Arrondi'), suggestedFunction);
      await closePanel(tester);
      await click(tester, find.byTooltip('Toutes les colonnes'));
      expect(shownIn(panel, 'Avancement'), suggestedColumn);
    }, variant: desktop);

    testWidgets('après une référence et un point, les colonnes de la feuille '
        'liée', (tester) async {
      await openFormulaColumn(tester);
      await type(tester, 'Responsable.');

      expect(suggested('COLONNES'), findsOneWidget);
      expect(suggested('Nom'), findsOneWidget);
      expect(suggested('Pôle'), findsOneWidget);
      expect(suggested('Budget'), findsNothing);
      expect(suggested('FONCTIONS'), findsNothing);

      await type(tester, 'Responsable.p');
      await press(tester, LogicalKeyboardKey.tab);
      expect(focusedText(tester), 'Responsable.Pôle|');
      expect((await book.column('Reste')).formula, 'Responsable.Pôle');
      expect(
        find.descendant(of: cell('J2'), matching: find.text('Développement')),
        findsOneWidget,
      );
    }, variant: desktop);

    testWidgets('dans une case de calcul aussi, après le « = »', (
      tester,
    ) async {
      await openCalcCell(tester);
      await type(tester, '=Nombre(Responsable.n');

      expect(suggested('Nom'), findsOneWidget);
      expect(suggested('Pôle'), findsNothing);
      await press(tester, LogicalKeyboardKey.enter);
      expect(focusedText(tester), '=Nombre(Responsable.Nom|');
      expect((await book.column('Budget')).calcCells, {
        0: '=Nombre(Responsable.Nom',
      });
    }, variant: desktop);

    testWidgets('les flèches choisissent ; Tab ou Entrée accepte ; Échap '
        'ferme', (tester) async {
      await openCalcCell(tester);

      await type(tester, '=M');
      // Moyenne, Médiane, Min, Max.
      for (var step = 0; step < 3; step++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(
        suggested('Donne la plus grande valeur de la colonne, nombre ou date.'),
        findsOneWidget,
      );
      await press(tester, LogicalKeyboardKey.tab);
      expect(suggestions, findsNothing);
      expect(focusedText(tester), '=Max(|');
      expect((await book.column('Budget')).calcCells, {0: '=Max('});

      // Up from the first one goes to the last one: Étiquettes, Échéance.
      await type(tester, '=Max(É');
      expect(suggested('Étiquettes'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.enter);
      expect(focusedText(tester), '=Max(Échéance|');

      await type(tester, '=Max(Échéance) + so');
      expect(suggested('Somme'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(suggestions, findsNothing);
      expect(focusedText(tester), '=Max(Échéance) + so|');
    }, variant: desktop);

    testWidgets('un clic sur une suggestion l\'accepte, et la saisie continue '
        'dans le champ', (tester) async {
      await openCalcCell(tester);
      await type(tester, '=Nom');

      await click(tester, suggested('Nombre'));

      expect(focusedText(tester), '=Nombre(|');
      expect(tester.testTextInput.hasAnyClients, isTrue);
      await type(tester, '=Nombre(Statut)');
      expect((await book.column('Budget')).calcCells, {0: '=Nombre(Statut)'});
    }, variant: desktop);

    testWidgets('après « [ », seulement des colonnes, écrites entre crochets', (
      tester,
    ) async {
      await book.service.renameColumn(
        await book.column('Échéance'),
        'Date limite',
      );
      await openFormulaColumn(tester);

      await type(tester, 'Max([');
      expect(suggested('[Date limite]'), findsOneWidget);
      expect(suggested('Budget'), findsOneWidget);
      expect(suggested('FONCTIONS'), findsNothing);

      // A word of the name is enough.
      await type(tester, 'Max(lim');
      await press(tester, LogicalKeyboardKey.tab);
      expect(focusedText(tester), 'Max([Date limite]|');
    }, variant: desktop);

    testWidgets('rien n\'est proposé avant le « = » d\'une case de calcul', (
      tester,
    ) async {
      await openCalcCell(tester);
      await type(tester, 'Total B');
      expect(suggestions, findsNothing);
      await type(tester, '=B');
      expect(suggested('Budget'), findsOneWidget);
    }, variant: desktop);

    testWidgets('une colonne Formule ne se propose pas elle-même', (
      tester,
    ) async {
      await openFormulaColumn(tester);
      await type(tester, 'Re');
      expect(suggested('Responsable'), findsOneWidget);
      expect(suggested('Reste'), findsNothing);
    }, variant: desktop);

    testWidgets('une formule déjà écrite n\'ouvre pas le panneau', (
      tester,
    ) async {
      await openFormulaColumn(tester, formula: 'Budget');
      expect(focusedText(tester), 'Budget|');
      expect(suggestions, findsNothing);
    }, variant: desktop);

    testWidgets('le panneau se ferme quand le champ perd le focus', (
      tester,
    ) async {
      await openFormulaColumn(tester);
      await type(tester, 'Bu');
      expect(suggestions, findsOneWidget);

      await tester.tapAt(
        const Offset(1590, 990),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(focused(tester), isNull);
      expect(suggestions, findsNothing);
    }, variant: desktop);

    testWidgets('le panneau a la largeur du champ, juste en dessous', (
      tester,
    ) async {
      await openFormulaColumn(tester);
      await type(tester, 'Bu');

      final field = tester.getRect(
        find.descendant(
          of: find.byKey(const Key('formula-editor')),
          matching: find.byType(TextField),
        ),
      );
      final panel = tester.getRect(suggestions);
      expect(panel.left, field.left);
      expect(panel.width, field.width);
      expect(panel.top, field.bottom + 4);
    }, variant: desktop);
  });

  group('listes des fonctions et des colonnes', () {
    testWidgets('le bouton des fonctions les liste toutes, groupées', (
      tester,
    ) async {
      await openFormulaColumn(tester);
      await click(tester, find.byTooltip('Toutes les fonctions'));

      for (final text in [
        'RÉSUMER UNE COLONNE',
        'Somme',
        'Moyenne',
        'Min',
        'Max',
        'Nombre',
        'TRANSFORMER CHAQUE VALEUR',
        'Arrondi',
        'Abs',
        'Additionne les nombres de la colonne.',
      ]) {
        expect(inPanel(text), findsOneWidget, reason: text);
      }
      // The parameters of Nombre, Nombre.Vide and Nombre.Distinct, after their
      // name, then what they give, without a line break inside a parameter or
      // a type.
      expect(
        inPanel('(colonne\u00a0:\u00a0Tout\u00a0type;\u00a0…) →\u00a0Nombre'),
        findsNWidgets(3),
      );
      expect(
        tester.getTopLeft(inPanel('Nombre')).dy,
        lessThan(tester.getTopLeft(inPanel('TRANSFORMER CHAQUE VALEUR')).dy),
      );
    }, variant: desktop);

    testWidgets('la recherche des fonctions porte sur leur nom et leur '
        'description', (tester) async {
      await openFormulaColumn(tester);
      await click(tester, find.byTooltip('Toutes les fonctions'));

      await type(tester, 'nombre ou date');
      expect(inPanel('Min'), findsOneWidget);
      expect(inPanel('Max'), findsOneWidget);
      expect(inPanel('Somme'), findsNothing);
      expect(inPanel('TRANSFORMER CHAQUE VALEUR'), findsNothing);

      await type(tester, 'ARRON');
      expect(inPanel('Arrondi'), findsOneWidget);
      expect(inPanel('Min'), findsNothing);

      await type(tester, 'zzz');
      expect(
        inPanel('Aucune fonction ne correspond à « zzz ».'),
        findsOneWidget,
      );
    }, variant: desktop);

    testWidgets('Entrée écrit la fonction choisie au curseur, avec le « = » '
        'd\'une case de calcul vide, et rend le focus au champ', (
      tester,
    ) async {
      await openCalcCell(tester);
      await click(tester, find.byTooltip('Toutes les fonctions'));

      await press(tester, LogicalKeyboardKey.arrowDown);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('popover-panel')), findsNothing);
      expect(focusedText(tester), '=Moyenne(|');
      expect((await book.column('Budget')).calcCells, {0: '=Moyenne('});
      // The suggestions do not open for a name that was not typed.
      expect(suggestions, findsNothing);
    }, variant: desktop);

    testWidgets('un clic écrit la fonction au curseur, séparée du nom qui '
        'précède', (tester) async {
      await openFormulaColumn(tester, formula: 'Budget');
      await click(tester, find.byTooltip('Toutes les fonctions'));

      // Below the functions that summarize a column.
      await tester.ensureVisible(inPanel('Arrondi'));
      await tester.pumpAndSettle();
      await click(tester, inPanel('Arrondi'));

      expect(focusedText(tester), 'Budget Arrondi(|');
      expect((await book.column('Reste')).formula, 'Budget Arrondi(');
    }, variant: desktop);

    testWidgets('le bouton des colonnes liste les autres colonnes de la '
        'feuille, avec leur type', (tester) async {
      await openFormulaColumn(tester);
      await click(tester, find.byTooltip('Toutes les colonnes'));

      for (final name in [
        'Tâche',
        'Budget',
        'Statut',
        'Étiquettes',
        'Échéance',
        'Durée',
        'Avancement',
        'Responsable',
      ]) {
        // The Durée column also has the type Durée.
        expect(inPanel(name), findsWidgets, reason: name);
      }
      expect(inPanel('Reste'), findsNothing);
      expect(inPanel('Catégorie unique'), findsOneWidget);
      expect(
        tester.getTopLeft(inPanel('Tâche')).dy,
        lessThan(tester.getTopLeft(inPanel('Responsable')).dy),
      );
    }, variant: desktop);

    testWidgets('la recherche des colonnes porte aussi sur leur type ; un nom '
        'avec des espaces est écrit entre crochets', (tester) async {
      await book.service.renameColumn(
        await book.column('Échéance'),
        'Date de fin',
      );
      await openFormulaColumn(tester, formula: 'Max(');
      await click(tester, find.byTooltip('Toutes les colonnes'));

      await type(tester, 'date');
      expect(inPanel('[Date de fin]'), findsOneWidget);
      expect(inPanel('Budget'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(focusedText(tester), 'Max([Date de fin]|');

      await click(tester, find.byTooltip('Toutes les colonnes'));
      await type(tester, 'zzz');
      expect(
        inPanel('Aucune colonne ne correspond à « zzz ».'),
        findsOneWidget,
      );
    }, variant: desktop);

    testWidgets('dans une case de calcul vide, une colonne vient après un '
        '« = »', (tester) async {
      await openCalcCell(tester);
      await click(tester, find.byTooltip('Toutes les colonnes'));

      await click(tester, inPanel('Budget'));

      expect(focusedText(tester), '=Budget|');
      expect((await book.column('Budget')).calcCells, {0: '=Budget'});
    }, variant: desktop);

    testWidgets('la loupe du champ de recherche garde sa taille', (
      tester,
    ) async {
      await openFormulaColumn(tester);
      for (final (button, search) in [
        ('Toutes les fonctions', 'Rechercher une fonction'),
        ('Toutes les colonnes', 'Rechercher une colonne'),
      ]) {
        await click(tester, find.byTooltip(button));
        final magnifier = find.descendant(
          of: find.widgetWithText(TextField, search),
          matching: find.byType(AppIcon),
        );
        expect(tester.getSize(magnifier), const Size.square(14));
        await press(tester, LogicalKeyboardKey.escape);
      }
    }, variant: desktop);
  });
}
