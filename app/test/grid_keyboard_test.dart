import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// As in a spreadsheet: Enter goes down, Tab right, Shift+Enter up, Shift+Tab
/// left, and the arrows their own way, from any cell of the grid.
///
/// Columns of "Tâches": Tâche (A, text), Budget (B, number), Statut (C, single
/// category), Étiquettes (D, multiple categories), Validé (E, boolean),
/// Échéance (F), Durée (G), Avancement (H), Responsable (I, reference). Three
/// rows: Maquette, Import CSV, Atelier client.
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
    Size size = const Size(1600, 1000),
  }) async {
    await pumpApp(tester, book.store, size: size);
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

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? holding,
  }) async {
    if (holding != null) await tester.sendKeyDownEvent(holding);
    await tester.sendKeyEvent(key);
    if (holding != null) await tester.sendKeyUpEvent(holding);
    await tester.pumpAndSettle();
  }

  /// Enter, as the text field receives it.
  Future<void> pressEnter(WidgetTester tester) async {
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  EditableText fieldOf(WidgetTester tester, String reference) =>
      tester.widget<EditableText>(
        find.descendant(
          of: cell(reference),
          matching: find.byType(EditableText),
        ),
      );

  /// Beside its checkbox, which a click would tick.
  Future<void> clickBooleanCell(WidgetTester tester, String reference) async {
    await tester.tapAt(
      tester.getRect(cell(reference)).centerLeft + const Offset(6, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  final choices = find.byKey(const Key('cell-choices'));

  group('dans une case de texte', () {
    testWidgets('Tab passe à la case de droite, prête à la saisie ; Maj+Tab '
        'revient', (tester) async {
      await open(tester);
      await click(tester, cell('A1'));

      await press(tester, LogicalKeyboardKey.tab);
      expect(editReference('Budget:1'), findsOne);
      final field = fieldOf(tester, 'B1');
      expect(field.focusNode.hasFocus, isTrue);
      expect(
        field.controller.selection,
        TextSelection(
          baseOffset: 0,
          extentOffset: field.controller.text.length,
        ),
      );

      await press(
        tester,
        LogicalKeyboardKey.tab,
        holding: LogicalKeyboardKey.shiftLeft,
      );
      expect(editReference('Tâche:1'), findsOne);
      expect(fieldOf(tester, 'A1').focusNode.hasFocus, isTrue);
    }, variant: desktop);

    testWidgets('les flèches vont dans leur direction', (tester) async {
      await open(tester);
      await click(tester, cell('B2'));

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(editReference('Budget:3'), findsOne);
      await press(tester, LogicalKeyboardKey.arrowUp);
      expect(editReference('Budget:2'), findsOne);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(editReference('Tâche:2'), findsOne);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(editReference('Budget:2'), findsOne);
      expect(fieldOf(tester, 'B2').focusNode.hasFocus, isTrue);
    }, variant: desktop);

    testWidgets('Maj+Entrée remonte', (tester) async {
      await open(tester);
      await click(tester, cell('A3'));

      await press(
        tester,
        LogicalKeyboardKey.enter,
        holding: LogicalKeyboardKey.shiftLeft,
      );

      expect(editReference('Tâche:2'), findsOne);
    }, variant: desktop);

    testWidgets('Tab et les flèches enregistrent ce qui est tapé', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('A1'));

      await type(tester, 'Refonte');
      await press(tester, LogicalKeyboardKey.tab);
      await type(tester, '1300');
      await press(tester, LogicalKeyboardKey.arrowDown);

      expect(await book.cell(0, 'Tâche'), const TextValue('Refonte'));
      expect(await book.cell(0, 'Budget'), const NumberValue(1300));
      expect(editReference('Budget:2'), findsOne);
    }, variant: desktop);

    testWidgets('une saisie refusée retient la sélection', (tester) async {
      await open(tester);
      await click(tester, cell('B1'));

      await type(tester, 'beaucoup');
      await press(tester, LogicalKeyboardKey.tab);

      expect(editReference('Budget:1'), findsOne);
      expect(fieldOf(tester, 'B1').controller.text, 'beaucoup');
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    }, variant: desktop);

    testWidgets('au bord du tableau, la sélection reste', (tester) async {
      await open(tester);
      await click(tester, cell('A1'));
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(editReference('Tâche:1'), findsOne);

      await click(tester, cell('A3'));
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(editReference('Tâche:3'), findsOne);
      expect(fieldOf(tester, 'A3').focusNode.hasFocus, isTrue);
    }, variant: desktop);

    testWidgets('un clic dans la case sélectionnée rend les flèches au '
        'curseur', (tester) async {
      await open(tester);
      await click(tester, cell('A1'));

      await click(tester, cell('A1'));
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowDown);

      expect(editReference('Tâche:1'), findsOne);
    }, variant: desktop);

    testWidgets('F2 aussi, le curseur à la fin du texte', (tester) async {
      await open(tester);
      await click(tester, cell('A1'));

      await press(tester, LogicalKeyboardKey.f2);
      final field = fieldOf(tester, 'A1');
      expect(
        field.controller.selection,
        const TextSelection.collapsed(offset: 8),
      );
      await press(tester, LogicalKeyboardKey.arrowLeft);

      expect(editReference('Tâche:1'), findsOne);
      expect(
        field.controller.selection,
        const TextSelection.collapsed(offset: 7),
      );
    }, variant: desktop);
  });

  group('dans une case de catégorie ou de référence', () {
    testWidgets('sans recherche, Entrée et les flèches passent d\'une case à '
        'l\'autre, sans ouvrir la liste', (tester) async {
      await open(tester);
      await click(tester, cell('C1'));

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(editReference('Statut:2'), findsOne);
      await pressEnter(tester);
      expect(editReference('Statut:3'), findsOne);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(editReference('Étiquettes:3'), findsOne);
      await press(tester, LogicalKeyboardKey.tab);
      expect(editReference('Validé:3'), findsOne);

      expect(choices, findsNothing);
      expect(await book.cell(2, 'Statut'), CategoryValue.single('Terminé'));
    }, variant: desktop);

    testWidgets('Alt+↓ ouvre toute la liste', (tester) async {
      await open(tester);
      await click(tester, cell('C1'));

      await press(
        tester,
        LogicalKeyboardKey.arrowDown,
        holding: LogicalKeyboardKey.altLeft,
      );

      expect(choices, findsOne);
      expect(editReference('Statut:1'), findsOne);
    }, variant: desktop);

    testWidgets('Entrée choisit ce qui est cherché et passe à la case du '
        'dessous', (tester) async {
      await open(tester);
      await click(tester, cell('C1'));

      await type(tester, 'ter');
      await pressEnter(tester);

      expect(await book.cell(0, 'Statut'), CategoryValue.single('Terminé'));
      expect(editReference('Statut:2'), findsOne);
      expect(choices, findsNothing);
      expect(fieldOf(tester, 'C2').focusNode.hasFocus, isTrue);
    }, variant: desktop);

    testWidgets('Tab choisit ce qui est cherché et passe à droite', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('I3'));

      await type(tester, 'inès');
      await press(
        tester,
        LogicalKeyboardKey.tab,
        holding: LogicalKeyboardKey.shiftLeft,
      );

      final people = await book.rows(book.team);
      expect(await book.cell(2, 'Responsable'), ReferenceValue([people[2].id]));
      expect(editReference('Avancement:3'), findsOne);
    }, variant: desktop);

    testWidgets('la liste ouverte par la flèche, sans recherche, Tab passe à '
        'droite sans rien choisir', (tester) async {
      await open(tester);
      await click(
        tester,
        find.descendant(
          of: cell('C2'),
          matching: find.bySemanticsLabel('Ouvrir la liste'),
        ),
      );

      await press(tester, LogicalKeyboardKey.tab);

      expect(await book.cell(1, 'Statut'), CategoryValue.single('À faire'));
      expect(editReference('Étiquettes:2'), findsOne);
      expect(choices, findsNothing);
    }, variant: desktop);

    testWidgets('pendant une recherche, ← et → déplacent le curseur', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('C1'));
      await type(tester, 'ter');

      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowRight);

      expect(editReference('Statut:1'), findsOne);
      expect(choices, findsOne);
    }, variant: desktop);
  });

  group('dans une case sans champ', () {
    testWidgets('une case booléenne garde le clavier pour qu\'on en reparte', (
      tester,
    ) async {
      await open(tester);
      await click(tester, cell('D1'));

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(editReference('Validé:1'), findsOne);
      await press(tester, LogicalKeyboardKey.enter);
      expect(editReference('Validé:2'), findsOne);
      await press(tester, LogicalKeyboardKey.tab);
      expect(editReference('Échéance:2'), findsOne);
      expect(fieldOf(tester, 'F2').focusNode.hasFocus, isTrue);
    }, variant: desktop);

    testWidgets('après un clic sur une case booléenne aussi', (tester) async {
      await open(tester);
      await clickBooleanCell(tester, 'E2');

      await press(tester, LogicalKeyboardKey.arrowUp);

      expect(editReference('Validé:1'), findsOne);
    }, variant: desktop);

    testWidgets('une case de formule atteinte au clavier le garde, plutôt '
        'que la formule de sa colonne', (tester) async {
      await book.store.columns.addColumn(
        book.tasks.id,
        name: 'Reste',
        type: ColumnType.formula,
      );
      await open(tester);
      await click(tester, cell('I1'));

      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(editReference('Reste:1'), findsOne);
      final formula = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('formula-editor')),
          matching: find.byType(EditableText),
        ),
      );
      expect(formula.focusNode.hasFocus, isFalse);

      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(editReference('Reste:2'), findsOne);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(editReference('Responsable:2'), findsOne);
    }, variant: desktop);
  });

  group('la case atteinte au clavier est amenée à l\'écran', () {
    testWidgets('vers la droite, puis de nouveau vers la gauche', (
      tester,
    ) async {
      await open(tester, size: const Size(700, 600));
      await click(tester, cell('A1'));

      for (var step = 0; step < 8; step++) {
        await press(tester, LogicalKeyboardKey.tab);
      }
      expect(editReference('Responsable:1'), findsOne);
      final window = Offset.zero & const Size(700, 600);
      final last = tester.getRect(cell('I1'));
      expect(window.left <= last.left && last.right <= window.right, isTrue);

      for (var step = 0; step < 8; step++) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(editReference('Tâche:1'), findsOne);
      // With the row numbers, which scroll with the table.
      expect(tester.getRect(rowNumber(1)).left, greaterThanOrEqualTo(0));
    }, variant: desktop);

    testWidgets('vers le bas', (tester) async {
      for (var added = 0; added < 37; added++) {
        await book.service.addRow(book.tasks.id);
      }
      await open(tester, size: const Size(1600, 600));
      await click(tester, cell('A1'));

      for (var step = 0; step < 35; step++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }

      expect(editReference('Tâche:36'), findsOne);
      expect(cell('A36').hitTestable(), findsOne);
    }, variant: desktop);
  });
}
