import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/grid/columns_in_view.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The rows of the grid only build the cells of the columns in view, and
/// about one more on each side.
void main() {
  group('colonnes en vue', () {
    /// Ten columns of 100 pixels, from the left of the table.
    final edges = [for (var edge = 0.0; edge <= 1000; edge += 100) edge];

    test('celles à l\'écran et celles à moins d\'une colonne de lui', () {
      final inView = ColumnsInView.among(
        edges,
        scrollOffset: 350,
        viewportWidth: 300,
      );

      // The view goes from 350 to 650, its margin from 230 to 770.
      expect((inView.first, inView.last), (2, 7));
      expect(inView.contains(1), isFalse);
      expect(inView.contains(8), isFalse);
    });

    test('au début et à la fin de la table', () {
      final atTheStart = ColumnsInView.among(
        edges,
        scrollOffset: 0,
        viewportWidth: 300,
      );
      final atTheEnd = ColumnsInView.among(
        edges,
        scrollOffset: 700,
        viewportWidth: 300,
      );

      expect((atTheStart.first, atTheStart.last), (0, 4));
      expect((atTheEnd.first, atTheEnd.last), (5, 9));
    });

    test('aucune dans une feuille sans colonne', () {
      final inView = ColumnsInView.among(
        const [46],
        scrollOffset: 0,
        viewportWidth: 1000,
      );

      expect(inView.contains(0), isFalse);
    });
  });

  group('grille de trente colonnes', () {
    late Workbook book;

    setUp(() async {
      book = await Workbook.create();
      // "Tâches" has nine columns: A to I, then J to AD.
      for (var added = 0; added < 21; added++) {
        await book.service.addColumn(book.tasks.id);
      }
    });
    tearDown(() => book.store.close());

    /// Shows about seven of the thirty columns.
    const window = Size(1000, 800);
    final linux = TargetPlatformVariant.only(TargetPlatform.linux);
    final firstColumnLeft = AppSizes.rowHeaderWidth;
    const columnWidth = ColumnDef.defaultWidth;

    Future<ProviderContainer> openTasks(
      WidgetTester tester, {
      Size size = window,
    }) async {
      final container = await pumpApp(tester, book.store, size: size);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      return container;
    }

    Future<void> scrollSideways(WidgetTester tester, double dx) async {
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(const Offset(500, 300)));
      await tester.sendEventToBinding(pointer.scroll(Offset(dx, 0)));
      await tester.pumpAndSettle();
    }

    Future<void> scrollToTheEnd(WidgetTester tester) =>
        scrollSideways(tester, 5000);

    Future<void> scrollToTheStart(WidgetTester tester) =>
        scrollSideways(tester, -5000);

    bool inWindow(WidgetTester tester, Finder target, Size size) {
      final rect = tester.getRect(target);
      return rect.left >= 0 && rect.right <= size.width;
    }

    /// The row numbers are always built, and scroll sideways with the table.
    double tableLeft(WidgetTester tester) => tester.getRect(rowNumber(1)).left;

    testWidgets('une cellule lointaine n\'est construite qu\'une fois en vue', (
      tester,
    ) async {
      await openTasks(tester);
      expect(cell('E1'), findsOne);
      expect(cell('Z1'), findsNothing);
      expect(cell('AD1'), findsNothing);

      await scrollToTheEnd(tester);
      expect(cell('AD1'), findsOne);
      expect(inWindow(tester, cell('AD1'), window), isTrue);
      expect(cell('A1'), findsNothing);

      await scrollToTheStart(tester);
      expect(cell('A1'), findsOne);
      expect(cell('AD1'), findsNothing);
    }, variant: linux);

    testWidgets(
      'la cellule en cours de saisie garde son champ et le clavier hors de vue',
      (tester) async {
        await openTasks(tester);
        await tester.tap(cell('A1'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        tester.testTextInput.enterText('Loin');
        await tester.pump();

        await scrollToTheEnd(tester);
        expect(cell('B1'), findsNothing);
        expect(cellField('A1'), findsOne);
        final field = tester.widget<TextField>(cellField('A1'));
        expect(field.focusNode!.hasFocus, isTrue);

        tester.testTextInput.enterText('Loin des yeux');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(await book.cell(0, 'Tâche'), const TextValue('Loin des yeux'));
      },
      variant: linux,
    );

    testWidgets('une fenêtre élargie construit les colonnes qu\'elle montre', (
      tester,
    ) async {
      await openTasks(tester);
      expect(cell('P1'), findsNothing);

      const widerWindow = Size(2400, 800);
      tester.view.physicalSize = widerWindow;
      await tester.pumpAndSettle();
      expect(cell('P1'), findsOne);
      expect(inWindow(tester, cell('P1'), widerWindow), isTrue);
    }, variant: linux);

    testWidgets('supprimer les colonnes en vue, défilée jusqu\'au bout, montre celles qui '
        'restent à leur place', (tester) async {
      await openTasks(tester);
      await scrollToTheEnd(tester);

      final columns = await book.columns();
      for (final column in columns.skip(10)) {
        await tester.runAsync(() => book.service.deleteColumn(column));
      }
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();

      // The table narrowed under the view: it still scrolls a little.
      expect(tableLeft(tester), lessThan(0));
      for (var index = 0; index < 10; index++) {
        final letter = String.fromCharCode('A'.codeUnitAt(0) + index);
        final left = tableLeft(tester) + firstColumnLeft + columnWidth * index;
        if (left + columnWidth <= 0 || left >= window.width) continue;
        expect(cell('${letter}1'), findsOne, reason: '$letter à $left');
        expect(tester.getRect(cell('${letter}1')).left, left);
      }
    }, variant: linux);

    testWidgets('un en-tête de groupe construit les opérations en vue', (
      tester,
    ) async {
      final container = await openTasks(tester);
      final statut = await book.column('Statut');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setGroupBy(statut.id);
      await tester.pumpAndSettle();
      Finder calc(String column) => find.bySemanticsLabel(
        RegExp('^Opération du groupe En cours, colonne $column'),
      );

      expect(calc('Budget'), findsOne);
      expect(calc('AD'), findsNothing);
      // Budget is the second column: the first lies under the group label.
      expect(
        tester.getRect(calc('Budget')).left,
        firstColumnLeft + columnWidth,
      );

      await scrollToTheEnd(tester);
      expect(calc('Budget'), findsNothing);
      expect(calc('AD'), findsOne);
      expect(
        tester.getRect(calc('AD')).left,
        tableLeft(tester) + firstColumnLeft + columnWidth * 29,
      );
    }, variant: linux);
  });
}
