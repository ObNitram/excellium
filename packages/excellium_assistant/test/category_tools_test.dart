import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// "Statut" holds À faire, En cours and Terminé, one row each; "Étiquettes"
/// holds Design, Urgent, Technique and Client, row 1 having the first two.
void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  Future<List<String>> categoriesOf(String columnName) async =>
      (await book.column(columnName)).options;

  /// The current view of "Tâches", as the user looks at it, filtered on
  /// "Statut".
  Future<ColumnId> filterTasksOnStatus(List<String> categories) async {
    final statusId = (await book.column('Statut')).id;
    book.views[book.tasks.id] = ViewSpec(
      query: RowQuery(filters: {statusId: CategoryAnyOf(categories)}),
    );
    return statusId;
  }

  test('chaque outil de catégories refuse une colonne qui n\'en a pas, sans '
      'rien demander ni changer', () async {
    final budgetId = await book.columnId('Budget');
    final calls = {
      'add_categories': {
        'column_id': budgetId,
        'names': ['Bloqué'],
      },
      'rename_category': {
        'column_id': budgetId,
        'category': 'À faire',
        'new_name': 'À trier',
      },
      'reorder_categories': {'column_id': budgetId, 'categories': <String>[]},
      'delete_category': {'column_id': budgetId, 'category': 'À faire'},
    };
    final budgetBefore = await book.column('Budget');

    for (final MapEntry(key: toolName, value: input) in calls.entries) {
      expect(
        await book.rejection(toolName, input),
        'Column "Budget" is a number column: only single_category and '
        'multi_category columns have categories.',
        reason: toolName,
      );
    }
    expect(book.askedConfirmations, isEmpty);
    expect(await book.column('Budget'), budgetBefore);
    expect(book.service.history.canUndo, isFalse);
  });

  group('add_categories', () {
    test('ajoute les catégories après les autres, dans l\'ordre donné, sans '
        'toucher aux cellules', () async {
      final output = await book.run('add_categories', {
        'column_id': await book.columnId('Statut'),
        'names': [' Bloqué ', 'En attente'],
      });

      expect(output, {
        'column_id': await book.columnId('Statut'),
        'name': 'Statut',
        'categories': [
          'À faire',
          'En cours',
          'Terminé',
          'Bloqué',
          'En attente',
        ],
      });
      expect(await categoriesOf('Statut'), [
        'À faire',
        'En cours',
        'Terminé',
        'Bloqué',
        'En attente',
      ]);
      expect(await book.columnTexts('Statut'), [
        'En cours',
        'À faire',
        'Terminé',
        '',
        '',
      ]);
    });

    test('un nom que la colonne a déjà, ou donné deux fois, n\'est là '
        'qu\'une fois', () async {
      final output = await book.run('add_categories', {
        'column_id': await book.columnId('Statut'),
        'names': ['Terminé', 'Bloqué', 'Bloqué'],
      });

      expect(output['categories'], [
        'À faire',
        'En cours',
        'Terminé',
        'Bloqué',
      ]);
    });

    test('refuse une liste vide ou un nom vide, sans rien ajouter', () async {
      final statusId = await book.columnId('Statut');

      expect(
        await book.rejection('add_categories', {
          'column_id': statusId,
          'names': <String>[],
        }),
        '"names" is empty.',
      );
      expect(
        await book.rejection('add_categories', {
          'column_id': statusId,
          'names': ['Bloqué', '  '],
        }),
        'The name of a category cannot be empty.',
      );
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
    });

    test('s\'annule d\'un coup', () async {
      await book.service.history.group(
        () async => book.run('add_categories', {
          'column_id': await book.columnId('Statut'),
          'names': ['Bloqué', 'En attente'],
        }),
      );

      expect(await book.service.undo(), isTrue);
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
      expect(book.service.history.canUndo, isFalse);
    });
  });

  group('rename_category', () {
    test('la catégorie garde sa place, et les cellules qui la portaient '
        'prennent le nouveau nom', () async {
      final output = await book.run('rename_category', {
        'column_id': await book.columnId('Statut'),
        'category': 'À faire',
        'new_name': ' À trier ',
      });

      expect(output, {
        'column_id': await book.columnId('Statut'),
        'name': 'Statut',
        'categories': ['À trier', 'En cours', 'Terminé'],
      });
      expect(await book.columnTexts('Statut'), [
        'En cours',
        'À trier',
        'Terminé',
        '',
        '',
      ]);
    });

    test('dans une colonne à catégories multiples, les cellules gardent '
        'leurs autres catégories, dans le même ordre', () async {
      await book.run('rename_category', {
        'column_id': await book.columnId('Étiquettes'),
        'category': 'Design',
        'new_name': 'Graphisme',
      });

      expect(await categoriesOf('Étiquettes'), [
        'Graphisme',
        'Urgent',
        'Technique',
        'Client',
      ]);
      expect(
        await book.cell(1, 'Étiquettes'),
        CategoryValue(['Graphisme', 'Urgent']),
      );
    });

    test('le filtre de la vue que l\'utilisateur regarde et ceux des vues '
        'enregistrées suivent le nouveau nom', () async {
      final statusId = await filterTasksOnStatus(['À faire', 'Terminé']);
      await book.service.saveView(
        book.tasks.id,
        book.view(book.tasks.id),
        name: 'Suivi',
      );

      await book.run('rename_category', {
        'column_id': statusId.value,
        'category': 'À faire',
        'new_name': 'À trier',
      });

      expect(
        book.view(book.tasks.id).query.filters[statusId],
        CategoryAnyOf(['À trier', 'Terminé']),
      );
      expect(
        (await book.store.views.getViews(book.tasks.id))
            .single
            .spec
            .query
            .filters[statusId],
        CategoryAnyOf(['À trier', 'Terminé']),
      );
    });

    test('refuse une catégorie que la colonne n\'a pas, en donnant les '
        'siennes', () async {
      expect(
        await book.rejection('rename_category', {
          'column_id': await book.columnId('Statut'),
          'category': 'Bloqué',
          'new_name': 'En attente',
        }),
        'Column "Statut" has no category "Bloqué". Its categories: '
        '["À faire","En cours","Terminé"].',
      );
    });

    test('dans une colonne qui n\'a pas encore de catégorie, le refus le '
        'dit', () async {
      final added = await book.run('add_column', {
        'sheet_id': book.tasks.id.value,
        'name': 'Priorité',
        'type': 'single_category',
      });

      expect(
        await book.rejection('rename_category', {
          'column_id': added['column_id'],
          'category': 'Haute',
          'new_name': 'Urgente',
        }),
        'Column "Priorité" has no category "Haute". It has no category yet.',
      );
    });

    test('refuse le nom d\'une autre catégorie ou un nom vide, sans rien '
        'changer', () async {
      final statusId = await book.columnId('Statut');

      expect(
        await book.rejection('rename_category', {
          'column_id': statusId,
          'category': 'À faire',
          'new_name': 'Terminé',
        }),
        'Column "Statut" already has a category "Terminé": two categories of '
        'a column cannot have the same name.',
      );
      expect(
        await book.rejection('rename_category', {
          'column_id': statusId,
          'category': 'À faire',
          'new_name': '  ',
        }),
        'The name of a category cannot be empty.',
      );
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
      expect(book.service.history.canUndo, isFalse);
    });

    test('le même nom ne change rien et ne laisse rien à annuler', () async {
      final output = await book.run('rename_category', {
        'column_id': await book.columnId('Statut'),
        'category': 'À faire',
        'new_name': ' À faire ',
      });

      expect(output['categories'], ['À faire', 'En cours', 'Terminé']);
      expect(book.service.history.canUndo, isFalse);
    });

    test('s\'annule d\'un coup', () async {
      await book.service.history.group(
        () async => book.run('rename_category', {
          'column_id': await book.columnId('Statut'),
          'category': 'À faire',
          'new_name': 'À trier',
        }),
      );

      expect(await book.service.undo(), isTrue);
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
      expect(await book.cell(2, 'Statut'), CategoryValue.single('À faire'));
      expect(book.service.history.canUndo, isFalse);
    });
  });

  group('reorder_categories', () {
    test('range les catégories dans l\'ordre donné, sans toucher aux '
        'cellules', () async {
      final output = await book.run('reorder_categories', {
        'column_id': await book.columnId('Statut'),
        'categories': ['Terminé', ' À faire ', 'En cours'],
      });

      expect(output, {
        'column_id': await book.columnId('Statut'),
        'name': 'Statut',
        'categories': ['Terminé', 'À faire', 'En cours'],
      });
      expect(await categoriesOf('Statut'), ['Terminé', 'À faire', 'En cours']);
      expect(await book.columnTexts('Statut'), [
        'En cours',
        'À faire',
        'Terminé',
        '',
        '',
      ]);
    });

    test('refuse une liste à laquelle il manque une catégorie, en disant '
        'laquelle', () async {
      expect(
        await book.rejection('reorder_categories', {
          'column_id': await book.columnId('Statut'),
          'categories': ['Terminé', 'À faire'],
        }),
        '"categories" must hold every category of column "Statut", each '
        'once. Its categories: ["À faire","En cours","Terminé"]. Missing: '
        '["En cours"].',
      );
    });

    test('refuse une catégorie que la colonne n\'a pas, ou une catégorie '
        'donnée deux fois, sans rien changer', () async {
      final statusId = await book.columnId('Statut');

      expect(
        await book.rejection('reorder_categories', {
          'column_id': statusId,
          'categories': ['Terminé', 'À faire', 'En cours', 'Bloqué'],
        }),
        endsWith('Not categories: ["Bloqué"].'),
      );
      expect(
        await book.rejection('reorder_categories', {
          'column_id': statusId,
          'categories': ['Terminé', 'À faire', 'En cours', 'À faire'],
        }),
        endsWith('Some are given more than once.'),
      );
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
      expect(book.service.history.canUndo, isFalse);
    });

    test('s\'annule d\'un coup', () async {
      await book.service.history.group(
        () async => book.run('reorder_categories', {
          'column_id': await book.columnId('Statut'),
          'categories': ['Terminé', 'À faire', 'En cours'],
        }),
      );

      expect(await book.service.undo(), isTrue);
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
      expect(book.service.history.canUndo, isFalse);
    });
  });

  group('delete_category', () {
    test('demande l\'accord en annonçant ce que devient la ligne qui la '
        'porte, puis supprime', () async {
      final output = await book.run('delete_category', {
        'column_id': await book.columnId('Statut'),
        'category': ' À faire ',
      });

      final asked = book.askedConfirmations.single;
      expect(
        asked.question,
        'Supprimer la catégorie « À faire » de la colonne « Statut » ?',
      );
      expect(
        asked.detail,
        'La ligne qui la porte n\'aura plus de catégorie. Ctrl+Z annule la '
        'suppression.',
      );
      expect(asked.confirmLabel, 'Supprimer');
      expect(output, {
        'column_id': await book.columnId('Statut'),
        'name': 'Statut',
        'categories': ['En cours', 'Terminé'],
        'deleted_category': 'À faire',
      });
      expect(await book.columnTexts('Statut'), [
        'En cours',
        '',
        'Terminé',
        '',
        '',
      ]);
    });

    test('dans une colonne à catégories multiples, les cellules gardent '
        'leurs autres catégories', () async {
      await book.run('delete_category', {
        'column_id': await book.columnId('Étiquettes'),
        'category': 'Urgent',
      });

      expect(
        book.askedConfirmations.single.detail,
        'Elle sera retirée de la ligne qui la porte. Ctrl+Z annule la '
        'suppression.',
      );
      expect(await categoriesOf('Étiquettes'), [
        'Design',
        'Technique',
        'Client',
      ]);
      expect(await book.cell(1, 'Étiquettes'), CategoryValue(['Design']));
    });

    test('la question dit combien de lignes la portent, ou qu\'aucune ne la '
        'porte', () async {
      book.userAgrees = false;
      final status = await book.column('Statut');
      final tags = await book.column('Étiquettes');
      final rows = await book.rows();
      await book.service.setValue(
        rows[2],
        status,
        CategoryValue.single('À faire'),
      );
      await book.service.setValue(rows[2], tags, CategoryValue(['Design']));
      await book.service.addCategory(status, 'Bloqué');
      final expectedDetails = {
        (status, 'À faire'):
            'Les 2 lignes qui la portent n\'auront plus de catégorie.',
        (tags, 'Design'): 'Elle sera retirée des 2 lignes qui la portent.',
        (status, 'Bloqué'): 'Aucune ligne ne la porte.',
      };

      for (final MapEntry(key: (column, category), value: detail)
          in expectedDetails.entries) {
        book.askedConfirmations.clear();
        await book.call('delete_category', {
          'column_id': column.id.value,
          'category': category,
        });
        expect(
          book.askedConfirmations.single.detail,
          '$detail Ctrl+Z annule la suppression.',
          reason: category,
        );
      }
    });

    test('sans l\'accord de l\'utilisateur, la catégorie reste', () async {
      book.userAgrees = false;

      final result = await book.call('delete_category', {
        'column_id': await book.columnId('Statut'),
        'category': 'À faire',
      });

      expect(result.outcome, ToolCallOutcome.declined);
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
      expect(await book.cell(2, 'Statut'), CategoryValue.single('À faire'));
      expect(book.service.history.canUndo, isFalse);
    });

    test('la retire du filtre de la vue que l\'utilisateur regarde', () async {
      final statusId = await filterTasksOnStatus(['À faire', 'Terminé']);

      await book.run('delete_category', {
        'column_id': statusId.value,
        'category': 'À faire',
      });

      expect(
        book.view(book.tasks.id).query.filters[statusId],
        CategoryAnyOf(['Terminé']),
      );
    });

    test('refuse une catégorie que la colonne n\'a pas, sans rien '
        'demander', () async {
      expect(
        await book.rejection('delete_category', {
          'column_id': await book.columnId('Statut'),
          'category': 'Bloqué',
        }),
        'Column "Statut" has no category "Bloqué". Its categories: '
        '["À faire","En cours","Terminé"].',
      );
      expect(book.askedConfirmations, isEmpty);
    });

    test('s\'annule d\'un coup', () async {
      await book.service.history.group(
        () async => book.run('delete_category', {
          'column_id': await book.columnId('Statut'),
          'category': 'À faire',
        }),
      );

      expect(await book.service.undo(), isTrue);
      expect(await categoriesOf('Statut'), ['À faire', 'En cours', 'Terminé']);
      expect(await book.cell(2, 'Statut'), CategoryValue.single('À faire'));
      expect(book.service.history.canUndo, isFalse);
    });
  });
}
