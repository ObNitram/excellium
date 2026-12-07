import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The cursor is a hand on everything that is clicked like a button, an arrow
/// on a disabled button and on the cells.
///
/// In Linux mode: on desktop, Flutter keeps the arrow on buttons if it is not
/// asked anything. In a browser, it already uses the hand.
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  const hand = SystemMouseCursors.click;
  const arrow = SystemMouseCursors.basic;

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {String? select}) async {
    container = await pumpApp(tester, book.store);
    await click(tester, find.text('Tâches'));
    if (select != null) await click(tester, cell(select));
  }

  /// Whether the calc pane is initially folded or not.
  Future<void> showCalcs(WidgetTester tester) async {
    container.read(calcPaneProvider.notifier).show();
    await tester.pumpAndSettle();
  }

  Future<void> expectCursor(
    WidgetTester tester,
    Finder target,
    MouseCursor expected,
  ) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(target.first));
    await tester.pump();
    expect(
      // Device 1 is the mouse.
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      expected,
      reason: '$target',
    );
    await mouse.removePointer();
    await tester.pump();
  }

  testWidgets('barres, menus, onglets et en-têtes', (tester) async {
    await open(tester, select: 'B1');
    for (final target in [
      find.text('Fichier'),
      find.text('Équipe'),
      find.byTooltip('Options de la feuille Tâches'),
      find.byTooltip('Ajouter une feuille'),
      find.byTooltip('Gras'),
      find.byTooltip('Zoom'),
      find.byTooltip('Police'),
      find.byTooltip('Couleur du texte'),
      find.byTooltip('Augmenter de 1'),
      find.byTooltip('Renommer la colonne'),
      find.byTooltip('Changer le type de la colonne'),
      find.text('Affichage : Grille'),
      find.text('Statut'),
      find.byTooltip('Options de la colonne Budget'),
      find.byTooltip('Clic droit : options de la ligne 2'),
      find.byTooltip('Ajouter une ligne'),
      find.byTooltip('Ajouter une colonne'),
      find.text('Calculs'),
    ]) {
      await expectCursor(tester, target, hand);
    }
  }, variant: linux);

  testWidgets('entrées des menus et des listes', (tester) async {
    await open(tester, select: 'A1');
    await click(tester, find.byTooltip('Police'));
    await expectCursor(tester, inPanel('JetBrains Mono'), hand);
    await click(tester, find.byTooltip('Police'));

    await click(tester, find.text('Fichier'));
    await expectCursor(tester, inPanel('Nouvelle feuille'), hand);
    await click(tester, find.text('Fichier'));

    await click(tester, find.text('Colonnes'));
    await expectCursor(tester, inPanel('Budget'), hand);
    await expectCursor(tester, inPanel('Tout afficher'), hand);
    await click(tester, find.text('Colonnes'));

    await click(tester, find.byTooltip('Options de la colonne Tâche'));
    await expectCursor(tester, inPanel('Masquer la colonne'), hand);
    await expectCursor(tester, inPanel('Croissant'), hand);
  }, variant: linux);

  testWidgets('éditeurs : catégories, choix, dates, fonctions, recherche', (
    tester,
  ) async {
    Future<String> at(String name) async =>
        '${(await book.column(name)).letter}1';

    await open(tester, select: await at('Statut'));
    await expectCursor(
      tester,
      find.byKey(const Key('category-En cours')),
      hand,
    );

    await click(tester, cell(await at('Avancement')));
    await expectCursor(tester, find.text('Barre de progression'), hand);

    await click(tester, cell(await at('Échéance')));
    await expectCursor(tester, find.text('Aujourd\'hui'), hand);
    await expectCursor(tester, find.byTooltip('Choisir une date'), hand);

    await click(tester, cell(await at('Responsable')));
    await expectCursor(tester, find.byTooltip('Paramétrer la recherche'), hand);
    await expectCursor(tester, find.text('Paramétrer la relation'), hand);
    // This area mimics a field: it keeps the text cursor.
    await expectCursor(
      tester,
      find.text('Rechercher dans Équipe'),
      SystemMouseCursors.text,
    );
  }, variant: linux);

  testWidgets('aides à la saisie des formules : boutons, listes et '
      'suggestions', (tester) async {
    await book.store.columns.addColumn(
      book.tasks.id,
      name: 'Reste',
      type: ColumnType.formula,
    );
    await open(tester, select: 'J1');
    await expectCursor(tester, find.byTooltip('Toutes les fonctions'), hand);
    await expectCursor(tester, find.byTooltip('Toutes les colonnes'), hand);

    tester.testTextInput.enterText('A');
    await tester.pumpAndSettle();
    await expectCursor(
      tester,
      find.descendant(
        of: find.byKey(const Key('formula-suggestions')),
        matching: find.text('Abs'),
      ),
      hand,
    );

    await click(tester, find.byTooltip('Toutes les fonctions'));
    await expectCursor(tester, inPanel('Somme'), hand);
    await closePanel(tester);

    await click(tester, find.byTooltip('Toutes les colonnes'));
    await expectCursor(tester, inPanel('Budget'), hand);
  }, variant: linux);

  testWidgets('boîtes de dialogue et calendrier déroulant', (tester) async {
    await open(tester, select: 'A1');
    await click(tester, find.byTooltip('Options de la feuille Tâches'));
    await click(tester, inPanel('Supprimer la feuille'));
    await expectCursor(
      tester,
      find.widgetWithText(FilledButton, 'Supprimer'),
      hand,
    );
    await expectCursor(
      tester,
      find.widgetWithText(TextButton, 'Annuler'),
      hand,
    );
    await click(tester, find.widgetWithText(TextButton, 'Annuler'));

    await click(tester, cell('${(await book.column('Échéance')).letter}1'));
    await click(tester, find.byTooltip('Choisir une date'));
    for (final target in [
      find.bySemanticsLabel('mercredi 16 décembre 2026'),
      find.byTooltip('Mois suivant'),
      find.text('Décembre 2026'),
      find.text('Effacer'),
    ]) {
      await expectCursor(tester, target, hand);
    }
    await click(tester, find.text('Décembre 2026'));
    await expectCursor(tester, find.text('déc.'), hand);
    await expectCursor(tester, find.text('2027'), hand);
  }, variant: linux);

  testWidgets('un bouton Material que l\'application n\'utilise pas encore', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: IconButton(onPressed: () {}, icon: const Text('x')),
        ),
      ),
    );
    await expectCursor(tester, find.byType(IconButton), hand);
  }, variant: linux);

  testWidgets('kanban et calendrier', (tester) async {
    await open(tester);
    await click(tester, find.text('Affichage : Grille'));
    await click(tester, inPanel('Kanban'));
    await expectCursor(tester, find.text('Maquette'), hand);
  }, variant: linux);

  testWidgets('un bouton désactivé garde la flèche', (tester) async {
    await open(tester);
    expect(
      tester
          .widget<IconBtn>(
            find.ancestor(
              of: find.byTooltip('Annuler (Ctrl+Z)'),
              matching: find.byType(IconBtn),
            ),
          )
          .onPressed,
      isNull,
    );
    await expectCursor(tester, find.byTooltip('Annuler (Ctrl+Z)'), arrow);
  }, variant: linux);

  testWidgets('une cellule garde la flèche, ou le curseur de texte en saisie', (
    tester,
  ) async {
    await open(tester, select: 'A1');
    await expectCursor(tester, cell('A3'), arrow);
    await expectCursor(
      tester,
      cell('${(await book.column('Budget')).letter}2'),
      arrow,
    );
    await expectCursor(tester, cellField('A1'), SystemMouseCursors.text);

    await showCalcs(tester);
    await expectCursor(
      tester,
      find.bySemanticsLabel(RegExp(r'^Case de calcul 1, colonne Budget')),
      arrow,
    );
  }, variant: linux);

  testWidgets('les cases à cocher gardent la main, les poignées leur flèche '
      'double', (tester) async {
    await open(tester);
    await expectCursor(tester, find.byType(AppCheckbox), hand);
    await expectCursor(
      tester,
      find.bySemanticsLabel(RegExp('Régler la largeur de la colonne Budget')),
      SystemMouseCursors.resizeColumn,
    );
    await expectCursor(
      tester,
      find.bySemanticsLabel(RegExp('Régler la hauteur de la ligne 2')),
      SystemMouseCursors.resizeRow,
    );
  }, variant: linux);

  testWidgets('un booléen affiché en texte, qu\'un clic change, a la main', (
    tester,
  ) async {
    final column = await book.column('Validé');
    await book.service.styleColumn(
      column,
      const CellStyle(boolDisplay: BoolDisplay.text),
    );
    await open(tester);
    await expectCursor(tester, find.text('Vrai'), hand);
  }, variant: linux);
}
