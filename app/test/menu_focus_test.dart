import 'package:excellium_app/features/columns/column_header.dart';
import 'package:excellium_app/features/editing/edit_bar.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Ouvrir puis fermer un menu rend le curseur au champ qui l'avait, là où il
/// était, et les boutons de la barre de style le lui laissent : on peut
/// continuer à taper sans recliquer.
///
/// Les tests tournent en mode Linux, à la souris : sur ordinateur, un champ
/// rend le focus dès qu'on clique ailleurs, et sélectionne tout son texte
/// quand il le reprend. Ce n'est pas le cas sur Android, le mode par défaut.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  final linux = TargetPlatformVariant.only(TargetPlatform.linux);

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {String? select}) async {
    await pumpApp(tester, book.store);
    await click(tester, find.text('Tâches'));
    if (select != null) await click(tester, cell(select));
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  EditableText editable(WidgetTester tester, Finder field) =>
      tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );

  /// Vérifie que [field] a le focus, avec ce texte et le curseur à [offset].
  void expectCaret(WidgetTester tester, Finder field, String text, int offset) {
    final found = editable(tester, field);
    expect(found.focusNode.hasFocus, isTrue, reason: 'le champ a le focus');
    expect(found.controller.text, text);
    expect(found.controller.selection, TextSelection.collapsed(offset: offset));
  }

  /// Tape [text] dans le champ qui a le focus, le curseur à [offset].
  Future<void> typeAt(WidgetTester tester, String text, int offset) async {
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: offset),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('cellule', () {
    for (final (name, menu) in [
      ('menu Fichier', find.text('Fichier')),
      ('zoom', find.byTooltip('Zoom')),
      ('police', find.byTooltip('Police')),
      ('couleur', find.byTooltip('Couleur du texte')),
      ('menu de colonne', find.byTooltip('Options de la colonne Budget')),
      ('menu de ligne', find.byTooltip('Options de la ligne 2')),
      ('menu d\'onglet', find.byTooltip('Options de la feuille Tâches')),
      ('menu d\'affichage', find.text('Affichage : Grille')),
    ]) {
      testWidgets('$name : fermé par Échap, la saisie reprend où elle en '
          'était', (tester) async {
        await open(tester, select: 'A1');
        await typeAt(tester, 'Maquettes', 4);

        await click(tester, menu);
        expect(editable(tester, cellField('A1')).focusNode.hasFocus, isFalse);
        await press(tester, LogicalKeyboardKey.escape);

        expectCaret(tester, cellField('A1'), 'Maquettes', 4);
      }, variant: linux);
    }

    testWidgets('fermé par un second clic sur son bouton', (tester) async {
      await open(tester, select: 'A1');
      await typeAt(tester, 'Maquettes', 4);
      await click(tester, find.byTooltip('Zoom'));
      await click(tester, find.byTooltip('Zoom'));

      expectCaret(tester, cellField('A1'), 'Maquettes', 4);
    }, variant: linux);

    testWidgets('fermé par un clic dans le vide', (tester) async {
      await open(tester, select: 'A1');
      await typeAt(tester, 'Maquettes', 4);
      await click(tester, find.byTooltip('Zoom'));
      await tester.tapAt(
        const Offset(1590, 600),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expectCaret(tester, cellField('A1'), 'Maquettes', 4);
    }, variant: linux);

    testWidgets('après un choix dans le menu', (tester) async {
      await open(tester, select: 'A1');
      await typeAt(tester, 'Maquettes', 4);
      await click(tester, find.byTooltip('Police'));
      await click(tester, inPanel('JetBrains Mono'));

      final column = await book.column('Tâche');
      final row = (await book.rows()).first;
      expect(resolveStyle(column, row).font, CellFont.mono);
      expectCaret(tester, cellField('A1'), 'Maquettes', 4);
    }, variant: linux);

    testWidgets('d\'un menu à l\'autre', (tester) async {
      await open(tester, select: 'A1');
      await typeAt(tester, 'Maquettes', 4);
      await click(tester, find.byTooltip('Zoom'));
      await click(tester, find.byTooltip('Police'));
      await press(tester, LogicalKeyboardKey.escape);

      expectCaret(tester, cellField('A1'), 'Maquettes', 4);
    }, variant: linux);

    testWidgets('cliquer une autre cellule, menu ouvert, lui donne la saisie', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await typeAt(tester, 'Maquettes', 4);
      await click(tester, find.byTooltip('Zoom'));
      // Une cellule que le panneau ne recouvre pas.
      await click(tester, cell('F3'));

      // La saisie en cours est validée, comme sans menu.
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquettes'));
      final found = editable(tester, cellField('F3'));
      expect(found.focusNode.hasFocus, isTrue);
      // Le texte de la nouvelle cellule est sélectionné : taper le remplace.
      expect(found.controller.selection.start, 0);
      expect(found.controller.selection.end, found.controller.text.length);
    }, variant: linux);

    testWidgets('la recherche d\'un menu garde le focus tant qu\'il est '
        'ouvert', (tester) async {
      await open(tester, select: 'A1');
      await click(tester, find.byTooltip('Options de la colonne Tâche'));
      final search = find.descendant(
        of: find.byKey(const Key('popover-panel')),
        matching: find.byType(TextField),
      );
      await click(tester, search.first);
      expect(editable(tester, search.first).focusNode.hasFocus, isTrue);

      await press(tester, LogicalKeyboardKey.escape);
      expect(editable(tester, cellField('A1')).focusNode.hasFocus, isTrue);
    }, variant: linux);
  });

  group('boutons de la barre de style', () {
    for (final name in [
      'Gras',
      'Italique',
      'Souligné',
      'Centrer',
      'Retour à la ligne automatique',
    ]) {
      testWidgets('« $name » laisse la saisie où elle en est', (tester) async {
        await open(tester, select: 'A1');
        await typeAt(tester, 'Maquettes', 4);
        await click(tester, find.byTooltip(name));

        final row = (await book.rows()).first;
        expect(row.styles, isNotEmpty, reason: 'le style est appliqué');
        expectCaret(tester, cellField('A1'), 'Maquettes', 4);
      }, variant: linux);
    }

    testWidgets('« Ajouter des décimales » aussi', (tester) async {
      await open(tester, select: 'B1');
      await typeAt(tester, '1300', 2);
      await click(tester, find.byTooltip('Ajouter des décimales'));

      expectCaret(tester, cellField('B1'), '1300', 2);
    }, variant: linux);

    testWidgets('le choix d\'affichage d\'un pourcentage aussi', (
      tester,
    ) async {
      final letter = (await book.column('Avancement')).letter;
      await open(tester, select: '${letter}1');
      await typeAt(tester, '42', 1);
      await click(tester, find.text('Barre de progression'));

      expectCaret(tester, cellField('${letter}1'), '42', 1);
    }, variant: linux);

    testWidgets('dans la barre d\'édition, la saisie reste aussi', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await click(tester, barField());
      await typeAt(tester, 'Maquettes', 4);
      await click(tester, find.byTooltip('Gras'));

      expectCaret(tester, barField(), 'Maquettes', 4);
    }, variant: linux);

    testWidgets('pendant un renommage, ils enregistrent le nom', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await click(tester, find.byTooltip('Options de la colonne Budget'));
      await click(tester, inPanel('Renommer'));
      await tester.enterText(find.byType(NameField), 'Coût');
      await click(tester, find.byTooltip('Gras'));

      expect(find.byType(NameField), findsNothing);
      expect((await book.column('Coût')).name, 'Coût');
      // Le style va à la cellule sélectionnée, qui reprend la saisie.
      expect((await book.rows()).first.styles, isNotEmpty);
      expect(editable(tester, cellField('A1')).focusNode.hasFocus, isTrue);
    }, variant: linux);
  });

  group('barre d\'édition', () {
    testWidgets('le champ de la barre reprend la saisie', (tester) async {
      await open(tester, select: 'A1');
      await click(tester, barField());
      await typeAt(tester, 'Maquettes', 4);
      await click(tester, find.byTooltip('Zoom'));
      await press(tester, LogicalKeyboardKey.escape);

      expectCaret(tester, barField(), 'Maquettes', 4);
    }, variant: linux);

    testWidgets('le champ « Nouvelle catégorie » aussi', (tester) async {
      final letter = (await book.column('Statut')).letter;
      await open(tester, select: '${letter}1');
      await typeAt(tester, 'Bloqué', 3);
      await click(tester, find.byTooltip('Zoom'));
      await press(tester, LogicalKeyboardKey.escape);

      expectCaret(
        tester,
        find.descendant(
          of: find.byType(EditBar),
          matching: find.byType(TextField),
        ),
        'Bloqué',
        3,
      );
    }, variant: linux);

    testWidgets('une formule n\'est pas sélectionnée en entier : une touche '
        'ne l\'effacerait pas', (tester) async {
      final column = await book.store.columns.addColumn(
        book.tasks.id,
        name: 'Reste',
        type: ColumnType.formula,
      );
      await book.store.columns.updateColumn(
        column.copyWith(formula: 'Budget × 2'),
      );
      await open(tester);
      await click(tester, find.text('Reste'));
      final field = find.descendant(
        of: find.byType(EditBar),
        matching: find.byType(TextField),
      );
      await click(tester, field);
      await typeAt(tester, 'Budget × 3', 6);
      await click(tester, find.byTooltip('Zoom'));
      await press(tester, LogicalKeyboardKey.escape);

      expectCaret(tester, field, 'Budget × 3', 6);
    }, variant: linux);
  });

  group('renommage', () {
    testWidgets('par le menu de la colonne : la cellule reprend la saisie, '
        'après Entrée, Échap ou un clic ailleurs', (tester) async {
      await open(tester, select: 'A1');
      final field = find.byType(NameField);
      Future<void> rename(String name) async {
        await click(tester, find.byTooltip('Options de la colonne $name'));
        await click(tester, inPanel('Renommer'));
        expect(editable(tester, field).focusNode.hasFocus, isTrue);
      }

      bool cellFocused() =>
          editable(tester, cellField('A1')).focusNode.hasFocus;

      await rename('Budget');
      await tester.enterText(field, 'Coût');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect((await book.column('Coût')).name, 'Coût');
      expect(cellFocused(), isTrue, reason: 'après Entrée');

      await rename('Coût');
      await press(tester, LogicalKeyboardKey.escape);
      expect(cellFocused(), isTrue, reason: 'après Échap');

      await rename('Coût');
      await tester.enterText(field, 'Prix');
      await tester.tapAt(
        const Offset(1590, 600),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect((await book.column('Prix')).name, 'Prix');
      expect(cellFocused(), isTrue, reason: 'après un clic ailleurs');
    }, variant: linux);

    testWidgets('par le menu Fichier : la cellule reprend la saisie', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await click(tester, find.text('Fichier'));
      await click(tester, inPanel('Renommer la feuille'));
      await tester.enterText(find.byType(NameField), 'Suivi');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byTooltip('Options de la feuille Suivi'), findsOne);
      expect(editable(tester, cellField('A1')).focusNode.hasFocus, isTrue);
    }, variant: linux);

    testWidgets('cliquer « Gras » juste après avoir tapé le nom d\'une colonne '
        'garde le nom et le gras', (tester) async {
      await open(tester);
      final name = find.descendant(
        of: find.byType(ColumnHeader),
        matching: find.text('Budget'),
      );
      await tester.tap(name, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await click(tester, name);
      await tester.enterText(find.byType(NameField), 'Coût');
      // Appui et relâchement sans laisser l'écran se reconstruire entre les
      // deux : le bouton agit sur la colonne d'avant le renommage.
      await click(tester, find.byTooltip('Gras'));

      final column = await book.column('Coût');
      expect(column.style.bold, isTrue);
    }, variant: linux);

    testWidgets('le clic droit propose de coller, sans fermer le champ', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => switch (call.method) {
          'Clipboard.getData' => {'text': 'Coût'},
          'Clipboard.hasStrings' => {'value': true},
          _ => null,
        },
      );
      await open(tester, select: 'A1');
      await click(tester, find.byTooltip('Options de la colonne Budget'));
      await click(tester, inPanel('Renommer'));
      final field = find.byType(NameField);
      await tester.tap(
        field,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      await click(tester, find.text('Paste'));
      expect(field, findsOne);
      expect(editable(tester, field).controller.text, contains('Coût'));
      expect(editable(tester, field).focusNode.hasFocus, isTrue);
    }, variant: linux);

    testWidgets('ouvrir un menu pendant un renommage enregistre le nom', (
      tester,
    ) async {
      await open(tester, select: 'A1');
      await click(tester, find.byTooltip('Options de la colonne Budget'));
      await click(tester, inPanel('Renommer'));
      await tester.enterText(find.byType(NameField), 'Coût');

      await click(tester, find.byTooltip('Zoom'));
      expect(find.byType(NameField), findsNothing);
      expect((await book.column('Coût')).name, 'Coût');
      expect(find.byKey(const Key('popover-panel')), findsOne);

      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('popover-panel')), findsNothing);
    }, variant: linux);
  });
}
