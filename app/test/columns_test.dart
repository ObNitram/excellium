import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/columns/column_header.dart';
import 'package:excellium_app/features/grid/cell_view.dart';
import 'package:excellium_app/features/grid/edge_auto_scroll.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/styling/style_bar.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_app/shared/pixel_lines.dart';
import 'package:excellium_app/shared/drag_data.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_app/shared/app_icons.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> openTasks(WidgetTester tester) async {
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  /// A row being moved by a drag shows no number until the drop.
  bool showsItsNumber(WidgetTester tester, int number) => find
      .descendant(
        of: find
            .ancestor(of: rowNumber(number), matching: find.byType(Lined))
            .first,
        matching: find.text('$number'),
      )
      .evaluate()
      .isNotEmpty;

  group('sélection de colonne', () {
    testWidgets('un clic sur l\'en-tête sélectionne toute la colonne', (
      tester,
    ) async {
      await openTasks(tester);

      await tester.tap(find.text('Budget'));
      await tester.pumpAndSettle();

      expect(editReference('Budget'), findsOneWidget);
      expect(editReference('Budget'), findsOneWidget);
      expect(
        find.textContaining('Colonne entière sélectionnée'),
        findsOneWidget,
      );
    });

    testWidgets('cliquer une cellule revient à la sélection de cellule', (
      tester,
    ) async {
      await openTasks(tester);
      await tester.tap(find.text('Budget'));
      await tester.pumpAndSettle();

      await tester.tap(cell('B2'));
      await tester.pumpAndSettle();

      expect(editReference('Budget:2'), findsOneWidget);
      expect(editReference('Budget:2'), findsOneWidget);
    });
  });

  group('sélection de ligne', () {
    final menu = find.byKey(const Key('popover-panel'));

    bool tinted(WidgetTester tester, String reference) => tester
        .widget<CellView>(
          find.ancestor(of: cell(reference), matching: find.byType(CellView)),
        )
        .inSelectedColumnOrRow;

    testWidgets('un clic sur le numéro sélectionne toute la ligne', (
      tester,
    ) async {
      await openTasks(tester);

      await tester.tap(rowNumber(2));
      await tester.pumpAndSettle();

      expect(editReference('Ligne 2'), findsOne);
      expect(find.textContaining('Ligne entière sélectionnée'), findsOne);
      expect(menu, findsNothing);
      expect(tinted(tester, 'A2'), isTrue);
      expect(tinted(tester, 'C2'), isTrue);
      expect(tinted(tester, 'A1'), isFalse);
      expect(tinted(tester, 'A3'), isFalse);
      // A row mixes column types: its style is set cell by cell.
      expect(
        find.text(
          'Sélectionnez une cellule ou une colonne pour régler son style.',
        ),
        findsOne,
      );
    });

    testWidgets('un clic droit ouvre le menu sous le numéro, sans '
        'sélectionner la ligne', (tester) async {
      await openTasks(tester);
      final number = tester.getRect(rowNumber(2));

      // On the number, then on the grip of the bottom edge.
      for (final point in [
        number.center,
        number.bottomCenter - const Offset(0, 2),
      ]) {
        await tester.tapAt(
          point,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();

        expect(inPanel('Supprimer la ligne 2'), findsOne);
        final panel = tester.getRect(menu);
        expect(panel.left, closeTo(number.left, 1));
        expect(panel.top, greaterThanOrEqualTo(number.bottom));
        expect(editReference('Ligne 2'), findsNothing);
        await closePanel(tester);
      }
    });

    testWidgets('un clic sur le numéro ferme son menu et sélectionne la '
        'ligne', (tester) async {
      await openTasks(tester);
      await openRowMenu(tester, 2);

      await tester.tap(rowNumber(2));
      await tester.pumpAndSettle();

      expect(menu, findsNothing);
      expect(editReference('Ligne 2'), findsOne);
    });
  });

  group('renommer dans l\'en-tête', () {
    final field = find.byType(NameField);

    /// The area of the header that holds the name, up to the arrow.
    Finder header(String name) => find.ancestor(
      of: find.byTooltip('Options de la colonne $name'),
      matching: find.byType(ColumnHeader),
    );

    Future<void> startRename(WidgetTester tester, String name) async {
      final target = find.descendant(
        of: header(name),
        matching: find.text(name),
      );
      await tester.tap(target);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    Future<void> submit(WidgetTester tester, String name) async {
      await tester.enterText(field, name);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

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

    testWidgets('un double-clic met le champ à la place du nom, texte '
        'sélectionné, sans déplacer la flèche', (tester) async {
      await openTasks(tester);
      // An input in a cell has the focus: the field takes it.
      await tester.tap(cell('A1'));
      await tester.pumpAndSettle();
      final arrow = find.byTooltip('Options de la colonne Budget');
      final before = tester.getRect(arrow);

      await startRename(tester, 'Budget');

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.descendant(of: header('Budget'), matching: field), findsOne);
      expect(tester.getRect(arrow), before);
      // The field covers the place of the name, from the left of the header to
      // the arrow, over its whole height.
      final whole = tester.getRect(header('Budget'));
      expect(
        tester.getRect(field),
        Rect.fromLTRB(whole.left, whole.top, before.left, whole.bottom),
      );
      final text = editable(tester);
      expect(text.focusNode.hasFocus, isTrue);
      expect(text.controller.text, 'Budget');
      expect(text.controller.selection.start, 0);
      expect(text.controller.selection.end, 'Budget'.length);
    });

    testWidgets('Entrée enregistre le nom, en une seule étape d\'annulation', (
      tester,
    ) async {
      await openTasks(tester);
      final id = (await book.column('Budget')).id;
      await startRename(tester, 'Budget');
      await submit(tester, '  Coût ');

      expect(field, findsNothing);
      expect((await book.column('Coût')).id, id);
      expect(find.byTooltip('Options de la colonne Coût'), findsOne);

      // The workbook shortcuts work again.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect((await book.column('Budget')).id, id);
      expect(canUndo(tester), isFalse);
    });

    testWidgets('Échap abandonne', (tester) async {
      await openTasks(tester);
      await startRename(tester, 'Budget');
      await tester.enterText(field, 'Coût');
      await press(tester, LogicalKeyboardKey.escape);

      expect(field, findsNothing);
      expect(find.byTooltip('Options de la colonne Budget'), findsOne);
      expect((await book.column('Budget')).name, 'Budget');
      expect(canUndo(tester), isFalse);
    });

    testWidgets('cliquer une cellule enregistre le nom et lui donne la '
        'saisie', (tester) async {
      await openTasks(tester);
      await startRename(tester, 'Budget');
      await tester.enterText(field, 'Coût');
      await tester.tap(cell('A2'));
      await tester.pumpAndSettle();

      expect(field, findsNothing);
      expect((await book.column('Coût')).name, 'Coût');
      expect(editReference('Tâche:2'), findsOne);
      final inCell = find.descendant(
        of: cellField('A2'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(inCell).focusNode.hasFocus, isTrue);
    });

    testWidgets('cliquer dans le vide enregistre aussi le nom', (tester) async {
      await openTasks(tester);
      await startRename(tester, 'Budget');
      await tester.enterText(field, 'Coût');
      await tester.tapAt(const Offset(1500, 600));
      await tester.pumpAndSettle();

      expect(field, findsNothing);
      expect((await book.column('Coût')).name, 'Coût');
    });

    testWidgets('cliquer dans le champ, même au bord, continue la saisie', (
      tester,
    ) async {
      await openTasks(tester);
      await startRename(tester, 'Budget');
      final rect = tester.getRect(field);

      for (final at in [
        rect.center,
        rect.topLeft + const Offset(3, 3),
        rect.bottomRight - const Offset(3, 3),
      ]) {
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(field, findsOne, reason: 'clic en $at');
        expect(editable(tester).focusNode.hasFocus, isTrue);
      }
    });

    testWidgets('un nom vide rétablit la lettre, proposée dans le champ', (
      tester,
    ) async {
      await openTasks(tester);
      final id = (await book.column('Budget')).id;
      await startRename(tester, 'Budget');
      await submit(tester, '   ');
      final column = (await book.columns()).firstWhere((c) => c.id == id);
      expect(column.name, '');

      await startRename(tester, 'B');
      expect(editable(tester).controller.text, '');
      expect(find.descendant(of: field, matching: find.text('B')), findsOne);
    });

    testWidgets('valider le même nom ne crée pas d\'étape d\'annulation', (
      tester,
    ) async {
      await openTasks(tester);
      await startRename(tester, 'Budget');
      await submit(tester, 'Budget');

      expect(field, findsNothing);
      expect(canUndo(tester), isFalse);
    });

    testWidgets(
      '« Renommer » du menu ouvre le même champ',
      (tester) async {
        await openTasks(tester);
        await tester.tap(cell('A1'));
        await tester.pumpAndSettle();

        Future<void> renameFromMenu(String name) async {
          await tester.tap(find.byTooltip('Options de la colonne $name'));
          await tester.pumpAndSettle();
          await tester.tap(inPanel('Renommer'));
          await tester.pumpAndSettle();
        }

        await renameFromMenu('Budget');
        expect(find.byType(AlertDialog), findsNothing);
        expect(
          find.descendant(of: header('Budget'), matching: field),
          findsOne,
        );
        expect(editable(tester).focusNode.hasFocus, isTrue);
        expect(editable(tester).controller.selection.end, 'Budget'.length);

        // Escape gives up; the cell is still selected.
        await tester.enterText(field, 'Prix');
        await press(tester, LogicalKeyboardKey.escape);
        expect(field, findsNothing);
        expect((await book.column('Budget')).name, 'Budget');
        expect(editReference('Tâche:1'), findsOne);

        await renameFromMenu('Budget');
        await submit(tester, 'Coût');
        expect(field, findsNothing);
        expect((await book.column('Coût')).name, 'Coût');
        expect(editReference('Tâche:1'), findsOne);

        // The workbook shortcuts work again.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await press(tester, LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect((await book.column('Budget')).name, 'Budget');
        expect(canUndo(tester), isFalse);
      },
      // The focus of a field follows other rules on desktop than on Android,
      // the default mode of the tests (see menu_focus_test.dart).
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('pendant la saisie, l\'en-tête ne se déplace pas', (
      tester,
    ) async {
      await openTasks(tester);
      await startRename(tester, 'Budget');

      expect(
        find.descendant(
          of: header('Budget'),
          matching: find.byType(Draggable<ColumnDrag>),
        ),
        findsNothing,
      );
    });
  });

  group('barre de style', () {
    testWidgets('gras sur une colonne sélectionnée : toute la colonne', (
      tester,
    ) async {
      await openTasks(tester);
      await tester.tap(find.text('Budget'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Gras'));
      await tester.pumpAndSettle();

      final column = await book.column('Budget');
      expect(column.style.bold, isTrue);
      for (final row in await book.rows()) {
        expect(resolveStyle(column, row).bold, isTrue);
        expect(row.styles, isEmpty);
      }
    });

    testWidgets('gras sur une cellule : cette cellule seulement', (
      tester,
    ) async {
      await openTasks(tester);
      await tester.tap(cell('B2'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Gras'));
      await tester.pumpAndSettle();

      final column = await book.column('Budget');
      final rows = await book.rows();
      expect(column.style.bold, isNull);
      expect(resolveStyle(column, rows[0]).bold, isFalse);
      expect(resolveStyle(column, rows[1]).bold, isTrue);
    });

    testWidgets('le gras est la graisse 700, dans la case comme en saisie', (
      tester,
    ) async {
      FontWeight? weight(Finder editable) => tester
          .widget<EditableText>(
            find.descendant(of: editable, matching: find.byType(EditableText)),
          )
          .style
          .fontWeight;
      FontWeight? shown(String reference) => tester
          .widget<Text>(
            find.descendant(of: cell(reference), matching: find.byType(Text)),
          )
          .style
          ?.fontWeight;

      await openTasks(tester);
      await tester.tap(cell('B2'));
      await tester.pumpAndSettle();
      expect(weight(cellField('B2')), FontWeight.w400);

      await tester.tap(find.byTooltip('Gras'));
      await tester.pumpAndSettle();
      expect(weight(cellField('B2')), FontWeight.w700);

      await tester.tap(cell('A1'));
      await tester.pumpAndSettle();
      expect(shown('B2'), FontWeight.w700);
      expect(shown('B1'), FontWeight.w400);
    });

    testWidgets('l\'alignement choisi est enregistré', (tester) async {
      await openTasks(tester);
      await tester.tap(find.text('Tâche'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Centrer'));
      await tester.pumpAndSettle();

      expect((await book.column('Tâche')).style.align, TextAlignment.center);
    });

    testWidgets('n\'affiche que les options qui ont un sens pour le type', (
      tester,
    ) async {
      await openTasks(tester);

      // Text: text style, no display option.
      await tester.tap(find.text('Tâche'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Gras'), findsOneWidget);
      expect(find.text('Interrupteur'), findsNothing);
      expect(find.text('Barre de progression'), findsNothing);

      // Category: alignment only.
      await tester.tap(find.text('Statut'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Gras'), findsNothing);
      expect(find.byTooltip('Centrer'), findsOneWidget);

      // Boolean: choice of display, no text style.
      await tester.tap(find.text('Validé'));
      await tester.pumpAndSettle();
      expect(find.text('Interrupteur'), findsOneWidget);
      expect(find.byTooltip('Gras'), findsNothing);

      // Percent: progress bar and text style.
      await tester.tap(find.text('Avancement'));
      await tester.pumpAndSettle();
      expect(find.text('Barre de progression'), findsOneWidget);
      expect(find.byTooltip('Gras'), findsOneWidget);
    });

    testWidgets('un booléen peut s\'afficher en interrupteur ou en texte', (
      tester,
    ) async {
      await openTasks(tester);
      await tester.tap(find.text('Validé'));
      await tester.pumpAndSettle();
      expect(find.byType(AppCheckbox), findsNWidgets(3));

      await tester.tap(find.text('Interrupteur'));
      await tester.pumpAndSettle();
      expect(find.byType(AppSwitch), findsNWidgets(3));
      expect(find.byType(AppCheckbox), findsNothing);

      await tester.tap(find.text('Vrai / Faux'));
      await tester.pumpAndSettle();
      expect(find.byType(AppSwitch), findsNothing);
      expect(find.text('Vrai'), findsNWidgets(2));
      expect(find.text('Faux'), findsOneWidget);
      // Displayed as text, the text style becomes available.
      expect(find.byTooltip('Gras'), findsOneWidget);
    });

    testWidgets('en affichage texte, cliquer la cellule bascule le booléen', (
      tester,
    ) async {
      await book.service.styleColumn(
        await book.column('Validé'),
        const CellStyle(boolDisplay: BoolDisplay.text),
      );
      await openTasks(tester);

      await tester.tap(find.text('Faux'));
      await tester.pumpAndSettle();

      expect(await book.cell(1, 'Validé'), const BoolValue(true));
    });

    testWidgets('un pourcentage peut s\'afficher en barre de progression', (
      tester,
    ) async {
      await openTasks(tester);
      await tester.tap(find.text('Avancement'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('percent-bar')), findsNothing);

      await tester.tap(find.text('Barre de progression'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('percent-bar')), findsNWidgets(3));
      expect(
        (await book.column('Avancement')).style.percentDisplay,
        PercentDisplay.bar,
      );
    });

    group('colonne Formule', () {
      Future<void> addFormula(String name, String formula) async {
        final column = await book.store.columns.addColumn(
          book.tasks.id,
          name: name,
          type: ColumnType.formula,
        );
        await book.service.setFormula(column, formula);
      }

      Future<void> selectColumn(WidgetTester tester, String name) async {
        await tester.tap(find.text(name).first);
        await tester.pumpAndSettle();
      }

      /// The tooltips and texts of the style bar, in order: what it offers.
      List<String> styleBarOffer(WidgetTester tester) => [
        for (final element
            in find
                .descendant(
                  of: find.byType(StyleBar),
                  matching: find.byWidgetPredicate(
                    (widget) => widget is Tooltip || widget is Text,
                  ),
                )
                .evaluate())
          switch (element.widget) {
            Tooltip(:final message) => 'tooltip: $message',
            Text(:final data) => 'text: $data',
            _ => '',
          },
      ];

      testWidgets('elle offre les réglages du type de son résultat', (
        tester,
      ) async {
        await addFormula('Reste', 'Avancement + 10 %');
        await addFormula('Coût', 'Budget × 1,2');
        await openTasks(tester);

        // A percentage, as in a Percent column.
        await selectColumn(tester, 'Reste');
        await tester.tap(find.text('Barre de progression'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: cell('J1'),
            matching: find.byKey(const Key('percent-bar')),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('percent-bar')), findsNWidgets(3));
        expect(
          (await book.column('Reste')).style.percentDisplay,
          PercentDisplay.bar,
        );

        // A number, as in a Number column. Its formula, not the button,
        // decides whether it gives a percentage.
        await selectColumn(tester, 'Coût');
        expect(find.text('Barre de progression'), findsNothing);
        expect(find.byTooltip('Format monétaire'), findsOneWidget);
        expect(find.byTooltip('Fonctions'), findsOneWidget);
        expect(
          tester
              .widget<IconBtn>(
                find.ancestor(
                  of: find.byTooltip('Format pourcentage (toute la colonne)'),
                  matching: find.byType(IconBtn),
                ),
              )
              .onPressed,
          isNull,
        );
      });

      testWidgets('une formule booléenne se règle exactement comme une '
          'colonne Booléen', (tester) async {
        await addFormula('Cher', 'Budget > 700');
        await openTasks(tester);

        await selectColumn(tester, 'Validé');
        final booleanColumnOffer = styleBarOffer(tester);
        await selectColumn(tester, 'Cher');
        expect(styleBarOffer(tester), booleanColumnOffer);
        expect(find.text('Interrupteur'), findsOneWidget);
        // Computed, its box cannot be checked by hand.
        expect(
          tester
              .widget<AppCheckbox>(
                find.descendant(
                  of: cell('J1'),
                  matching: find.byType(AppCheckbox),
                ),
              )
              .onChanged,
          isNull,
        );

        // Displayed as text, both offer the text style.
        await tester.tap(find.text('Vrai / Faux'));
        await tester.pumpAndSettle();
        final formulaAsTextOffer = styleBarOffer(tester);
        await selectColumn(tester, 'Validé');
        await tester.tap(find.text('Vrai / Faux'));
        await tester.pumpAndSettle();
        expect(styleBarOffer(tester), formulaAsTextOffer);
        expect(find.byTooltip('Gras'), findsOneWidget);
      });

      testWidgets('une formule qui donne du texte se règle comme une colonne '
          'Texte', (tester) async {
        await addFormula('Code', 'Majuscule(Tâche)');
        await openTasks(tester);

        await selectColumn(tester, 'Tâche');
        final textColumnOffer = styleBarOffer(tester);
        await selectColumn(tester, 'Code');
        expect(styleBarOffer(tester), textColumnOffer);
        expect(find.byTooltip('Gras'), findsOneWidget);
        expect(
          find.descendant(of: cell('J1'), matching: find.text('MAQUETTE')),
          findsOneWidget,
        );
      });
    });
  });

  group('taille et ordre', () {
    testWidgets('glisser le bord droit d\'un en-tête règle la largeur', (
      tester,
    ) async {
      await openTasks(tester);
      final before = (await book.column('Budget')).width;

      await tester.drag(
        find.bySemanticsLabel('Régler la largeur de la colonne Budget'),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();

      final after = (await book.column('Budget')).width;
      expect(after, greaterThan(before + 30));
      expect(after, lessThanOrEqualTo(before + 60));
    });

    testWidgets('glisser le bord bas d\'un numéro de ligne règle la hauteur', (
      tester,
    ) async {
      await openTasks(tester);

      await tester.drag(
        find.bySemanticsLabel('Régler la hauteur de la ligne 2'),
        const Offset(0, 60),
      );
      await tester.pumpAndSettle();

      // The gesture only counts after a small drag threshold.
      final height = (await book.rows())[1].height;
      expect(height, isNotNull);
      expect(height, greaterThan(SheetRow.defaultHeight + 30));
      expect(height, lessThanOrEqualTo(SheetRow.defaultHeight + 60));
    });

    testWidgets('glisser un en-tête sur un autre déplace la colonne', (
      tester,
    ) async {
      await openTasks(tester);

      final from = tester.getCenter(find.text('Tâche'));
      final to = tester.getCenter(find.text('Statut'));
      final gesture = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      final names = [for (final c in await book.columns()) c.name];
      // "Tâche" takes the place of "Statut".
      expect(names.take(3), ['Budget', 'Statut', 'Tâche']);
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
    });

    testWidgets('déposer une colonne sur sa voisine échange les deux', (
      tester,
    ) async {
      await openTasks(tester);

      final from = tester.getCenter(find.text('Budget'));
      final to = tester.getCenter(find.text('Statut'));
      final gesture = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      final names = [for (final c in await book.columns()) c.name];
      expect(names.take(3), ['Tâche', 'Statut', 'Budget']);
    });

    testWidgets('les colonnes sélectionnées se déplacent ensemble, leurs '
        'en-têtes estompés pendant le glisser', (tester) async {
      await openTasks(tester);
      await tester.tap(find.text('Tâche'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text('Budget'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();

      final from = tester.getCenter(find.text('Tâche'));
      final to = tester.getCenter(find.text('Statut'));
      final gesture = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.descendant(
          of: find.byType(HeaderDragFeedback),
          matching: find.text('2 colonnes'),
        ),
        findsOneWidget,
      );
      expect(find.text('Tâche'), findsNothing);
      expect(find.text('Budget'), findsNothing);
      expect(find.text('Statut'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Tâche'), findsOneWidget);
      expect(find.text('Budget'), findsOneWidget);
      final names = [for (final c in await book.columns()) c.name];
      expect(names.take(3), ['Statut', 'Tâche', 'Budget']);
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
    });

    testWidgets('glisser un onglet sur un autre le déplace', (tester) async {
      await pumpApp(tester, book.store);

      final from = tester.getCenter(find.text('Tâches'));
      final to = tester.getCenter(find.text('Équipe'));
      final gesture = await tester.startGesture(from);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(to);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();

      final sheets = await book.store.sheets.getSheets();
      expect(sheets.map((s) => s.name), ['Tâches', 'Équipe']);
    });
  });

  group('déplacer une ligne', () {
    late ProviderContainer container;

    Future<void> openTasks(WidgetTester tester) async {
      container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
    }

    Future<List<String>> titles() async {
      final title = await book.column('Tâche');
      return [
        for (final row in await book.rows())
          switch (row[title.id]) {
            TextValue(:final text) => text,
            _ => '',
          },
      ];
    }

    /// Holds the number of row [from] over that of row [to], without
    /// releasing it.
    Future<TestGesture> holdRow(WidgetTester tester, int from, int to) async {
      final start = tester.getCenter(rowNumber(from));
      final end = tester.getCenter(rowNumber(to));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(Offset.lerp(start, end, 0.5)!);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(end);
      await tester.pump(const Duration(milliseconds: 50));
      return gesture;
    }

    Future<void> dragRow(WidgetTester tester, int from, int to) async {
      await (await holdRow(tester, from, to)).up();
      await tester.pumpAndSettle();
    }

    /// The drop marker on the number of row [number]: its top or bottom edge.
    ({bool top, bool bottom}) dropMarkerOn(WidgetTester tester, int number) {
      bool isMarker(Line? line) =>
          line != null && line.color == AppColors.accent && line.width == 3;
      final edges = [
        for (final lined in tester.widgetList<Lined>(
          find.ancestor(of: rowNumber(number), matching: find.byType(Lined)),
        ))
          ...lined.edges,
      ];
      return (
        top: edges.any((edge) => isMarker(edge.top)),
        bottom: edges.any((edge) => isMarker(edge.bottom)),
      );
    }

    testWidgets('glisser le numéro d\'une ligne vers le bas la met à la place '
        'de la ligne visée, et les numéros suivent', (tester) async {
      await openTasks(tester);

      await dragRow(tester, 1, 3);

      expect(await titles(), ['Import CSV', 'Atelier client', 'Maquette']);
      expect(await book.cell(2, 'Budget'), const NumberValue(1200));
      expect(
        tester.getCenter(rowNumber(3)).dy,
        closeTo(tester.getCenter(find.text('Maquette')).dy, 1),
      );
    });

    testWidgets('vers le haut aussi', (tester) async {
      await openTasks(tester);

      await dragRow(tester, 3, 1);

      expect(await titles(), ['Atelier client', 'Maquette', 'Import CSV']);
    });

    testWidgets('déposer une ligne sur sa voisine échange les deux', (
      tester,
    ) async {
      await openTasks(tester);

      await dragRow(tester, 2, 3);

      expect(await titles(), ['Maquette', 'Atelier client', 'Import CSV']);
    });

    testWidgets('pendant le glisser, le libellé suit à côté des numéros, et un '
        'trait marque le côté où la ligne se posera', (tester) async {
      await openTasks(tester);

      final fromBelow = await holdRow(tester, 3, 1);
      expect(
        tester.getRect(find.text('Ligne 3')).left,
        greaterThan(tester.getRect(rowNumber(1)).right),
      );
      expect(dropMarkerOn(tester, 1), (top: true, bottom: false));
      await fromBelow.cancel();
      await tester.pumpAndSettle();
      expect(dropMarkerOn(tester, 1), (top: false, bottom: false));

      final fromAbove = await holdRow(tester, 1, 3);
      expect(dropMarkerOn(tester, 3), (top: false, bottom: true));
      await fromAbove.cancel();
      await tester.pumpAndSettle();
      expect(await titles(), ['Maquette', 'Import CSV', 'Atelier client']);
    });

    testWidgets('Ctrl+Z remet la ligne à sa place', (tester) async {
      await openTasks(tester);
      await dragRow(tester, 1, 3);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(await titles(), ['Maquette', 'Import CSV', 'Atelier client']);
    });

    testWidgets('dans une vue filtrée, la ligne prend la place de la ligne '
        'visée parmi toutes celles de la feuille', (tester) async {
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(
            (await book.column('Statut')).id,
            CategoryAnyOf(['En cours', 'Terminé']),
          );
      await tester.pumpAndSettle();
      expect(rowNumber(2), findsNothing);

      await dragRow(tester, 3, 1);

      expect(await titles(), ['Atelier client', 'Maquette', 'Import CSV']);
    });

    testWidgets('triées, les lignes ne se déplacent pas : leur ordre est '
        'celui du tri, ce qu\'un message dit, avec de quoi retirer le tri', (
      tester,
    ) async {
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .toggleSort((await book.column('Budget')).id, ascending: true);
      await tester.pumpAndSettle();

      expect(find.byType(Draggable<GridRowDrag>), findsNothing);
      await dragRow(tester, 1, 3);
      expect(await titles(), ['Maquette', 'Import CSV', 'Atelier client']);
      expect(
        find.text(
          'Les lignes sont triées par « Budget » : retirez le tri pour les '
          'déplacer.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Retirer le tri'));
      await tester.pumpAndSettle();
      expect(
        container.read(viewSpecProvider(book.tasks.id)).query.sort,
        isNull,
      );
      await dragRow(tester, 1, 3);
      expect(await titles(), ['Import CSV', 'Atelier client', 'Maquette']);
    });

    testWidgets('un clic sur le numéro d\'une ligne triée la sélectionne, sans '
        'message', (tester) async {
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .toggleSort((await book.column('Budget')).id, ascending: true);
      await tester.pumpAndSettle();

      await tester.tap(rowNumber(2));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsNothing);
      expect(container.read(selectionProvider)?.wholeRowIds, {
        (await book.rows())[1].id,
      });
    });

    Future<void> clickWhileHolding(
      WidgetTester tester,
      Finder target,
      LogicalKeyboardKey key,
    ) async {
      await tester.sendKeyDownEvent(key);
      await tester.tap(target);
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
    }

    Finder dragLabel(String text) => find.descendant(
      of: find.byType(HeaderDragFeedback),
      matching: find.text(text),
    );

    testWidgets('les lignes sélectionnées se déplacent ensemble, restent '
        'sélectionnées, et Ctrl+Z les remet d\'un coup', (tester) async {
      await openTasks(tester);
      await tester.tap(rowNumber(1));
      await tester.pumpAndSettle();
      await clickWhileHolding(
        tester,
        rowNumber(2),
        LogicalKeyboardKey.shiftLeft,
      );
      final selectedIds = container.read(selectionProvider)!.wholeRowIds;

      final gesture = await holdRow(tester, 1, 3);
      expect(dragLabel('2 lignes'), findsOneWidget);
      expect(dropMarkerOn(tester, 3), (top: false, bottom: true));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await titles(), ['Atelier client', 'Maquette', 'Import CSV']);
      expect(container.read(selectionProvider)!.wholeRowIds, selectedIds);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(await titles(), ['Maquette', 'Import CSV', 'Atelier client']);
    });

    List<bool> numbersShown(WidgetTester tester) => [
      for (var number = 1; number <= 3; number++)
        showsItsNumber(tester, number),
    ];

    testWidgets('pendant le glisser, les numéros des lignes sélectionnées '
        's\'estompent tous, puis reviennent', (tester) async {
      await openTasks(tester);
      await tester.tap(rowNumber(1));
      await tester.pumpAndSettle();
      await clickWhileHolding(
        tester,
        rowNumber(2),
        LogicalKeyboardKey.shiftLeft,
      );
      expect(numbersShown(tester), [true, true, true]);

      final gesture = await holdRow(tester, 1, 3);
      expect(numbersShown(tester), [false, false, true]);
      await gesture.cancel();
      await tester.pumpAndSettle();

      expect(numbersShown(tester), [true, true, true]);
    });

    testWidgets('une ligne hors de la sélection se déplace et s\'estompe '
        'seule', (tester) async {
      await openTasks(tester);
      await tester.tap(rowNumber(1));
      await tester.pumpAndSettle();
      await clickWhileHolding(
        tester,
        rowNumber(2),
        LogicalKeyboardKey.shiftLeft,
      );

      final gesture = await holdRow(tester, 3, 1);
      expect(dragLabel('Ligne 3'), findsOneWidget);
      expect(numbersShown(tester), [true, true, false]);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await titles(), ['Atelier client', 'Maquette', 'Import CSV']);
      expect(numbersShown(tester), [true, true, true]);
    });

    testWidgets('déposées sur l\'une d\'elles, les lignes sélectionnées ne '
        'bougent pas', (tester) async {
      await openTasks(tester);
      await tester.tap(rowNumber(1));
      await tester.pumpAndSettle();
      await clickWhileHolding(
        tester,
        rowNumber(3),
        LogicalKeyboardKey.controlLeft,
      );

      final gesture = await holdRow(tester, 1, 3);
      expect(dropMarkerOn(tester, 3), (top: false, bottom: false));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await titles(), ['Maquette', 'Import CSV', 'Atelier client']);
    });

    testWidgets('regroupées, seules les lignes sélectionnées du groupe de '
        'celle glissée se déplacent', (tester) async {
      final added = await book.service.addRow(book.tasks.id);
      await book.service.setValue(
        added,
        await book.column('Tâche'),
        const TextValue('Revue'),
      );
      await book.service.setValue(
        added,
        await book.column('Statut'),
        CategoryValue.single('En cours'),
      );
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setGroupBy((await book.column('Statut')).id);
      await tester.pumpAndSettle();
      // Import CSV is "À faire", Revue "En cours", as Maquette.
      await tester.tap(rowNumber(2));
      await tester.pumpAndSettle();
      await clickWhileHolding(
        tester,
        rowNumber(4),
        LogicalKeyboardKey.controlLeft,
      );

      final gesture = await holdRow(tester, 4, 1);
      expect(dragLabel('Ligne 4'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await titles(), [
        'Revue',
        'Maquette',
        'Import CSV',
        'Atelier client',
      ]);
    });

    testWidgets('regroupées, une ligne se déplace dans son groupe, pas vers '
        'un autre', (tester) async {
      final added = await book.service.addRow(book.tasks.id);
      await book.service.setValue(
        added,
        await book.column('Tâche'),
        const TextValue('Revue'),
      );
      await book.service.setValue(
        added,
        await book.column('Statut'),
        CategoryValue.single('En cours'),
      );
      await openTasks(tester);
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setGroupBy((await book.column('Statut')).id);
      await tester.pumpAndSettle();

      // Import CSV is "À faire", Maquette "En cours".
      final toAnotherGroup = await holdRow(tester, 2, 1);
      expect(dropMarkerOn(tester, 1), (top: false, bottom: false));
      await toAnotherGroup.up();
      await tester.pumpAndSettle();
      expect(await titles(), [
        'Maquette',
        'Import CSV',
        'Atelier client',
        'Revue',
      ]);

      // Revue is "En cours" too.
      await dragRow(tester, 4, 1);
      expect(await titles(), [
        'Revue',
        'Maquette',
        'Import CSV',
        'Atelier client',
      ]);
    });
  });

  group('défilement pendant le glisser', () {
    Future<void> addRows(int count) async {
      for (var index = 0; index < count; index++) {
        await book.service.addRow(book.tasks.id);
      }
    }

    /// The column headers and, below them, the rows.
    Rect gridArea(WidgetTester tester) =>
        tester.getRect(find.byType(GridDragAutoScroll));

    ScrollPosition scrollOf(WidgetTester tester, Finder scrolled) =>
        Scrollable.of(tester.element(scrolled)).position;

    /// Starts dragging at [start] and brings the pointer to [end], where it
    /// stays.
    Future<TestGesture> dragTo(
      WidgetTester tester,
      Offset start,
      Offset end,
    ) async {
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(start + (end - start) / 10);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(end);
      await tester.pump(const Duration(milliseconds: 16));
      return gesture;
    }

    Future<void> waitFrames(WidgetTester tester, int frames) async {
      for (var frame = 0; frame < frames; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    bool hasDropMarker(Iterable<Edges> edges) {
      bool isMarker(Line? line) =>
          line != null && line.color == AppColors.accent && line.width == 3;
      return edges.any(
        (edge) =>
            isMarker(edge.top) ||
            isMarker(edge.bottom) ||
            isMarker(edge.left) ||
            isMarker(edge.right),
      );
    }

    int? rowNumberWithDropMarker(WidgetTester tester, int rowCount) {
      for (var number = 1; number <= rowCount; number++) {
        final lineds = find.ancestor(
          of: rowNumber(number),
          matching: find.byType(Lined),
        );
        if (hasDropMarker([
          for (final lined in tester.widgetList<Lined>(lineds)) ...lined.edges,
        ])) {
          return number;
        }
      }
      return null;
    }

    ColumnHeader? headerWithDropMarker(WidgetTester tester) {
      for (final header in tester.widgetList<ColumnHeader>(
        find.byType(ColumnHeader),
      )) {
        final lined = tester.widget<Lined>(
          find
              .descendant(
                of: find.byWidget(header),
                matching: find.byType(Lined),
              )
              .first,
        );
        if (hasDropMarker(lined.edges)) return header;
      }
      return null;
    }

    testWidgets('une ligne glissée au bas des lignes fait défiler la grille ; '
        'le repère suit les lignes, et la ligne arrive là où il est', (
      tester,
    ) async {
      await addRows(60);
      await openTasks(tester);
      final rowsScroll = scrollOf(tester, rowNumber(1));
      final start = tester.getCenter(rowNumber(1));
      final pointer = Offset(start.dx, gridArea(tester).bottom - 4);

      final gesture = await dragTo(tester, start, pointer);
      await waitFrames(tester, 10);
      final scrolledFirst = rowsScroll.pixels;
      expect(scrolledFirst, greaterThan(0));
      // The pointer stays still: the grid keeps scrolling.
      await waitFrames(tester, 10);
      expect(rowsScroll.pixels, greaterThan(scrolledFirst));
      // On the row now under the pointer, not on the one it stopped on.
      final marked = rowNumberWithDropMarker(tester, 63)!;
      expect(tester.getRect(rowNumber(marked)).contains(pointer), isTrue);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(await book.cell(marked - 1, 'Tâche'), const TextValue('Maquette'));
      final scrolledAtDrop = rowsScroll.pixels;
      await waitFrames(tester, 10);
      expect(rowsScroll.pixels, scrolledAtDrop);
    });

    testWidgets(
      'une ligne glissée en haut des lignes fait remonter la grille',
      (tester) async {
        await addRows(60);
        await openTasks(tester);
        final rowsScroll = scrollOf(tester, rowNumber(1));
        rowsScroll.jumpTo(600);
        await tester.pumpAndSettle();
        final start = tester.getCenter(rowNumber(30));
        final rowsTop = gridArea(tester).top + AppSizes.rowHeight;

        final gesture = await dragTo(
          tester,
          start,
          Offset(start.dx, rowsTop + 4),
        );
        await waitFrames(tester, 20);

        expect(rowsScroll.pixels, lessThan(600));
        await gesture.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets('une ligne saisie près du bas, puis remontée, ne fait pas '
        'défiler la grille ; rapprochée du bord, si', (tester) async {
      await addRows(60);
      await openTasks(tester);
      final rowsScroll = scrollOf(tester, rowNumber(1));
      final bottom = gridArea(tester).bottom;
      final nearTheBottom = [
        for (var number = 1; number <= 63; number++)
          if (rowNumber(number).evaluate().isNotEmpty &&
              tester.getCenter(rowNumber(number)).dy >
                  bottom - AppSizes.rowHeight &&
              tester.getCenter(rowNumber(number)).dy < bottom - 2)
            number,
      ];
      final start = tester.getCenter(rowNumber(nearTheBottom.last));

      final gesture = await dragTo(tester, start, start - const Offset(0, 4));
      await waitFrames(tester, 20);
      expect(rowsScroll.pixels, 0);

      await gesture.moveTo(start + const Offset(0, 3));
      await waitFrames(tester, 20);
      expect(rowsScroll.pixels, greaterThan(0));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('la ligne glissée, revenue après avoir défilé hors de la '
        'grille, reste estompée', (tester) async {
      await addRows(60);
      await openTasks(tester);
      final rowsScroll = scrollOf(tester, rowNumber(1));
      final start = tester.getCenter(rowNumber(1));

      final gesture = await dragTo(
        tester,
        start,
        Offset(start.dx, gridArea(tester).bottom - 2),
      );
      await waitFrames(tester, 50);
      expect(rowNumber(1), findsNothing);
      await gesture.moveTo(start + const Offset(0, 200));
      await tester.pump(const Duration(milliseconds: 16));
      rowsScroll.jumpTo(0);
      await tester.pump(const Duration(milliseconds: 16));
      expect(showsItsNumber(tester, 1), isFalse);
      expect(showsItsNumber(tester, 2), isTrue);

      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(showsItsNumber(tester, 1), isTrue);
    });

    testWidgets('une colonne glissée au bord droit fait défiler la grille ; '
        'elle arrive là où est le repère', (tester) async {
      for (var index = 0; index < 20; index++) {
        await book.service.addColumn(book.tasks.id);
      }
      await openTasks(tester);
      final columnsScroll = scrollOf(tester, find.byType(ColumnHeader).first);
      final start = tester.getCenter(find.text('Tâche'));
      final pointer = Offset(gridArea(tester).right - 4, start.dy);

      final gesture = await dragTo(tester, start, pointer);
      await waitFrames(tester, 30);
      expect(columnsScroll.pixels, greaterThan(0));
      final marked = headerWithDropMarker(tester)!;
      expect(tester.getRect(find.byWidget(marked)).contains(pointer), isTrue);

      await gesture.up();
      await tester.pumpAndSettle();
      final ids = [for (final column in await book.columns()) column.id];
      // The marker is on its right: the moved column lands after it.
      expect(
        ids.indexOf((await book.column('Tâche')).id),
        ids.indexOf(marked.column.id) + 1,
      );
    });
  });

  group('menu de colonne', () {
    testWidgets('près du bord droit, le menu reste dans la fenêtre', (
      tester,
    ) async {
      await pumpApp(tester, book.store, size: const Size(1200, 900));
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();

      await openColumnMenu(tester, 'Responsable');

      final panel = tester.getRect(find.byKey(const Key('popover-panel')));
      expect(panel.right, lessThanOrEqualTo(1200));
      expect(panel.left, greaterThanOrEqualTo(0));
      // It stays attached to its column.
      final anchor = tester.getRect(
        find.byTooltip('Options de la colonne Responsable'),
      );
      expect(panel.right, closeTo(anchor.right, 1));
    });

    testWidgets('Échap ferme le menu, même sans champ de saisie', (
      tester,
    ) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Budget');
      expect(find.byKey(const Key('popover-panel')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('popover-panel')), findsNothing);
    });

    testWidgets('cliquer une cellule ferme le menu et la sélectionne', (
      tester,
    ) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Budget');
      expect(find.byKey(const Key('popover-panel')), findsOneWidget);

      // A single click, as in a spreadsheet.
      await tester.tap(cell('A3'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('popover-panel')), findsNothing);
      expect(editReference('Tâche:3'), findsOneWidget);
      expect(
        tester.widget<TextField>(cellField('A3')).focusNode?.hasFocus,
        isTrue,
      );
    });

    testWidgets('cliquer le bouton d\'un autre menu ferme le premier', (
      tester,
    ) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Budget');
      final first = tester.getRect(find.byKey(const Key('popover-panel')));

      await openColumnMenu(tester, 'Tâche');

      // Only one panel, that of the clicked column.
      final second = tester.getRect(find.byKey(const Key('popover-panel')));
      expect(second.left, lessThan(first.left));
    });

    testWidgets('recliquer sur son bouton ferme le menu', (tester) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Budget');
      expect(find.byKey(const Key('popover-panel')), findsOneWidget);

      await openColumnMenu(tester, 'Budget');

      expect(find.byKey(const Key('popover-panel')), findsNothing);
    });

    testWidgets('un clic droit sur l\'en-tête ouvre le même menu que la '
        'flèche', (tester) async {
      await openTasks(tester);
      final menu = find.byKey(const Key('popover-panel'));
      await openColumnMenu(tester, 'Budget');
      final openedByArrow = tester.getRect(menu);
      await closePanel(tester);
      final header = tester.getRect(
        find.ancestor(
          of: find.byTooltip('Options de la colonne Budget'),
          matching: find.byType(ColumnHeader),
        ),
      );

      // On the name, then on the resize grip of the right edge.
      for (final point in [
        tester.getCenter(find.text('Budget')),
        header.centerRight - const Offset(2, 0),
      ]) {
        await tester.tapAt(
          point,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();

        expect(tester.getRect(menu), openedByArrow);
        expect(inPanel('Renommer'), findsOne);
        await closePanel(tester);
      }
    });

    testWidgets('l\'en-tête n\'affiche pas le type de la colonne', (
      tester,
    ) async {
      await openTasks(tester);

      final icons = find.descendant(
        of: find.ancestor(
          of: find.byTooltip('Options de la colonne Budget'),
          matching: find.byType(ColumnHeader),
        ),
        matching: find.byType(AppIcon),
      );

      // Only the arrow of the menu.
      expect(icons, findsOne);
      expect(tester.widget<AppIcon>(icons).icon, AppIcons.chevronDown);
    });

    testWidgets('le type se choisit dans un panneau à côté du menu, comme les '
        'contraintes', (tester) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Budget');

      await tester.tap(find.text('Type : Nombre'));
      await tester.pumpAndSettle();

      final panels = find.byKey(const Key('popover-panel'));
      final title = find.text('TYPE DE LA COLONNE');
      expect(panels, findsNWidgets(2));
      // The menu is an ancestor of the types too.
      final types = tester.getRect(
        find.ancestor(of: title, matching: panels).first,
      );
      final menu = tester.getRect(
        find.ancestor(
          of: find.byKey(const Key('column-type')),
          matching: panels,
        ),
      );
      expect(types.left, greaterThan(menu.right));
      expect(types.top, menu.top);

      await tester.tap(find.text('Type : Nombre'));
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      expect(panels, findsOne);
    });

    testWidgets('un clic dans le menu le laisse ouvert', (tester) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Budget');

      final panel = tester.getRect(find.byKey(const Key('popover-panel')));
      await tester.tapAt(panel.topLeft + const Offset(3, 3));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('popover-panel')), findsOneWidget);
    });

    testWidgets('masquer une colonne la retire de la grille', (tester) async {
      await openTasks(tester);

      await openColumnMenu(tester, 'Budget');
      await tester.tap(find.text('Masquer la colonne'));
      await tester.pumpAndSettle();

      expect(find.text('Budget'), findsNothing);
      expect(find.text('Colonnes : 1 masquée'), findsOneWidget);
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    });

    testWidgets('la relation d\'une référence se règle dans le menu', (
      tester,
    ) async {
      await openTasks(tester);

      await openColumnMenu(tester, 'Responsable');
      await tester.tap(find.text('Type : Référence (Équipe)'));
      await tester.pumpAndSettle();
      final referenceItem = find.byKey(const Key('reference-type-item'));
      await tester.ensureVisible(referenceItem);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: referenceItem, matching: find.text('Équipe')),
        findsOne,
      );
      await tester.tap(referenceItem);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('n – n'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('n – n'));
      await tester.pumpAndSettle();

      final column = await book.column('Responsable');
      expect(column.reference?.cardinality, Cardinality.many);
      expect(column.reference?.targetSheetId, book.team.id);
    });
  });
}
