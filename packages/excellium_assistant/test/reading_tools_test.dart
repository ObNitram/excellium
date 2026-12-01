import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  group('get_workbook_structure', () {
    late List<Map<String, Object?>> sheets;

    setUp(() async {
      final output = await book.run('get_workbook_structure');
      sheets = (output['sheets']! as List).cast();
    });

    Map<String, Object?> columnNamed(String name) =>
        (sheets[1]['columns']! as List).cast<Map<String, Object?>>().firstWhere(
          (column) => column['name'] == name,
        );

    test('liste les feuilles dans l\'ordre des onglets, avec leurs '
        'lignes', () {
      expect(sheets.map((sheet) => sheet['name']), ['Équipe', 'Tâches']);
      expect(sheets[0]['id'], book.team.id.value);
      expect(sheets[0]['row_count'], 3);
      expect(sheets[0]['filled_row_count'], 3);
      expect(sheets[1]['row_count'], 5);
      expect(sheets[1]['filled_row_count'], 3);
    });

    test('signale la feuille que l\'utilisateur regarde', () {
      expect(sheets[0]['shown_to_user'], isFalse);
      expect(sheets[1]['shown_to_user'], isTrue);
    });

    test('décrit chaque colonne : identifiant, lettre, nom et type', () async {
      final columns = (sheets[1]['columns']! as List)
          .cast<Map<String, Object?>>();
      expect(columns.map((c) => c['name']), TestWorkbook.taskColumnNames);
      expect(columns.map((c) => c['letter']).take(3), ['A', 'B', 'C']);
      expect(columns.map((c) => c['type']), [
        'text',
        'number',
        'single_category',
        'multi_category',
        'boolean',
        'date',
        'duration',
        'percent',
        'reference',
        'formula',
      ]);
      expect(columns.first['id'], await book.columnId('Tâche'));
    });

    test('donne les catégories définies puis celles trouvées dans les '
        'cellules', () {
      expect(columnNamed('Statut')['categories'], [
        'À faire',
        'En cours',
        'Terminé',
      ]);
      expect(columnNamed('Étiquettes')['categories'], [
        'Design',
        'Urgent',
        'Technique',
        'Client',
      ]);
      expect(columnNamed('Tâche').containsKey('categories'), isFalse);
    });

    test('donne la formule d\'une colonne Formule et la feuille liée d\'une '
        'colonne Référence', () {
      expect(columnNamed('Double')['formula'], 'Budget × 2');
      expect(columnNamed('Responsable')['linked_sheet_id'], book.team.id.value);
      expect(columnNamed('Responsable')['several_rows_per_cell'], isFalse);
    });

    test('une colonne sans nom porte sa lettre', () async {
      await book.service.addColumn(book.team.id);
      final output = await book.run('get_workbook_structure');
      final teamColumns =
          ((output['sheets']! as List).first as Map)['columns'] as List;
      expect((teamColumns.last as Map)['name'], 'C');
    });
  });

  group('read_rows', () {
    Future<List<Map<String, Object?>>> readRows([
      Map<String, Object?> input = const {},
    ]) async {
      final output = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
        ...input,
      });
      return (output['rows']! as List).cast();
    }

    test('rend chaque valeur dans la forme de son type', () async {
      final rows = await readRows();

      expect(rows.first, {
        'row': 1,
        'values': [
          'Maquette',
          1200,
          'En cours',
          ['Design', 'Urgent'],
          true,
          '2026-12-04',
          '6:30',
          60,
          [
            {'row': 1, 'label': 'Camille Martin'},
          ],
          2400,
        ],
      });
    });

    test('garde les décimales et rend null pour une cellule vide', () async {
      final rows = await readRows();

      final importCsv = rows[1]['values']! as List;
      expect(importCsv[1], 850.5);
      expect(importCsv[4], isNull);
      expect(importCsv[9], 1701);
      expect((rows[2]['values']! as List)[8], isNull);
    });

    test('nomme les colonnes dans l\'ordre des valeurs', () async {
      final output = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
      });

      final columns = (output['columns']! as List).cast<Map<String, Object?>>();
      expect(columns.map((c) => c['name']), TestWorkbook.taskColumnNames);
      expect(columns[1], {
        'id': await book.columnId('Budget'),
        'name': 'Budget',
        'type': 'number',
      });
      expect(output['sheet_name'], 'Tâches');
      expect(output['row_count'], 5);
    });

    test('laisse de côté les lignes vides, sauf demande', () async {
      expect((await readRows()).map((row) => row['row']), [1, 2, 3]);

      final all = await readRows({'include_empty_rows': true});
      expect(all.map((row) => row['row']), [1, 2, 3, 4, 5]);
      expect(all.last['values'], List<Object?>.filled(10, null));
    });

    test('lit par morceaux : next_row dit où reprendre', () async {
      final first = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
        'max_rows': 2,
      });
      expect((first['rows']! as List).map((row) => (row as Map)['row']), [
        1,
        2,
      ]);
      expect(first['next_row'], 3);

      final rest = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
        'first_row': first['next_row'],
        'max_rows': 2,
      });
      expect((rest['rows']! as List).map((row) => (row as Map)['row']), [3]);
      expect(rest.containsKey('next_row'), isFalse);
    });

    test('avec only_rows_in_view, ne rend que les lignes de la vue, dans son '
        'ordre', () async {
      final budget = await book.column('Budget');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(
          sort: SortSpec(budget.id, ascending: false),
          filters: {budget.id: const NumberRange(min: 700)},
        ),
      );

      final shown = await readRows({'only_rows_in_view': true});
      expect(shown.map((row) => row['row']), [1, 2]);

      // Without the option, the view does not matter.
      expect((await readRows()).map((row) => row['row']), [1, 2, 3]);
    });

    test('une vue triée sur une colonne Formule suit les valeurs '
        'calculées', () async {
      final double = await book.column('Double');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(sort: SortSpec(double.id)),
      );

      final shown = await readRows({'only_rows_in_view': true});
      expect(shown.map((row) => row['row']), [3, 2, 1]);
    });

    test('une vue triée sur une colonne Référence suit les libellés des '
        'lignes liées', () async {
      final responsable = await book.column('Responsable');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(sort: SortSpec(responsable.id, ascending: false)),
      );

      // Hugo Petit, then Camille Martin; the row without anyone comes last.
      final shown = await readRows({'only_rows_in_view': true});
      expect(shown.map((row) => row['row']), [2, 1, 3]);
    });

    test('une case de calcul en erreur, ou qui ne donne pas une seule '
        'valeur, n\'a pas de résultat', () async {
      final budget = await book.column('Budget');
      await book.service.setCalcCell(budget, 0, '=Somme(Inconnue)');
      await book.service.setCalcCell(budget, 1, '=Budget × 2');

      final output = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
      });

      expect(
        [
          for (final calcCell in output['calc_cells']! as List)
            (calcCell as Map)['result'],
        ],
        [null, null],
      );
    });

    test('rend les cases de calcul avec leur résultat', () async {
      final budget = await book.column('Budget');
      await book.service.setCalcCell(budget, 0, '=Somme(Budget)');
      await book.service.setCalcCell(budget, 1, 'Total');
      await book.service.setCalcCell(
        await book.column('Durée'),
        0,
        '=Somme(Budget; Durée)',
      );

      final output = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
      });

      expect(output['calc_cells'], [
        {
          'column_id': budget.id.value,
          'line': 1,
          'content': '=Somme(Budget)',
          'result': 2650.5,
        },
        {
          'column_id': budget.id.value,
          'line': 2,
          'content': 'Total',
          'result': 'Total',
        },
        {
          'column_id': await book.columnId('Durée'),
          'line': 1,
          'content': '=Somme(Budget; Durée)',
          'result': [
            {'label': 'Budget', 'value': 2650.5},
            {'label': 'Durée', 'value': '13:30'},
          ],
        },
      ]);
    });

    test('une colonne Formule en erreur ne rend aucune valeur', () async {
      await book.service.setFormula(await book.column('Double'), 'Inconnue');

      final rows = await readRows();
      expect((rows.first['values']! as List).last, isNull);
    });

    test(
      'refuse une feuille inconnue en renvoyant vers la structure',
      () async {
        expect(
          await book.rejection('read_rows', {'sheet_id': 'nope'}),
          allOf(
            contains('No sheet has the identifier "nope"'),
            contains('get_workbook_structure'),
          ),
        );
      },
    );

    test('refuse un appel sans feuille', () async {
      expect(await book.rejection('read_rows'), '"sheet_id" is required.');
    });
  });
}
