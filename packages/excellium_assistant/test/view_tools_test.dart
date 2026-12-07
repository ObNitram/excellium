import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  ViewSpec tasksView() => book.view(book.tasks.id);

  Future<Map<String, Object?>> filter(
    String columnName,
    Map<String, Object?> criterion,
  ) async => book.run('filter_rows', {
    'sheet_id': book.tasks.id.value,
    'column_id': await book.columnId(columnName),
    ...criterion,
  });

  group('sort_rows', () {
    test('trie la vue sans toucher au classeur', () async {
      final budget = await book.column('Budget');

      final output = await book.run('sort_rows', {
        'sheet_id': book.tasks.id.value,
        'column_id': budget.id.value,
        'descending': true,
      });

      expect(tasksView().query.sort, SortSpec(budget.id, ascending: false));
      expect((output['view']! as Map)['sort'], {
        'column_id': budget.id.value,
        'descending': true,
      });
      expect(await book.columnTexts('Tâche'), [
        'Maquette',
        'Import CSV',
        'Atelier client',
        '',
        '',
      ]);
      expect(book.service.history.canUndo, isFalse);
    });

    test('croissant par défaut', () async {
      final budget = await book.column('Budget');
      await book.run('sort_rows', {
        'sheet_id': book.tasks.id.value,
        'column_id': budget.id.value,
      });

      expect(tasksView().query.sort, SortSpec(budget.id));
    });

    test('sans colonne, retire le tri et garde les filtres', () async {
      final budget = await book.column('Budget');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(
          sort: SortSpec(budget.id),
          filters: {budget.id: const NumberRange(min: 700)},
        ),
      );

      await book.run('sort_rows', {'sheet_id': book.tasks.id.value});

      expect(tasksView().query.sort, isNull);
      expect(tasksView().query.filters, {
        budget.id: const NumberRange(min: 700),
      });
    });

    test('refuse une colonne d\'une autre feuille', () async {
      expect(
        await book.rejection('sort_rows', {
          'sheet_id': book.tasks.id.value,
          'column_id': await book.columnId('Nom', book.team),
        }),
        contains('Sheet "Tâches" has no column with the identifier'),
      );
      expect(tasksView(), ViewSpec.full);
    });
  });

  group('filter_rows', () {
    test('texte : contient', () async {
      final output = await filter('Tâche', {'contains': 'a'});

      expect(tasksView().query.filters.values.single, const TextContains('a'));
      expect(output['shown_row_count'], 2);
      expect(output['filled_row_count'], 3);
    });

    test('nombre : bornes incluses, l\'une ou l\'autre', () async {
      final output = await filter('Budget', {'min': 600, 'max': '850,5'});

      expect(
        tasksView().query.filters.values.single,
        const NumberRange(min: 600, max: 850.5),
      );
      expect(output['shown_row_count'], 2);

      await filter('Budget', {'max': 700});
      expect(
        tasksView().query.filters.values.single,
        const NumberRange(max: 700),
      );
    });

    test('formule : filtrée sur ses valeurs calculées', () async {
      final output = await filter('Double', {'min': 2000});

      expect(output['shown_row_count'], 1);
    });

    test('date : bornes au format AAAA-MM-JJ', () async {
      final output = await filter('Échéance', {'min': '2026-12-01'});

      expect(
        tasksView().query.filters.values.single,
        DateRange(from: DateValue(2026, 12, 1)),
      );
      expect(output['shown_row_count'], 2);
      expect(((output['view']! as Map)['filters']! as List).single, {
        'column_id': await book.columnId('Échéance'),
        'min': '2026-12-01',
      });
    });

    test('durée : bornes écrites comme une case Durée', () async {
      final output = await filter('Durée', {'min': '3:30', 'max': '6:30'});

      expect(
        tasksView().query.filters.values.single,
        const DurationRange(
          min: Duration(hours: 3, minutes: 30),
          max: Duration(hours: 6, minutes: 30),
        ),
      );
      expect(output['shown_row_count'], 2);
      expect(((output['view']! as Map)['filters']! as List).single, {
        'column_id': await book.columnId('Durée'),
        'min': '3 h 30 min',
        'max': '6 h 30 min',
      });
    });

    test('catégories : l\'une de celles données', () async {
      final output = await filter('Statut', {
        'any_of': ['À faire', 'Terminé'],
      });

      expect(
        tasksView().query.filters.values.single,
        CategoryAnyOf(['À faire', 'Terminé']),
      );
      expect(output['shown_row_count'], 2);
    });

    test('booléen : coché ou non', () async {
      expect((await filter('Validé', {'checked': true}))['shown_row_count'], 2);
      expect(
        (await filter('Validé', {'checked': false}))['shown_row_count'],
        1,
      );
      expect(tasksView().query.filters.values.single, const BoolIs(false));
    });

    test('référence : lignes de la feuille liée, par leur numéro', () async {
      final output = await filter('Responsable', {
        'linked_rows': [2],
      });

      final people = await book.rows(book.team);
      expect(
        tasksView().query.filters.values.single,
        ReferenceAnyOf([people[1].id]),
      );
      expect(output['shown_row_count'], 1);
      expect(((output['view']! as Map)['filters']! as List).single, {
        'column_id': await book.columnId('Responsable'),
        'linked_rows': [2],
      });
    });

    test('les filtres de plusieurs colonnes se cumulent', () async {
      await filter('Validé', {'checked': true});
      final output = await filter('Budget', {'min': 1000});

      expect(tasksView().query.filters, hasLength(2));
      expect(output['shown_row_count'], 1);
    });

    test('sans critère, retire le filtre de la colonne et garde les '
        'autres', () async {
      await filter('Validé', {'checked': true});
      await filter('Budget', {'min': 1000});

      final output = await filter('Budget', {});

      expect(tasksView().query.filters.values.single, const BoolIs(true));
      expect(output['shown_row_count'], 2);
    });

    test('garde le tri', () async {
      final budget = await book.column('Budget');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(sort: SortSpec(budget.id)),
      );

      await filter('Validé', {'checked': true});

      expect(tasksView().query.sort, SortSpec(budget.id));
    });

    test('refuse un critère qui ne convient pas au type de la '
        'colonne', () async {
      expect(
        await book.rejection('filter_rows', {
          'sheet_id': book.tasks.id.value,
          'column_id': await book.columnId('Budget'),
          'contains': '12',
        }),
        'Column "Budget" is a number column: filter it with "min" and "max".',
      );
      expect(
        await book.rejection('filter_rows', {
          'sheet_id': book.tasks.id.value,
          'column_id': await book.columnId('Tâche'),
          'min': 1,
        }),
        'Column "Tâche" is a text column: filter it with "contains".',
      );
      expect(tasksView(), ViewSpec.full);
    });

    test('refuse une borne mal écrite', () async {
      expect(
        await book.rejection('filter_rows', {
          'sheet_id': book.tasks.id.value,
          'column_id': await book.columnId('Échéance'),
          'min': 'demain',
        }),
        '"min" of the filter on column "Échéance" must be a date written '
        '"YYYY-MM-DD".',
      );
    });

    test('refuse une ligne liée qui n\'existe pas', () async {
      expect(
        await book.rejection('filter_rows', {
          'sheet_id': book.tasks.id.value,
          'column_id': await book.columnId('Responsable'),
          'linked_rows': [7],
        }),
        'The sheet linked to column "Responsable" has no row 7.',
      );
    });
  });

  group('group_rows', () {
    test('regroupe par une colonne Catégorie ou Référence', () async {
      final statut = await book.column('Statut');

      final output = await book.run('group_rows', {
        'sheet_id': book.tasks.id.value,
        'column_id': statut.id.value,
      });

      expect(tasksView().groupBy, statut.id);
      expect((output['view']! as Map)['group_by_column_id'], statut.id.value);

      await book.run('group_rows', {
        'sheet_id': book.tasks.id.value,
        'column_id': await book.columnId('Responsable'),
      });
      expect(tasksView().groupBy, (await book.column('Responsable')).id);
    });

    test('sans colonne, retire le regroupement', () async {
      book.views[book.tasks.id] = ViewSpec(
        groupBy: (await book.column('Statut')).id,
      );

      await book.run('group_rows', {'sheet_id': book.tasks.id.value});

      expect(tasksView().groupBy, isNull);
    });

    test('refuse une colonne d\'un autre type', () async {
      expect(
        await book.rejection('group_rows', {
          'sheet_id': book.tasks.id.value,
          'column_id': await book.columnId('Budget'),
        }),
        contains('rows are only grouped by a category or reference column'),
      );
      expect(tasksView().groupBy, isNull);
    });
  });

  group('clear_view', () {
    test('retire tri, filtres, regroupement et colonnes masquées, mais '
        'garde l\'affichage', () async {
      final budget = await book.column('Budget');
      final statut = await book.column('Statut');
      book.views[book.tasks.id] = ViewSpec(
        layout: ViewLayout.kanban(statut.id),
        query: RowQuery(
          sort: SortSpec(budget.id),
          filters: {budget.id: const NumberRange(min: 700)},
        ),
        hiddenColumnIds: [budget.id],
        groupBy: statut.id,
      );

      final output = await book.run('clear_view', {
        'sheet_id': book.tasks.id.value,
      });

      expect(tasksView(), ViewSpec(layout: ViewLayout.kanban(statut.id)));
      expect(output['view'], {
        'layout': 'kanban',
        'sort': null,
        'filters': <Object?>[],
        'group_by_column_id': null,
        'hidden_column_ids': <Object?>[],
      });
      expect(output['shown_row_count'], 3);
    });
  });

  group('save_view', () {
    test('enregistre la vue en cours sous un nom', () async {
      final budget = await book.column('Budget');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(
          sort: SortSpec(budget.id),
          filters: {budget.id: const NumberRange(min: 700)},
        ),
      );

      final output = await book.run('save_view', {
        'sheet_id': book.tasks.id.value,
        'name': 'Gros budgets',
      });

      final saved = (await book.store.views.getViews(book.tasks.id)).single;
      expect(output['view_name'], 'Gros budgets');
      expect(saved.name, 'Gros budgets');
      expect(saved.spec, tasksView().normalized);
    });

    test('sans nom, « Vue N »', () async {
      final output = await book.run('save_view', {
        'sheet_id': book.tasks.id.value,
      });

      expect(output['view_name'], 'Vue 1');
    });
  });
}
