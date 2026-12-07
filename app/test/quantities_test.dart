import 'package:excellium_app/features/grid/cell_format.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// "Budget" (1200, 850, 600) is the Quantity column of most cases.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  final panel = find.byKey(const Key('popover-panel'));
  final unitPanelTitle = find.text('UNITÉ DE LA COLONNE');
  // The panel of the units is built under the Quantité item: the menu is an
  // ancestor of its title too.
  final unitPanel = find.ancestor(of: unitPanelTitle, matching: panel).first;
  final quantityItem = find.byKey(const Key('quantity-type-item'));
  // Likewise, the menu is an ancestor of the types.
  final typesPanel = find.ancestor(of: quantityItem, matching: panel).first;
  final menuPanel = find.ancestor(
    of: find.byKey(const Key('column-type')),
    matching: panel,
  );
  Finder unitChip(QuantityUnit unit) =>
      find.byKey(Key('quantity-unit-${unit.name}'));
  bool unitShowsAsPicked(WidgetTester tester, QuantityUnit unit) => tester
      .widget<Semantics>(
        find.descendant(
          of: unitChip(unit),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected != null,
          ),
        ),
      )
      .properties
      .selected!;

  Future<void> openTasks(WidgetTester tester, {Size? size}) async {
    if (size == null) {
      await pumpApp(tester, book.store);
    } else {
      await pumpApp(tester, book.store, size: size);
    }
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  /// Before the application is shown.
  Future<void> budgetIn(QuantityUnit? unit) async {
    await book.service.changeColumnType(
      await book.column('Budget'),
      ColumnType.quantity,
    );
    if (unit != null) {
      await book.service.setQuantityUnit(await book.column('Budget'), unit);
    }
  }

  Future<List<CellValue?>> valuesOf(String columnName) async {
    final column = await book.column(columnName);
    return [for (final row in await book.rows()) row[column.id]];
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// The types, open beside the column menu.
  Future<void> openTypes(WidgetTester tester, String columnName) async {
    await openColumnMenu(tester, columnName);
    await tap(tester, find.textContaining('Type : ', findRichText: true));
  }

  Future<void> type(WidgetTester tester, String reference, String text) async {
    await tester.tap(cell(reference));
    await tester.pumpAndSettle();
    await tester.enterText(cellField(reference), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> hover(WidgetTester tester, Finder target) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(target));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  group('affichage', () {
    test('le nombre est suivi du symbole de l\'unité', () {
      expect(
        formatAmount(1200, quantityUnit: QuantityUnit.kilogram),
        '1\u00a0200\u00a0kg',
      );
      expect(
        formatCell(
          const NumberValue(2.5),
          ColumnType.quantity,
          quantityUnit: QuantityUnit.squareMeter,
        ),
        '2,5\u00a0m²',
      );
      // A unit remembered by a column that is no longer a Quantity column is
      // not shown.
      expect(
        formatCell(
          const NumberValue(3),
          ColumnType.number,
          quantityUnit: QuantityUnit.meter,
        ),
        '3',
      );
    });

    testWidgets('dans la grille et dans le type de la colonne', (tester) async {
      await budgetIn(QuantityUnit.kilogram);
      await openTasks(tester);

      expect(
        find.descendant(
          of: cell('B1'),
          matching: find.text('1\u00a0200\u00a0kg'),
        ),
        findsOne,
      );
      await openColumnMenu(tester, 'Budget');
      expect(
        find.textContaining('Quantité (kg)', findRichText: true),
        findsOne,
      );
      expect(find.text('Minimum (kg)'), findsOne);
      expect(find.text('Maximum (kg)'), findsOne);
    });
  });

  group('saisie', () {
    testWidgets('une autre unité est convertie dans celle de la colonne', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.meter);
      await openTasks(tester);

      await type(tester, 'B1', '3 km');
      await type(tester, 'B2', '25 cm');
      await type(tester, 'B3', '12,5');

      expect(await valuesOf('Budget'), const [
        NumberValue(3000),
        NumberValue(0.25),
        NumberValue(12.5),
      ]);
    });

    testWidgets('une unité d\'une autre grandeur est refusée', (tester) async {
      await budgetIn(QuantityUnit.meter);
      await openTasks(tester);

      await type(tester, 'B1', '5 kg');

      expect(
        find.text(
          'Cette unité n\'est pas une unité de longueur : la colonne est en m.',
        ),
        findsOne,
      );
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    });

    testWidgets('ce qui n\'est pas une quantité est refusé, avec un exemple', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.meter);
      await openTasks(tester);

      await type(tester, 'B1', 'douze');

      expect(
        find.text(
          'Saisissez un nombre, seul ou suivi d\'une unité de longueur, par '
          'exemple 12,5 ou 3 mm.',
        ),
        findsOne,
      );
    });

    testWidgets('les unités de comptage ne se convertissent pas', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.piece);
      await openTasks(tester);

      await type(tester, 'B1', '3 sacs');

      expect(
        find.text(
          'Les unités de comptage ne se convertissent pas entre elles : '
          'saisissez le nombre de pce seul.',
        ),
        findsOne,
      );
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    });

    testWidgets('sans unité choisie, une unité est refusée', (tester) async {
      await budgetIn(null);
      await openTasks(tester);

      await type(tester, 'B1', '3 km');

      expect(
        find.text(
          'La colonne n\'a pas encore d\'unité : choisissez-la, ou saisissez '
          'le nombre seul.',
        ),
        findsOne,
      );
    });
  });

  group('Quantité dans la liste des types', () {
    testWidgets('ouvre les unités à côté des types, sans changer encore le '
        'type', (tester) async {
      await openTasks(tester);
      await openTypes(tester, 'Budget');

      await tap(tester, quantityItem);

      expect((await book.column('Budget')).type, ColumnType.number);
      // The menu, the types and the units.
      expect(panel, findsNWidgets(3));
      // On the right of the menu of a column on the left of the window, all in
      // view.
      final menu = tester.getRect(menuPanel);
      final types = tester.getRect(typesPanel);
      final units = tester.getRect(unitPanel);
      expect(types.left, greaterThan(menu.right));
      expect(units.left, greaterThan(types.right));
      expect(units.top, menu.top);
    });

    testWidgets('choisir une unité change le type et ferme les panneaux ; '
        'Ctrl+Z rend le type d\'avant d\'un coup', (tester) async {
      await openTasks(tester);
      await openTypes(tester, 'Budget');
      await tap(tester, quantityItem);

      await tap(tester, unitChip(QuantityUnit.kilogram));

      expect(panel, findsNothing);
      final budget = await book.column('Budget');
      expect(budget.type, ColumnType.quantity);
      expect(budget.quantityUnit, QuantityUnit.kilogram);
      expect(await valuesOf('Budget'), const [
        NumberValue(1200),
        NumberValue(850),
        NumberValue(600),
      ]);

      await tester.tap(find.byTooltip('Annuler (Ctrl+Z)'));
      await tester.pumpAndSettle();
      expect((await book.column('Budget')).type, ColumnType.number);
    });

    testWidgets('changer d\'unité convertit les valeurs ; Ctrl+Z les rend', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.kilogram);
      await openTasks(tester);
      await openTypes(tester, 'Budget');
      expect(
        find.descendant(of: quantityItem, matching: find.text('kg')),
        findsOne,
      );

      await tap(tester, quantityItem);
      await tap(tester, unitChip(QuantityUnit.tonne));

      expect(await valuesOf('Budget'), const [
        NumberValue(1.2),
        NumberValue(0.85),
        NumberValue(0.6),
      ]);
      await tester.tap(find.byTooltip('Annuler (Ctrl+Z)'));
      await tester.pumpAndSettle();
      expect((await book.column('Budget')).quantityUnit, QuantityUnit.kilogram);
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    });

    testWidgets('sur une colonne déjà Quantité, le clic ouvre puis ferme les '
        'unités', (tester) async {
      await budgetIn(QuantityUnit.kilogram);
      await openTasks(tester);
      await openTypes(tester, 'Budget');

      await tap(tester, quantityItem);
      expect(unitPanelTitle, findsOne);

      await tap(tester, quantityItem);
      expect(unitPanelTitle, findsNothing);
      // The menu and the types.
      expect(panel, findsNWidgets(2));
    });

    testWidgets('Échap ferme les unités, ni les types ni le menu', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.kilogram);
      await openTasks(tester);
      await openTypes(tester, 'Budget');
      await tap(tester, quantityItem);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(unitPanelTitle, findsNothing);
      expect(typesPanel, findsOne);
      expect(menuPanel, findsOne);
    });

    testWidgets('près du bord droit de la fenêtre, les types s\'ouvrent à '
        'gauche du menu, et les unités à gauche des types', (tester) async {
      // The units would fit on the right of the types, but there they would
      // cover the menu.
      await openTasks(tester, size: const Size(1376, 1000));
      await openTypes(tester, 'Avancement');

      await tap(tester, quantityItem);

      final menu = tester.getRect(menuPanel);
      final types = tester.getRect(typesPanel);
      final units = tester.getRect(unitPanel);
      expect(types.right, lessThan(menu.left));
      expect(units.right, lessThan(types.left));
      expect(units.top, menu.top);
    });

    testWidgets('une valeur d\'une autre grandeur compte parmi celles qui '
        'seraient effacées', (tester) async {
      final task = await book.column('Tâche');
      final rows = await book.rows();
      await book.store.rows.setCell(
        rows[0].id,
        task.id,
        const TextValue('3 km'),
      );
      await book.store.rows.setCell(
        rows[1].id,
        task.id,
        const TextValue('5 kg'),
      );
      await book.store.rows.setCell(rows[2].id, task.id, null);
      await openTasks(tester);
      await openTypes(tester, 'Tâche');

      await tap(tester, quantityItem);
      await tap(tester, unitChip(QuantityUnit.kilometer));
      expect(
        find.textContaining(
          'Une valeur sur 2 ne peut pas être convertie en Quantité (km)',
        ),
        findsOne,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Changer le type'),
        ),
      );
      await tester.pumpAndSettle();

      expect((await book.column('Tâche')).quantityUnit, QuantityUnit.kilometer);
      expect(await valuesOf('Tâche'), const [NumberValue(3), null, null]);
    });

    testWidgets('quand des valeurs seraient perdues, la question vient au '
        'choix de l\'unité ; « Annuler » laisse les unités ouvertes', (
      tester,
    ) async {
      await openTasks(tester);
      await openTypes(tester, 'Tâche');

      await tap(tester, quantityItem);
      expect(find.byType(AlertDialog), findsNothing);

      await tap(tester, unitChip(QuantityUnit.kilogram));
      expect(find.byType(AlertDialog), findsOne);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Annuler'),
        ),
      );
      await tester.pumpAndSettle();
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(unitPanelTitle, findsOne);

      await tap(tester, unitChip(QuantityUnit.kilogram));
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Changer le type'),
        ),
      );
      await tester.pumpAndSettle();

      final task = await book.column('Tâche');
      expect(task.type, ColumnType.quantity);
      expect(task.quantityUnit, QuantityUnit.kilogram);
      expect(await valuesOf('Tâche'), const [null, null, null]);
      expect(panel, findsNothing);
    });
  });

  group('sélecteur d\'unité', () {
    testWidgets('une colonne qui n\'est pas encore Quantité n\'a pas d\'unité '
        'choisie, pas même celle dont elle se souvient', (tester) async {
      await budgetIn(QuantityUnit.kilogram);
      await book.service.changeColumnType(
        await book.column('Budget'),
        ColumnType.number,
      );
      await openTasks(tester);
      await openTypes(tester, 'Budget');
      await tap(tester, quantityItem);

      expect(unitShowsAsPicked(tester, QuantityUnit.kilogram), isFalse);

      await tap(tester, unitChip(QuantityUnit.kilogram));
      await openTypes(tester, 'Budget');
      await tap(tester, quantityItem);
      expect(unitShowsAsPicked(tester, QuantityUnit.kilogram), isTrue);
    });

    testWidgets('une section par grandeur, les unités courantes d\'abord', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.kilogram);
      await openTasks(tester);
      await openTypes(tester, 'Budget');
      await tap(tester, quantityItem);

      for (final label in [
        'Comptage',
        'Masse',
        'Volume',
        'Longueur',
        'Surface',
        'Température',
        'Vitesse',
        'Énergie',
        'Puissance',
        'Pression',
        'Données',
      ]) {
        expect(
          find.descendant(of: unitPanel, matching: find.text(label)),
          findsOne,
          reason: label,
        );
      }
      expect(unitChip(QuantityUnit.kilometer), findsOne);
      expect(unitChip(QuantityUnit.hectometer), findsNothing);

      await tap(tester, find.byKey(const Key('quantity-other-units-length')));
      expect(unitChip(QuantityUnit.hectometer), findsOne);
      expect(unitChip(QuantityUnit.mile), findsOne);

      await tap(tester, find.byKey(const Key('quantity-other-units-length')));
      expect(unitChip(QuantityUnit.hectometer), findsNothing);
    });

    testWidgets('une unité peu courante est montrée, sa section dépliée', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.hectometer);
      await openTasks(tester);
      await openTypes(tester, 'Budget');
      await tap(tester, quantityItem);

      expect(unitChip(QuantityUnit.hectometer), findsOne);
      expect(find.text('Moins'), findsOne);
    });

    testWidgets('le nom complet d\'une unité s\'affiche au survol', (
      tester,
    ) async {
      await budgetIn(QuantityUnit.kilogram);
      await openTasks(tester);
      await openTypes(tester, 'Budget');
      await tap(tester, quantityItem);

      await hover(tester, unitChip(QuantityUnit.tonne));

      expect(find.text('tonne'), findsOne);
    });
  });

  group('bouton d\'unité de la barre d\'édition', () {
    final unitButton = find.byKey(const Key('quantity-unit-button'));

    testWidgets('montre l\'unité et la change', (tester) async {
      await budgetIn(QuantityUnit.kilogram);
      await openTasks(tester);
      await tester.tap(cell('B1'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: unitButton, matching: find.text('kg')),
        findsOne,
      );
      await tap(tester, unitButton);
      await tap(tester, unitChip(QuantityUnit.gram));

      expect(panel, findsNothing);
      expect((await book.column('Budget')).quantityUnit, QuantityUnit.gram);
      expect(await book.cell(0, 'Budget'), const NumberValue(1200000));
    });

    testWidgets('invite à choisir une unité tant qu\'il n\'y en a pas', (
      tester,
    ) async {
      await budgetIn(null);
      await openTasks(tester);
      await tester.tap(cell('B1'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: unitButton, matching: find.text('Unité')),
        findsOne,
      );
    });

    testWidgets('n\'apparaît que pour une quantité', (tester) async {
      await openTasks(tester);
      await tester.tap(cell('B1'));
      await tester.pumpAndSettle();

      expect(unitButton, findsNothing);
    });
  });
}
