import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/columns/column_header.dart';
import 'package:excellium_app/features/grid/cell_view.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/grid/sheet_grid.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// A range of cells dragged with the mouse, as in a spreadsheet: how it shows,
/// Delete that empties it, and the keyboard that leaves it from its active
/// cell.
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> openTasks(WidgetTester tester) async {
    container = await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, String from, List<String> to) async {
    final gesture = await tester.startGesture(
      tester.getCenter(cell(from)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (final reference in to) {
      await gesture.moveTo(tester.getCenter(cell(reference)));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, String reference) async {
    await tester.tap(cell(reference), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool shift = false,
  }) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
  }

  Future<void> undo(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  CellView cellView(WidgetTester tester, String reference) => tester.widget(
    find.ancestor(of: cell(reference), matching: find.byType(CellView)),
  );

  /// [reference] as the grid names it: `B3` for the second column, third row.
  Future<CellAt> cellAt(String reference) async {
    final rows = await book.rows();
    final columns = await book.columns();
    return (
      rowId: rows[int.parse(reference.substring(1)) - 1].id,
      columnId: columns[reference.codeUnitAt(0) - 'A'.codeUnitAt(0)].id,
    );
  }

  Future<void> expectSelected(String reference) async {
    final (:rowId, :columnId) = await cellAt(reference);
    expect(
      container.read(selectionProvider),
      CellSelected(rowId, columnId),
      reason: reference,
    );
  }

  bool fieldFocused(WidgetTester tester, String reference) =>
      tester.widget<TextField>(cellField(reference)).focusNode!.hasFocus;

  Color? headerColor(WidgetTester tester, String name) => tester
      .widget<Text>(
        find.descendant(
          of: find.byType(ColumnHeader),
          matching: find.text(name),
        ),
      )
      .style
      ?.color;

  Color? rowNumberColor(WidgetTester tester, int number) => tester
      .widget<Text>(
        find.descendant(of: rowNumber(number), matching: find.text('$number')),
      )
      .style
      ?.color;

  group('à la souris', () {
    testWidgets('glisser de B2 à C3 sélectionne la plage : teintée, bordée, '
        'sa case active encadrée, ses en-têtes marqués', (tester) async {
      await openTasks(tester);
      await drag(tester, 'B2', ['B3', 'C3']);

      expect(
        container.read(selectionProvider),
        CellRangeSelected(await cellAt('B2'), await cellAt('C3')),
      );
      for (final reference in ['B2', 'B3', 'C2', 'C3']) {
        expect(
          cellView(tester, reference).inSelectedRange,
          isTrue,
          reason: reference,
        );
      }
      for (final reference in ['A2', 'B1', 'D2', 'A3']) {
        expect(
          cellView(tester, reference).inSelectedRange,
          isFalse,
          reason: reference,
        );
      }
      expect(cellView(tester, 'B2').activeInRange, isTrue);
      expect(cellView(tester, 'C3').activeInRange, isFalse);

      // A cell draws its right and bottom lines: the edges of the range are
      // drawn by its last cells, and by the cells above it and on its left.
      expect(cellView(tester, 'C3').rangeLines?.right, isNotNull);
      expect(cellView(tester, 'C3').rangeLines?.bottom, isNotNull);
      expect(cellView(tester, 'A2').rangeLines?.right, isNotNull);
      expect(cellView(tester, 'B1').rangeLines?.bottom, isNotNull);
      expect(cellView(tester, 'B2').rangeLines?.right, isNull);
      expect(cellView(tester, 'B2').rangeLines?.bottom, isNull);

      expect(headerColor(tester, 'Budget'), AppColors.accent);
      expect(headerColor(tester, 'Statut'), AppColors.accent);
      expect(headerColor(tester, 'Tâche'), isNot(AppColors.accent));
      expect(rowNumberColor(tester, 2), AppColors.accent);
      expect(rowNumberColor(tester, 3), AppColors.accent);
      expect(rowNumberColor(tester, 1), isNot(AppColors.accent));

      expect(find.text('4 cellules'), findsOneWidget);
      expect(cellField('B2'), findsNothing);
    });

    testWidgets('Suppr vide les cellules de la plage, que Ctrl+Z remet d\'un '
        'coup', (tester) async {
      await openTasks(tester);
      await drag(tester, 'A1', ['A2', 'B2']);
      await press(tester, LogicalKeyboardKey.delete);

      expect(await book.cell(0, 'Tâche'), isNull);
      expect(await book.cell(1, 'Tâche'), isNull);
      expect(await book.cell(0, 'Budget'), isNull);
      expect(await book.cell(1, 'Budget'), isNull);
      expect(await book.cell(2, 'Tâche'), const TextValue('Atelier client'));
      expect(await book.cell(0, 'Statut'), isNotNull);

      await undo(tester);

      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
      expect(await book.cell(1, 'Budget'), const NumberValue(850));
      expect(container.read(selectionProvider), isA<CellRangeSelected>());
    });

    testWidgets('Retour arrière vide aussi une plage glissée vers le haut et '
        'la gauche', (tester) async {
      await openTasks(tester);
      await drag(tester, 'C3', ['B2']);
      await press(tester, LogicalKeyboardKey.backspace);

      expect(await book.cell(1, 'Budget'), isNull);
      expect(await book.cell(2, 'Statut'), isNull);
      expect(await book.cell(0, 'Budget'), isNotNull);
      expect(await book.cell(1, 'Tâche'), isNotNull);
    });

    testWidgets('le menu Édition vide les cellules de la plage', (
      tester,
    ) async {
      await openTasks(tester);
      await drag(tester, 'A1', ['B2']);
      await tester.tap(find.text('Édition'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Vider les 4 cellules'));
      await tester.pumpAndSettle();

      expect(await book.cell(0, 'Tâche'), isNull);
      expect(await book.cell(1, 'Budget'), isNull);
    });

    testWidgets('un clic sélectionne toujours la case, prête à la saisie', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, 'A2');

      await expectSelected('A2');
      expect(fieldFocused(tester, 'A2'), isTrue);
    });

    testWidgets('revenir sur la première case la sélectionne seule, prête à '
        'la saisie', (tester) async {
      await openTasks(tester);
      await drag(tester, 'A1', ['B1', 'A1']);

      await expectSelected('A1');
      expect(fieldFocused(tester, 'A1'), isTrue);
    });

    testWidgets('depuis la case sélectionnée, le glisser sélectionne une '
        'plage', (tester) async {
      await openTasks(tester);
      await click(tester, 'A1');
      await drag(tester, 'A1', ['A2']);

      expect(container.read(selectionProvider), isA<CellRangeSelected>());
    });

    testWidgets('en édition du texte, le glisser sélectionne du texte, pas '
        'des cases', (tester) async {
      await openTasks(tester);
      await click(tester, 'A1');
      await click(tester, 'A1');
      await drag(tester, 'A1', ['A2']);

      await expectSelected('A1');
    });

    testWidgets('Maj+clic étend la sélection depuis la case sélectionnée', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, 'A1');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await click(tester, 'C2');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();

      expect(
        container.read(selectionProvider),
        CellRangeSelected(await cellAt('A1'), await cellAt('C2')),
      );
    });

    testWidgets('partir d\'une case à cocher ne la coche pas', (tester) async {
      await openTasks(tester);
      final checkbox = find.descendant(
        of: cell('E2'),
        matching: find.byType(GestureDetector),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(checkbox.first),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(tester.getCenter(cell('E3')));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(container.read(selectionProvider), isA<CellRangeSelected>());
      expect(await book.cell(1, 'Validé'), isNull);
    });

    testWidgets('glisser au-delà du bas fait défiler la grille', (
      tester,
    ) async {
      for (var index = 0; index < 60; index++) {
        await book.service.addRow(book.tasks.id);
      }
      await openTasks(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(cell('A1')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveTo(tester.getCenter(cell('A2')));
      await tester.pump();
      await gesture.moveTo(
        Offset(
          tester.getCenter(cell('A2')).dx,
          tester.getRect(find.byType(SheetGrid)).bottom + 30,
        ),
      );
      for (var frame = 0; frame < 60; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();

      final selection = container.read(selectionProvider)! as CellRangeSelected;
      final rows = await book.rows();
      expect(
        rows.indexWhere((row) => row.id == selection.extent.rowId),
        greaterThan(30),
      );
      expect(cell('A1'), findsNothing);
    });

    testWidgets('une contrainte bloquante : rien n\'est vidé, et un message '
        'le dit', (tester) async {
      await book.service.setColumnConstraints(
        await book.column('Budget'),
        const ColumnConstraints(notEmpty: ConstraintSeverity.error),
      );
      await openTasks(tester);
      await drag(tester, 'A1', ['B2']);
      await press(tester, LogicalKeyboardKey.delete);

      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('le texte tapé dans une case est enregistré quand on '
        'sélectionne une plage ailleurs', (tester) async {
      await openTasks(tester);
      await click(tester, 'A3');
      await tester.enterText(cellField('A3'), 'Nouveau');
      await tester.pump();
      await drag(tester, 'B1', ['C2']);

      expect(await book.cell(2, 'Tâche'), const TextValue('Nouveau'));
    });

    testWidgets('Suppr dans une case en saisie efface du texte, pas la '
        'case', (tester) async {
      await openTasks(tester);
      await click(tester, 'A1');
      await press(tester, LogicalKeyboardKey.delete);

      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
    });
  });

  group('au clavier, depuis la case active de la plage B2:C3', () {
    for (final (name, key, shift, reached) in [
      ('↓', LogicalKeyboardKey.arrowDown, false, 'B3'),
      ('↑', LogicalKeyboardKey.arrowUp, false, 'B1'),
      ('→', LogicalKeyboardKey.arrowRight, false, 'C2'),
      ('←', LogicalKeyboardKey.arrowLeft, false, 'A2'),
      ('Entrée', LogicalKeyboardKey.enter, false, 'B3'),
      ('Maj+Entrée', LogicalKeyboardKey.enter, true, 'B1'),
      ('Tab', LogicalKeyboardKey.tab, false, 'C2'),
      ('Maj+Tab', LogicalKeyboardKey.tab, true, 'A2'),
    ]) {
      testWidgets('$name quitte la plage pour $reached', (tester) async {
        await openTasks(tester);
        await drag(tester, 'B2', ['C3']);
        await press(tester, key, shift: shift);

        await expectSelected(reached);
      });
    }

    testWidgets('la case atteinte prend la saisie, et les flèches '
        'continuent', (tester) async {
      await openTasks(tester);
      await drag(tester, 'A1', ['B2']);
      await press(tester, LogicalKeyboardKey.arrowDown);

      await expectSelected('A2');
      expect(fieldFocused(tester, 'A2'), isTrue);

      await press(tester, LogicalKeyboardKey.arrowDown);
      await expectSelected('A3');
    });

    testWidgets('au bord de la grille, la case active reste seule '
        'sélectionnée', (tester) async {
      await openTasks(tester);
      await drag(tester, 'A1', ['B2']);
      await press(tester, LogicalKeyboardKey.arrowLeft);

      await expectSelected('A1');
      expect(fieldFocused(tester, 'A1'), isTrue);
    });
  });
}
