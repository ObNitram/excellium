import 'package:excellium_app/features/columns/column_header.dart';
import 'package:excellium_app/features/grid/cell_view.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_app/shared/pixel_lines.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Selecting several rows or columns with Ctrl+click and Shift+click, and what
/// applies to all of them at once: deletion, hiding, type.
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

  /// The name in the header, rather than the same name in the edit bar.
  Finder header(String name) =>
      find.descendant(of: find.byType(ColumnHeader), matching: find.text(name));

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> clickHolding(
    WidgetTester tester,
    LogicalKeyboardKey key,
    Finder target,
  ) async {
    await tester.sendKeyDownEvent(key);
    await tester.tap(target);
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> ctrlClick(WidgetTester tester, Finder target) =>
      clickHolding(tester, LogicalKeyboardKey.controlLeft, target);

  Future<void> shiftClick(WidgetTester tester, Finder target) =>
      clickHolding(tester, LogicalKeyboardKey.shiftLeft, target);

  Future<void> rightClick(WidgetTester tester, Finder target) async {
    await tester.tap(
      target,
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapInPanel(WidgetTester tester, String text) async {
    await tester.ensureVisible(inPanel(text));
    await tester.pumpAndSettle();
    await tester.tap(inPanel(text));
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester, [String action = 'Supprimer']) =>
      click(tester, find.widgetWithText(FilledButton, action));

  Future<void> undo(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  bool tinted(WidgetTester tester, String reference) => tester
      .widget<CellView>(
        find.ancestor(of: cell(reference), matching: find.byType(CellView)),
      )
      .inSelectedColumnOrRow;

  Future<List<String>> taskTitles() async => [
    for (final row in await book.rows())
      (row[(await book.column('Tâche')).id] as TextValue?)?.text ?? '',
  ];

  Future<List<String>> columnNames() async => [
    for (final column in await book.columns()) column.name,
  ];

  group('sélection de lignes', () {
    testWidgets('Ctrl+clic ajoute une ligne à la sélection, puis l\'en '
        'retire', (tester) async {
      await openTasks(tester);
      await click(tester, rowNumber(1));

      await ctrlClick(tester, rowNumber(3));

      expect(editReference('2 lignes'), findsOne);
      expect(find.textContaining('Lignes entières sélectionnées'), findsOne);
      expect(tinted(tester, 'A1'), isTrue);
      expect(tinted(tester, 'A2'), isFalse);
      expect(tinted(tester, 'A3'), isTrue);

      await ctrlClick(tester, rowNumber(3));

      expect(editReference('Ligne 1'), findsOne);
      expect(tinted(tester, 'A3'), isFalse);
    });

    testWidgets('Maj+clic sélectionne les lignes jusqu\'à celle cliquée', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, rowNumber(3));

      await shiftClick(tester, rowNumber(1));

      expect(editReference('3 lignes'), findsOne);
      for (final reference in ['A1', 'A2', 'A3']) {
        expect(tinted(tester, reference), isTrue, reason: reference);
      }
    });

    testWidgets('Maj+clic part de la ligne de la cellule sélectionnée', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, cell('B2'));

      await shiftClick(tester, rowNumber(3));

      expect(editReference('2 lignes'), findsOne);
      expect(tinted(tester, 'A1'), isFalse);
      expect(tinted(tester, 'A2'), isTrue);
      expect(tinted(tester, 'A3'), isTrue);
    });

    testWidgets('des lignes voisines sélectionnées ont un seul cadre', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, rowNumber(1));
      await shiftClick(tester, rowNumber(2));

      Edges frameOf(int number) => tester
          .widget<Lined>(
            find
                .ancestor(of: rowNumber(number), matching: find.byType(Lined))
                .first,
          )
          .edges
          .last;

      expect(frameOf(1), selectionFrameOpenOn(bottom: true));
      expect(frameOf(2), selectionFrameOpenOn(top: true));
    });
  });

  group('sélection de colonnes', () {
    testWidgets('Ctrl+clic et Maj+clic sur les en-têtes', (tester) async {
      await openTasks(tester);
      await click(tester, header('Budget'));

      await ctrlClick(tester, header('Validé'));

      expect(editReference('2 colonnes'), findsOne);
      expect(tinted(tester, 'B1'), isTrue);
      expect(tinted(tester, 'C1'), isFalse);
      expect(tinted(tester, 'E1'), isTrue);

      await shiftClick(tester, header('Statut'));

      // From Validé, clicked last without Shift.
      expect(editReference('3 colonnes'), findsOne);
      expect(tinted(tester, 'B1'), isFalse);
      for (final reference in ['C1', 'D1', 'E1']) {
        expect(tinted(tester, reference), isTrue, reason: reference);
      }
      // A style cannot be set on several columns at once.
      expect(
        find.text(
          'Sélectionnez une cellule ou une colonne pour régler son style.',
        ),
        findsOne,
      );
    });

    testWidgets('deux Ctrl+clics rapprochés ne renomment pas la colonne', (
      tester,
    ) async {
      await openTasks(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(header('Budget'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(header('Budget'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.byType(NameField), findsNothing);
    });
  });

  group('supprimer plusieurs lignes', () {
    testWidgets('par le clic droit sur l\'une d\'elles, puis Ctrl+Z les rend '
        'toutes', (tester) async {
      await openTasks(tester);
      await click(tester, rowNumber(1));
      await ctrlClick(tester, rowNumber(3));

      await openRowMenu(tester, 3);
      await tapInPanel(tester, 'Supprimer les 2 lignes');

      expect(find.text('Supprimer les 2 lignes ?'), findsOne);
      expect(
        find.text(
          'Lignes 1 et 3. Leurs 17 valeurs seront supprimées. Ctrl+Z annule '
          'la suppression.',
        ),
        findsOne,
      );
      await confirm(tester);

      expect(await taskTitles(), ['Import CSV']);
      expect(find.byKey(const Key('edit-reference')), findsNothing);

      await undo(tester);
      expect(await taskTitles(), ['Maquette', 'Import CSV', 'Atelier client']);
    });

    testWidgets('le clic droit sur une ligne hors de la sélection ne vise '
        'qu\'elle', (tester) async {
      await openTasks(tester);
      await click(tester, rowNumber(1));
      await ctrlClick(tester, rowNumber(2));

      await openRowMenu(tester, 3);

      expect(inPanel('Supprimer la ligne 3'), findsOne);
      expect(inPanel('Supprimer les 2 lignes'), findsNothing);
    });

    testWidgets('une suite de lignes est annoncée comme un intervalle', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, rowNumber(1));
      await shiftClick(tester, rowNumber(3));

      await openRowMenu(tester, 2);
      await tapInPanel(tester, 'Supprimer les 3 lignes');

      expect(find.textContaining('Lignes 1 à 3.'), findsOne);
    });

    testWidgets('des lignes vides se suppriment sans confirmation', (
      tester,
    ) async {
      await book.store.rows.addRow(book.tasks.id);
      await book.store.rows.addRow(book.tasks.id);
      await openTasks(tester);
      await click(tester, rowNumber(4));
      await shiftClick(tester, rowNumber(5));

      await openRowMenu(tester, 5);
      await tapInPanel(tester, 'Supprimer les 2 lignes');

      expect(find.byType(AlertDialog), findsNothing);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('par Édition › Supprimer les lignes', (tester) async {
      await openTasks(tester);
      await click(tester, rowNumber(2));
      await ctrlClick(tester, rowNumber(3));

      await click(tester, find.text('Édition'));
      await tapInPanel(tester, 'Supprimer les 2 lignes');
      await confirm(tester);

      expect(await taskTitles(), ['Maquette']);
    });
  });

  group('menu de plusieurs colonnes', () {
    Future<void> selectBudgetAndStatus(WidgetTester tester) async {
      await click(tester, header('Budget'));
      await ctrlClick(tester, header('Statut'));
    }

    final typeSection = find.textContaining(
      'Type des colonnes : ',
      findRichText: true,
    );

    testWidgets('n\'offre que Masquer, Type et Supprimer, par le clic droit '
        'comme par la flèche', (tester) async {
      await openTasks(tester);
      await selectBudgetAndStatus(tester);

      for (final open in [
        () => rightClick(tester, header('Statut')),
        () => openColumnMenu(tester, 'Budget'),
      ]) {
        await open();

        expect(inPanel('Masquer les 2 colonnes'), findsOne);
        expect(typeSection, findsOne);
        expect(inPanel('Supprimer les 2 colonnes'), findsOne);
        for (final missing in [
          'Croissant',
          'Renommer',
          'Masquer la colonne',
          'Regrouper par cette colonne',
        ]) {
          expect(inPanel(missing), findsNothing, reason: missing);
        }
        await closePanel(tester);
      }
    });

    testWidgets('une colonne hors de la sélection garde son menu complet', (
      tester,
    ) async {
      await openTasks(tester);
      await selectBudgetAndStatus(tester);

      await openColumnMenu(tester, 'Tâche');

      expect(inPanel('Renommer'), findsOne);
      expect(inPanel('Masquer la colonne'), findsOne);
      expect(inPanel('Supprimer la colonne'), findsOne);
      expect(typeSection, findsNothing);
    });

    testWidgets('Masquer les colonnes les sort de la vue et vide la '
        'sélection', (tester) async {
      await openTasks(tester);
      await selectBudgetAndStatus(tester);
      final budget = await book.column('Budget');
      final status = await book.column('Statut');

      await rightClick(tester, header('Statut'));
      await tapInPanel(tester, 'Masquer les 2 colonnes');

      expect(container.read(viewSpecProvider(book.tasks.id)).hiddenColumnIds, {
        budget.id,
        status.id,
      });
      expect(header('Budget'), findsNothing);
      expect(header('Statut'), findsNothing);
      expect(find.byKey(const Key('edit-reference')), findsNothing);
    });

    testWidgets('Supprimer les colonnes, d\'une seule confirmation, puis '
        'Ctrl+Z les rend', (tester) async {
      await openTasks(tester);
      await selectBudgetAndStatus(tester);

      await rightClick(tester, header('Statut'));
      await tapInPanel(tester, 'Supprimer les 2 colonnes');

      expect(find.text('Supprimer les 2 colonnes ?'), findsOne);
      expect(
        find.text(
          'Colonnes « Budget » et « Statut ». Les 6 valeurs qu\'elles '
          'contiennent seront supprimées. Ctrl+Z annule la suppression.',
        ),
        findsOne,
      );
      await confirm(tester);

      expect(await columnNames(), isNot(contains('Budget')));
      expect(await columnNames(), isNot(contains('Statut')));
      expect(header('Budget'), findsNothing);

      await undo(tester);
      expect(await columnNames(), Workbook.titles);
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    });

    testWidgets('Édition › Supprimer les colonnes ; pas toutes', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, header('Tâche'));
      await shiftClick(tester, header('Responsable'));

      await click(tester, find.text('Édition'));
      await tapInPanel(tester, 'Supprimer les 9 colonnes');

      expect(find.byType(AlertDialog), findsNothing);
      expect(await columnNames(), Workbook.titles);

      await closePanel(tester);
      await click(tester, header('Budget'));
      await ctrlClick(tester, header('Statut'));
      await click(tester, find.text('Édition'));
      await tapInPanel(tester, 'Supprimer les 2 colonnes');
      await confirm(tester);

      expect(await book.columns(), hasLength(7));
    });

    testWidgets('Type des colonnes : un type pour toutes, d\'une seule '
        'confirmation, que Ctrl+Z annule d\'un coup', (tester) async {
      await openTasks(tester);
      await click(tester, header('Tâche'));
      await ctrlClick(tester, header('Budget'));

      await rightClick(tester, header('Budget'));
      expect(
        find.textContaining('Plusieurs types', findRichText: true),
        findsOne,
      );
      await click(tester, typeSection);
      await tapInPanel(tester, 'Nombre');

      expect(find.text('Changer le type des 2 colonnes en Nombre ?'), findsOne);
      expect(
        find.textContaining(
          '3 valeurs sur 6 ne peuvent pas être converties en Nombre',
        ),
        findsOne,
      );
      await confirm(tester, 'Changer le type');

      expect((await book.column('Tâche')).type, ColumnType.number);
      expect((await book.column('Budget')).type, ColumnType.number);
      expect(await book.cell(0, 'Tâche'), isNull);
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));

      await undo(tester);
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
    });

    testWidgets('Type des colonnes : Quantité, puis une unité pour toutes', (
      tester,
    ) async {
      await openTasks(tester);
      await click(tester, header('Budget'));
      await ctrlClick(tester, header('Avancement'));

      await rightClick(tester, header('Budget'));
      await click(tester, typeSection);
      final quantityItem = find.byKey(const Key('quantity-type-item'));
      await tester.ensureVisible(quantityItem);
      await click(tester, quantityItem);

      expect(find.text('UNITÉ DES COLONNES'), findsOne);
      final meter = find.byKey(const Key('quantity-unit-meter'));
      await tester.ensureVisible(meter);
      await click(tester, meter);

      for (final name in ['Budget', 'Avancement']) {
        final column = await book.column(name);
        expect(column.type, ColumnType.quantity, reason: name);
        expect(column.quantityUnit, QuantityUnit.meter, reason: name);
      }
    });

    testWidgets('Type des colonnes : Quantité, quand l\'une l\'est déjà, '
        'l\'unité choisie vaut pour toutes, et Ctrl+Z annule le tout d\'un '
        'coup', (tester) async {
      await book.service.changeColumnType(
        await book.column('Budget'),
        ColumnType.quantity,
      );
      await book.service.setQuantityUnit(
        await book.column('Budget'),
        QuantityUnit.kilometer,
      );
      await openTasks(tester);
      await click(tester, header('Budget'));
      await ctrlClick(tester, header('Avancement'));

      await rightClick(tester, header('Budget'));
      await click(tester, typeSection);
      final quantityItem = find.byKey(const Key('quantity-type-item'));
      await tester.ensureVisible(quantityItem);
      await click(tester, quantityItem);
      final meter = find.byKey(const Key('quantity-unit-meter'));
      await tester.ensureVisible(meter);
      await click(tester, meter);

      expect((await book.column('Budget')).quantityUnit, QuantityUnit.meter);
      expect(await book.cell(0, 'Budget'), const NumberValue(1200000));
      final progress = await book.column('Avancement');
      expect(progress.type, ColumnType.quantity);
      expect(progress.quantityUnit, QuantityUnit.meter);

      await undo(tester);
      expect(
        (await book.column('Budget')).quantityUnit,
        QuantityUnit.kilometer,
      );
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
      expect((await book.column('Avancement')).type, ColumnType.percent);
    });

    testWidgets('Type des colonnes : Référence, puis une relation et une '
        'feuille liée pour toutes', (tester) async {
      for (final name in ['Lien 1', 'Lien 2']) {
        final added = await book.service.addColumn(book.tasks.id);
        await book.service.renameColumn(added, name);
      }
      await openTasks(tester);
      await tester.ensureVisible(header('Lien 2'));
      await click(tester, header('Lien 1'));
      await ctrlClick(tester, header('Lien 2'));

      await rightClick(tester, header('Lien 2'));
      await click(tester, typeSection);
      await tapInPanel(tester, 'Référence');
      expect(find.text('LIAISON DES COLONNES'), findsOne);
      // The relation waits for the sheet: the columns are not references yet.
      await tapInPanel(tester, 'n – n');
      expect((await book.column('Lien 1')).type, ColumnType.text);
      await tapInPanel(tester, 'Équipe');

      for (final name in ['Lien 1', 'Lien 2']) {
        expect((await book.column(name)).type, ColumnType.reference);
        final config = (await book.column(name)).reference;
        expect(config?.targetSheetId, book.team.id, reason: name);
        expect(config?.cardinality, Cardinality.many, reason: name);
      }
    });
  });
}
