import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Changing the type of a column from its menu asks for confirmation when
/// values would be lost. The edit bar and the schema, which show the same list
/// of types, have their own cases in their test files.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  final panel = find.byKey(const Key('popover-panel'));
  final question = find.byType(AlertDialog);
  const undoHint = 'Ctrl+Z annule le changement.';

  Future<void> openTasks(WidgetTester tester) async {
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  /// The list of types is long: it is scrolled within the panel.
  Future<void> clickInPanel(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> chooseType(
    WidgetTester tester,
    String columnName,
    String typeLabel,
  ) async {
    await openColumnMenu(tester, columnName);
    await clickInPanel(tester, find.textContaining('Type : '));
    await clickInPanel(tester, inPanel(typeLabel));
  }

  Future<void> answer(WidgetTester tester, String buttonLabel) async {
    await tester.tap(
      find.descendant(of: question, matching: find.text(buttonLabel)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> fill(String columnName, List<CellValue?> values) async {
    final column = await book.column(columnName);
    for (final (index, row) in (await book.rows()).indexed) {
      await book.store.rows.setCell(row.id, column.id, values[index]);
    }
  }

  Future<List<CellValue?>> valuesOf(String columnName) async {
    final column = await book.column(columnName);
    return [for (final row in await book.rows()) row[column.id]];
  }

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

  const tasksAsText = [
    TextValue('Maquette'),
    TextValue('Import CSV'),
    TextValue('Atelier client'),
  ];

  group('des valeurs seraient effacées', () {
    testWidgets('la question est posée, et rien ne change avant la réponse', (
      tester,
    ) async {
      await openTasks(tester);
      await chooseType(tester, 'Tâche', 'Nombre');

      expect(
        find.descendant(
          of: question,
          matching: find.text('Changer le type de « Tâche » en Nombre ?'),
        ),
        findsOne,
      );
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(await valuesOf('Tâche'), tasksAsText);
      expect(canUndo(tester), isFalse);
    });

    testWidgets('« Annuler » garde le type et les valeurs, et laisse la liste '
        'ouverte pour en choisir un autre', (tester) async {
      await openTasks(tester);
      await chooseType(tester, 'Tâche', 'Nombre');
      await answer(tester, 'Annuler');

      expect(question, findsNothing);
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(await valuesOf('Tâche'), tasksAsText);
      expect(canUndo(tester), isFalse);

      // The menu, and the types beside it.
      expect(panel, findsNWidgets(2));
      await clickInPanel(tester, inPanel('Catégorie unique'));
      expect(question, findsNothing);
      expect((await book.column('Tâche')).type, ColumnType.singleCategory);
    });

    testWidgets('« Changer le type » efface les valeurs et referme le menu ; '
        'annuler les rend', (tester) async {
      await openTasks(tester);
      await chooseType(tester, 'Tâche', 'Nombre');
      await answer(tester, 'Changer le type');

      expect(question, findsNothing);
      expect(panel, findsNothing);
      expect((await book.column('Tâche')).type, ColumnType.number);
      expect(await valuesOf('Tâche'), [null, null, null]);

      await tester.tap(find.byTooltip('Annuler (Ctrl+Z)'));
      await tester.pumpAndSettle();
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(await valuesOf('Tâche'), tasksAsText);
      expect(canUndo(tester), isFalse);
    });

    testWidgets('un clic à côté de la question ne change rien', (tester) async {
      await openTasks(tester);
      await chooseType(tester, 'Tâche', 'Nombre');

      await tester.tapAt(const Offset(1590, 990));
      await tester.pumpAndSettle();

      expect(question, findsNothing);
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(await valuesOf('Tâche'), tasksAsText);
    });

    testWidgets('les valeurs qui se convertissent sont gardées, les autres '
        'effacées', (tester) async {
      await fill('Tâche', const [
        TextValue('12'),
        TextValue('abc'),
        TextValue('7,5'),
      ]);
      await openTasks(tester);
      await chooseType(tester, 'Tâche', 'Nombre');
      await answer(tester, 'Changer le type');

      expect(await valuesOf('Tâche'), const [
        NumberValue(12),
        null,
        NumberValue(7.5),
      ]);
    });

    testWidgets('de Catégorie multiple à Catégorie unique, chaque cellule '
        'garde sa première catégorie', (tester) async {
      await openTasks(tester);
      await chooseType(tester, 'Étiquettes', 'Catégorie unique');
      await answer(tester, 'Changer le type');

      expect(await valuesOf('Étiquettes'), [
        CategoryValue.single('Design'),
        CategoryValue.single('Technique'),
        CategoryValue.single('Client'),
      ]);
    });
  });

  group('rien ne serait perdu : le type change sans question', () {
    Future<void> expectChangedWithoutQuestion(
      WidgetTester tester,
      String columnName,
      String typeLabel,
      ColumnType type,
    ) async {
      await openTasks(tester);
      await chooseType(tester, columnName, typeLabel);

      expect(question, findsNothing);
      expect(panel, findsNothing);
      expect((await book.column(columnName)).type, type);
    }

    testWidgets('un filtre de la vue affichée qui ne s\'applique plus au '
        'nouveau type part, et les lignes qu\'il masquait réapparaissent', (
      tester,
    ) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();
      final statut = await book.column('Statut');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(statut.id, CategoryAnyOf(['En cours']));
      await tester.pumpAndSettle();
      expect(find.text('Import CSV'), findsNothing);

      await chooseType(tester, 'Statut', 'Texte');

      expect((await book.column('Statut')).type, ColumnType.text);
      expect(
        container.read(viewSpecProvider(book.tasks.id)).query.filters,
        isEmpty,
      );
      expect(find.text('Maquette'), findsOne);
      expect(find.text('Import CSV'), findsOne);
    });

    testWidgets('des nombres deviennent du texte', (tester) async {
      await expectChangedWithoutQuestion(
        tester,
        'Budget',
        'Texte',
        ColumnType.text,
      );
      expect(await valuesOf('Budget'), const [
        TextValue('1200'),
        TextValue('850'),
        TextValue('600'),
      ]);
    });

    testWidgets('des textes qui sont tous des nombres deviennent des nombres', (
      tester,
    ) async {
      await fill('Tâche', const [
        TextValue('12'),
        TextValue('1 200'),
        TextValue('7,5'),
      ]);
      await expectChangedWithoutQuestion(
        tester,
        'Tâche',
        'Nombre',
        ColumnType.number,
      );
      expect(await valuesOf('Tâche'), const [
        NumberValue(12),
        NumberValue(1200),
        NumberValue(7.5),
      ]);
    });

    testWidgets('une colonne vide prend n\'importe quel type', (tester) async {
      await fill('Tâche', const [null, null, null]);
      await expectChangedWithoutQuestion(
        tester,
        'Tâche',
        'Date',
        ColumnType.date,
      );
    });

    testWidgets('des catégories uniques tiennent dans Catégorie multiple', (
      tester,
    ) async {
      await expectChangedWithoutQuestion(
        tester,
        'Statut',
        'Catégorie multiple',
        ColumnType.multiCategory,
      );
    });
  });

  group('le message annonce ce qui sera perdu', () {
    final cases =
        <
          ({
            String name,
            String column,
            List<CellValue?>? values,
            String type,
            String message,
          })
        >[
          (
            name: 'toutes les valeurs',
            column: 'Tâche',
            values: null,
            type: 'Nombre',
            message:
                'Aucune des 3 valeurs de la colonne ne peut être convertie en '
                'Nombre : elles seront effacées.',
          ),
          (
            name: 'la seule valeur, les cases vides ne comptant pas',
            column: 'Tâche',
            values: const [null, TextValue('Import CSV'), null],
            type: 'Date',
            message:
                'La valeur de la colonne ne peut pas être convertie en Date : '
                'elle sera effacée.',
          ),
          (
            name: 'une valeur parmi d\'autres',
            column: 'Tâche',
            values: const [TextValue('12'), TextValue('abc'), TextValue('7,5')],
            type: 'Nombre',
            message:
                'Une valeur sur 3 ne peut pas être convertie en Nombre : elle '
                'sera effacée.',
          ),
          (
            name: 'plusieurs valeurs parmi d\'autres',
            column: 'Tâche',
            values: const [TextValue('12'), TextValue('abc'), TextValue('def')],
            type: 'Nombre',
            message:
                '2 valeurs sur 3 ne peuvent pas être converties en Nombre : '
                'elles seront effacées.',
          ),
          (
            name: 'les valeurs saisies d\'une colonne qui devient Formule',
            column: 'Budget',
            values: null,
            type: 'Formule',
            message:
                'Une colonne Formule calcule ses valeurs : les 3 valeurs '
                'saisies seront effacées.',
          ),
          (
            name: 'la seule valeur saisie d\'une colonne qui devient Formule',
            column: 'Budget',
            values: const [null, null, NumberValue(600)],
            type: 'Formule',
            message:
                'Une colonne Formule calcule ses valeurs : la valeur saisie '
                'sera effacée.',
          ),
          (
            name: 'une cellule à plusieurs catégories',
            column: 'Étiquettes',
            values: null,
            type: 'Catégorie unique',
            message:
                'Une cellule contient plusieurs catégories : seule la '
                'première sera gardée.',
          ),
          (
            name: 'plusieurs cellules à plusieurs catégories',
            column: 'Étiquettes',
            values: [
              CategoryValue(const ['Design', 'Urgent']),
              CategoryValue(const ['Technique', 'Client']),
              CategoryValue.single('Client'),
            ],
            type: 'Catégorie unique',
            message:
                '2 cellules contiennent plusieurs catégories : seule la '
                'première sera gardée.',
          ),
        ];

    for (final lost in cases) {
      testWidgets(lost.name, (tester) async {
        final values = lost.values;
        if (values != null) await fill(lost.column, values);
        await openTasks(tester);
        await chooseType(tester, lost.column, lost.type);

        expect(
          find.descendant(
            of: question,
            matching: find.text('${lost.message} $undoHint'),
          ),
          findsOne,
        );
      });
    }
  });
}
