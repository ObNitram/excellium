import 'package:excellium_app/features/grid/cell_range.dart';
import 'package:excellium_app/features/grid/cell_view.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// The dot at the bottom right corner of the selection, dragged to fill cells
/// with its values or with the series they start, as in a spreadsheet.
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async {
    book = await Workbook.create();
    // Empty rows below the three of the seed, to fill.
    for (var index = 0; index < 4; index++) {
      await book.service.addRow(book.tasks.id);
    }
  });
  tearDown(() => book.store.close());

  Future<void> openTasks(WidgetTester tester) async {
    container = await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, String from, String to) async {
    final gesture = await tester.startGesture(
      tester.getCenter(cell(from)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(tester.getCenter(cell(to)));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, String reference) async {
    await tester.tap(cell(reference), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<TestGesture> grabHandle(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(FillHandle)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    return gesture;
  }

  Future<void> fillTo(WidgetTester tester, String reference) async {
    final gesture = await grabHandle(tester);
    await gesture.moveTo(tester.getCenter(cell(reference)));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> undo(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Finder cellViewOf(String reference) =>
      find.ancestor(of: cell(reference), matching: find.byType(CellView));

  testWidgets('la poignée est centrée sur le coin bas droit de la '
      'sélection', (tester) async {
    await openTasks(tester);
    await drag(tester, 'A1', 'B2');

    final handle = tester.getCenter(find.byType(FillHandle));
    final corner = tester.getBottomRight(cellViewOf('B2'));
    expect(handle.dx, moreOrLessEquals(corner.dx, epsilon: 1.5));
    expect(handle.dy, moreOrLessEquals(corner.dy, epsilon: 1.5));
  });

  testWidgets('pas de poignée sur une colonne entière', (tester) async {
    await openTasks(tester);
    await tester.tap(find.text('Budget').first);
    await tester.pumpAndSettle();

    expect(find.byType(FillHandle), findsNothing);
  });

  testWidgets('vers le bas, une suite de nombres se poursuit ; la recopie '
      'rejoint la sélection, et Ctrl+Z l\'annule d\'un coup', (tester) async {
    await openTasks(tester);
    await drag(tester, 'B1', 'B2');
    await fillTo(tester, 'B5');

    expect(await book.cell(2, 'Budget'), const NumberValue(500));
    expect(await book.cell(3, 'Budget'), const NumberValue(150));
    expect(await book.cell(4, 'Budget'), const NumberValue(-200));
    expect(await book.cell(5, 'Budget'), isNull);
    final rows = await book.rows();
    final selection = container.read(selectionProvider)! as CellRangeSelected;
    expect(selection.anchor.rowId, rows[0].id);
    expect(selection.extent.rowId, rows[4].id);
    expect(container.read(fillPreviewProvider), isNull);
    expect(
      container.read(workbookServiceProvider).history.done.last.label,
      'Recopie dans 3 cellules',
    );

    await undo(tester);

    expect(await book.cell(2, 'Budget'), const NumberValue(600));
    expect(await book.cell(3, 'Budget'), isNull);
    expect(await book.cell(4, 'Budget'), isNull);
  });

  testWidgets('vers le haut, la suite remonte', (tester) async {
    await openTasks(tester);
    await drag(tester, 'B2', 'B3');
    await fillTo(tester, 'B1');

    expect(await book.cell(0, 'Budget'), const NumberValue(1100));
  });

  testWidgets('une case seule se recopie', (tester) async {
    await openTasks(tester);
    await click(tester, 'A1');
    await fillTo(tester, 'A4');

    expect(await book.cell(1, 'Tâche'), const TextValue('Maquette'));
    expect(await book.cell(2, 'Tâche'), const TextValue('Maquette'));
    expect(await book.cell(3, 'Tâche'), const TextValue('Maquette'));
    expect(await book.cell(4, 'Tâche'), isNull);
  });

  testWidgets('une date seule avance d\'un jour par case', (tester) async {
    await openTasks(tester);
    await click(tester, 'F1');
    await fillTo(tester, 'F3');

    expect(await book.cell(1, 'Échéance'), DateValue(2026, 12, 5));
    expect(await book.cell(2, 'Échéance'), DateValue(2026, 12, 6));
  });

  testWidgets('vers la droite, une valeur prend le type de chaque colonne, '
      'et passe celles où elle n\'a pas de sens', (tester) async {
    await openTasks(tester);
    await click(tester, 'A3');
    await fillTo(tester, 'C3');

    expect(await book.cell(2, 'Budget'), const NumberValue(600));
    expect(
      await book.cell(2, 'Statut'),
      CategoryValue.single('Atelier client'),
    );
    expect((await book.column('Statut')).options, contains('Atelier client'));
  });

  testWidgets('pendant le glisser, les cases à remplir sont encadrées', (
    tester,
  ) async {
    await openTasks(tester);
    await click(tester, 'B1');
    final gesture = await grabHandle(tester);
    await gesture.moveTo(tester.getCenter(cell('B3')));
    await tester.pump();

    expect(container.read(fillPreviewProvider), isNotNull);
    final lastFilled = tester.widget<CellView>(cellViewOf('B3'));
    expect(lastFilled.fillPreviewLines?.right, isNotNull);
    expect(lastFilled.fillPreviewLines?.bottom, isNotNull);
    expect(tester.widget<CellView>(cellViewOf('B4')).fillPreviewLines, isNull);
    expect(await book.cell(2, 'Budget'), const NumberValue(600));

    await gesture.up();
    await tester.pumpAndSettle();

    expect(container.read(fillPreviewProvider), isNull);
    expect(tester.widget<CellView>(cellViewOf('B3')).fillPreviewLines, isNull);
  });

  testWidgets('le texte tapé et pas encore validé est enregistré et '
      'recopié', (tester) async {
    await openTasks(tester);
    await click(tester, 'A1');
    await tester.enterText(cellField('A1'), 'Nouveau');
    await tester.pump();
    await fillTo(tester, 'A2');

    expect(await book.cell(0, 'Tâche'), const TextValue('Nouveau'));
    expect(await book.cell(1, 'Tâche'), const TextValue('Nouveau'));
  });
}
