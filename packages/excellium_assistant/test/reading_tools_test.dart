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

    test('donne les catégories de chaque colonne de catégories', () {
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
          '6 h 30 min',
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

    group('nombre de lignes', () {
      late Sheet big;
      late ColumnDef number;

      /// Every row holds its own number, except the second one, left empty.
      Future<void> fill(int rowCount) async {
        big = await book.service.createSheet(
          name: 'Grande',
          columnCount: 1,
          rowCount: rowCount,
        );
        await book.service.changeColumnType(
          (await book.columns(big)).single,
          ColumnType.number,
        );
        number = (await book.columns(big)).single;
        for (final row in await book.rows(big)) {
          if (row.position == 1) continue;
          await book.store.rows.setCell(
            row.id,
            number.id,
            NumberValue(row.position + 1),
          );
        }
      }

      Future<Map<String, Object?>> read([
        Map<String, Object?> input = const {},
      ]) => book.run('read_rows', {'sheet_id': big.id.value, ...input});

      List<Object?> numbers(Map<String, Object?> output) => [
        for (final row in output['rows']! as List) (row as Map)['row'],
      ];

      test('50 par défaut, et de quoi lire la suite', () async {
        await fill(120);

        final first = await read();
        expect(numbers(first), [1, for (var row = 3; row <= 51; row++) row]);
        expect(first['next_row'], 52);
        expect(first['row_count'], 120);

        final second = await read({'first_row': first['next_row']});
        expect(numbers(second), [for (var row = 52; row <= 101; row++) row]);
        expect(second['next_row'], 102);

        final last = await read({'first_row': second['next_row']});
        expect(numbers(last), [for (var row = 102; row <= 120; row++) row]);
        expect(last.containsKey('next_row'), isFalse);
      });

      test('une feuille de 50 lignes remplies se lit d\'un coup', () async {
        await fill(51);

        final output = await read();

        expect(numbers(output), hasLength(50));
        expect(output.containsKey('next_row'), isFalse);
      });

      test('plus à la demande, sans dépasser 500', () async {
        await fill(503);

        expect(numbers(await read({'max_rows': 80})), hasLength(80));
        final most = await read({'max_rows': 10000});
        expect(numbers(most), hasLength(500));
        expect(most['next_row'], 502);
      });

      test('au moins une ligne', () async {
        await fill(3);

        expect(numbers(await read({'max_rows': 0})), [1]);
      });

      test('la description donne au modèle les deux limites', () {
        final schema = book.tool('read_rows').inputSchema;
        final description =
            ((schema['properties']! as Map)['max_rows'] as Map)['description'];

        expect(description, contains('Defaults to 50'));
        expect(description, contains('highest value is 500'));
      });

      group('dans la vue', () {
        test('dit combien de lignes de la vue manquent, et par où '
            'continuer', () async {
          await fill(120);
          book.views[big.id] = ViewSpec(
            query: RowQuery(sort: SortSpec(number.id, ascending: false)),
          );

          final first = await read({'only_rows_in_view': true});
          expect(numbers(first), [for (var row = 120; row > 70; row--) row]);
          expect(first['rows_not_returned'], 69);
          expect(first['next_skip_rows'], 50);
          expect(first.containsKey('next_row'), isFalse);

          final all = await read({'only_rows_in_view': true, 'max_rows': 119});
          expect(numbers(all), hasLength(119));
          expect(all.containsKey('rows_not_returned'), isFalse);
          expect(all.containsKey('next_skip_rows'), isFalse);
        });

        /// Follows "next_skip_rows" to the end.
        Future<List<List<Object?>>> readOn([
          Map<String, Object?> input = const {},
        ]) async {
          final parts = <List<Object?>>[];
          Object? skipRows;
          do {
            final output = await read({
              'only_rows_in_view': true,
              'skip_rows': ?skipRows,
              ...input,
            });
            parts.add(numbers(output));
            skipRows = output['next_skip_rows'];
          } while (skipRows != null && parts.length < 20);
          return parts;
        }

        test('se lit jusqu\'au bout, dans l\'ordre de la vue, sans trou ni '
            'doublon', () async {
          await fill(120);
          book.views[big.id] = ViewSpec(
            query: RowQuery(sort: SortSpec(number.id, ascending: false)),
          );

          final parts = await readOn();

          expect(parts.map((part) => part.length), [50, 50, 19]);
          expect(parts.expand((part) => part), [
            for (var row = 120; row >= 1; row--)
              if (row != 2) row,
          ]);
        });

        test('au-delà de 500 lignes aussi, que max_rows ne peut pas '
            'atteindre', () async {
          await fill(621);

          final parts = await readOn({'max_rows': 500});

          expect(parts.map((part) => part.length), [500, 120]);
          expect(parts.expand((part) => part), [
            1,
            for (var row = 3; row <= 621; row++) row,
          ]);
        });

        test('ne saute que des lignes que le filtre laisse passer', () async {
          await fill(120);
          book.views[big.id] = ViewSpec(
            query: RowQuery(filters: {number.id: const NumberRange(min: 61)}),
          );

          final rest = await read({'only_rows_in_view': true, 'skip_rows': 50});

          expect(numbers(rest), [for (var row = 111; row <= 120; row++) row]);
          expect(rest.containsKey('next_skip_rows'), isFalse);
        });

        test('compte les lignes vides dans ce qui est sauté seulement si elles '
            'sont demandées', () async {
          await fill(4);

          Future<List<Object?>> skipOne({required bool withEmptyRows}) async =>
              numbers(
                await read({
                  'only_rows_in_view': true,
                  'skip_rows': 1,
                  'include_empty_rows': withEmptyRows,
                }),
              );

          expect(await skipOne(withEmptyRows: false), [3, 4]);
          expect(await skipOne(withEmptyRows: true), [2, 3, 4]);
        });

        test('sauter toutes les lignes, ou plus, ne rend rien', () async {
          await fill(20);

          for (final skipRows in [19, 1000]) {
            final output = await read({
              'only_rows_in_view': true,
              'skip_rows': skipRows,
            });
            expect(numbers(output), isEmpty);
            expect(output.containsKey('rows_not_returned'), isFalse);
            expect(output.containsKey('next_skip_rows'), isFalse);
          }
        });

        test('un nombre négatif ne saute rien', () async {
          await fill(5);

          final output = await read({
            'only_rows_in_view': true,
            'skip_rows': -3,
            'max_rows': 2,
          });

          expect(numbers(output), [1, 3]);
          expect(output['next_skip_rows'], 2);
        });

        test('ce qui n\'est pas un nombre est refusé', () async {
          await fill(3);

          expect(
            await book.rejection('read_rows', {
              'sheet_id': big.id.value,
              'only_rows_in_view': true,
              'skip_rows': 'dix',
            }),
            '"skip_rows" must be a whole number.',
          );
        });

        test('ne compte que les lignes que le filtre laisse passer', () async {
          await fill(120);
          book.views[big.id] = ViewSpec(
            query: RowQuery(filters: {number.id: const NumberRange(min: 61)}),
          );

          final output = await read({'only_rows_in_view': true});

          expect(numbers(output), [for (var row = 61; row <= 110; row++) row]);
          expect(output['rows_not_returned'], 10);
        });

        test('compte les lignes vides seulement si elles sont '
            'demandées', () async {
          await fill(60);

          Future<Object?> notReturned({required bool withEmptyRows}) async =>
              (await read({
                'only_rows_in_view': true,
                'include_empty_rows': withEmptyRows,
              }))['rows_not_returned'];

          expect(await notReturned(withEmptyRows: false), 9);
          expect(await notReturned(withEmptyRows: true), 10);
        });

        test('rien à signaler quand tout est rendu', () async {
          await fill(20);

          final output = await read({'only_rows_in_view': true});

          expect(output.containsKey('rows_not_returned'), isFalse);
        });
      });

      test('hors de la vue, skip_rows est ignoré', () async {
        await fill(5);

        expect(numbers(await read({'skip_rows': 2})), [1, 3, 4, 5]);
      });

      test(
        'la description ne renvoie plus à un max_rows plus élevé, sans effet '
        'à partir de 500',
        () {
          final description = book.tool('read_rows').description;

          expect(description, isNot(contains('higher "max_rows"')));
          expect(description, contains('"next_skip_rows"'));
        },
      );

      test('hors de la vue, les lignes manquantes se signalent par '
          'next_row seulement', () async {
        await fill(120);

        expect((await read()).containsKey('rows_not_returned'), isFalse);
      });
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
            {'label': 'Durée', 'value': '13 h 30 min'},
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
