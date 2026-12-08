import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// "Budget" holds 1 200, 850,5 and 600; "Validé" is checked on rows 1 and 3;
/// "Avancement" is 60, 0 and 100.
void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  const quote = 'Au-delà de 1 000, il faut un devis.';

  Future<Map<String, Object?>> constrain(
    String columnName,
    Map<String, Object?> constraints,
  ) async => book.run('set_column_constraints', {
    'column_id': await book.columnId(columnName),
    ...constraints,
  });

  Future<String> refusedConstraints(
    String columnName,
    Map<String, Object?> constraints,
  ) async => book.rejection('set_column_constraints', {
    'column_id': await book.columnId(columnName),
    ...constraints,
  });

  group('set_column_constraints', () {
    test('pose les contraintes et les conditions, et compte les cellules en '
        'défaut', () async {
      final output = await constrain('Budget', {
        'not_empty': 'warning',
        'unique': 'error',
        'conditions': [
          {
            'formula': ' Budget <= 1000 ',
            'severity': 'error',
            'message': ' $quote ',
          },
          {'formula': 'Budget > 0', 'severity': 'warning'},
        ],
      });

      expect(output['constraints'], {
        'not_empty': 'warning',
        'unique': 'error',
        'conditions': [
          {'formula': 'Budget <= 1000', 'severity': 'error', 'message': quote},
          {'formula': 'Budget > 0', 'severity': 'warning'},
        ],
      });
      expect(output['cells_breaking_a_constraint'], 1);
      expect(
        (await book.column('Budget')).constraints,
        const ColumnConstraints(
          notEmpty: ConstraintSeverity.warning,
          unique: ConstraintSeverity.error,
          conditions: [
            ConstraintCondition(
              'Budget <= 1000',
              ConstraintSeverity.error,
              message: quote,
            ),
            ConstraintCondition('Budget > 0', ConstraintSeverity.warning),
          ],
        ),
      );
    });

    test('ce qui est laissé de côté est retiré', () async {
      await constrain('Budget', {
        'not_empty': 'error',
        'conditions': [
          {'formula': 'Budget > 0', 'severity': 'warning'},
        ],
      });

      final output = await constrain('Budget', {'unique': 'warning'});

      expect(output['constraints'], {'unique': 'warning'});
      expect(
        (await book.column('Budget')).constraints,
        const ColumnConstraints(unique: ConstraintSeverity.warning),
      );
    });

    test('une condition peut citer d\'autres colonnes, de tout type', () async {
      final output = await constrain('Tâche', {
        'conditions': [
          {
            'formula': 'Ou(Non(Validé); Avancement = 100)',
            'severity': 'warning',
          },
        ],
      });

      expect(output['cells_breaking_a_constraint'], 1);
    });

    test(
      'refuse une formule qui ne se calcule pas, sans rien changer',
      () async {
        final message = await refusedConstraints('Budget', {
          'not_empty': 'error',
          'conditions': [
            {'formula': 'Budget <= Plafond', 'severity': 'error'},
          ],
        });

        expect(message, contains('no column of the sheet is called "Plafond"'));
        expect(
          (await book.column('Budget')).constraints,
          ColumnConstraints.none,
        );
      },
    );

    test('refuse une formule qui ne donne pas vrai ou faux', () async {
      final message = await refusedConstraints('Échéance', {
        'conditions': [
          {'formula': 'Échéance + 7', 'severity': 'error'},
        ],
      });

      expect(
        message,
        allOf(contains('gives date values'), contains('not true or false')),
      );
    });

    test('refuse une condition sans niveau, ou un niveau inconnu', () async {
      expect(
        await refusedConstraints('Budget', {
          'conditions': [
            {'formula': 'Budget > 0'},
          ],
        }),
        contains('"conditions[0]" needs a severity.'),
      );
      expect(
        await refusedConstraints('Budget', {
          'conditions': [
            {'formula': 'Budget > 0', 'severity': 'bloquant'},
          ],
        }),
        contains('"severity" must be "warning" or "error", not "bloquant".'),
      );
      expect(
        await refusedConstraints('Budget', {'conditions': 'Budget > 0'}),
        contains('"conditions" must be a list.'),
      );
    });

    test('refuse l\'unicité d\'une colonne Booléen, et toute contrainte d\'une '
        'colonne Formule', () async {
      expect(
        await refusedConstraints('Validé', {'unique': 'error'}),
        contains('cannot have a unique constraint'),
      );
      expect(
        await refusedConstraints('Double', {'not_empty': 'error'}),
        contains('it has no constraint'),
      );
    });
  });

  group('get_workbook_structure', () {
    test('donne les conditions de chaque colonne, et compte leurs cellules en '
        'défaut', () async {
      await constrain('Budget', {
        'conditions': [
          {'formula': 'Budget <= 1000', 'severity': 'error', 'message': quote},
        ],
      });

      final sheets =
          ((await book.run('get_workbook_structure'))['sheets']! as List)
              .cast<Map<String, Object?>>();
      final tasks = sheets.firstWhere((sheet) => sheet['name'] == 'Tâches');
      final budget = (tasks['columns']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere((column) => column['name'] == 'Budget');

      expect(tasks['cells_breaking_a_constraint'], 1);
      expect(budget['constraints'], {
        'conditions': [
          {'formula': 'Budget <= 1000', 'severity': 'error', 'message': quote},
        ],
      });
    });
  });

  group('écritures refusées', () {
    test('set_cells : une valeur qui rend une condition fausse est refusée, '
        'avec la formule et le message, et rien n\'est écrit', () async {
      await constrain('Budget', {
        'conditions': [
          {'formula': 'Budget <= 1000', 'severity': 'error', 'message': quote},
        ],
      });

      final message = await book.rejection('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {'row': 3, 'column_id': await book.columnId('Tâche'), 'value': 'A'},
          {'row': 2, 'column_id': await book.columnId('Budget'), 'value': 1500},
        ],
      });

      expect(
        message,
        'Row 2: Column "Budget" has an error-level condition, the formula '
        '"Budget <= 1000", which is false for this row (the user explains '
        'it: "$quote"). Nothing was changed.',
      );
      expect(await book.cell(2, 'Budget'), const NumberValue(850.5));
      expect(await book.cell(3, 'Tâche'), const TextValue('Atelier client'));
    });

    test('set_cells : écrire une colonne citée est accepté ; la condition de '
        'l\'autre colonne la signale', () async {
      await constrain('Validé', {
        'conditions': [
          {'formula': 'Ou(Non(Validé); Avancement = 100)', 'severity': 'error'},
        ],
      });
      final before = await book.run('get_workbook_structure');

      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 3,
            'column_id': await book.columnId('Avancement'),
            'value': 50,
          },
        ],
      });

      expect(await book.cell(3, 'Avancement'), const NumberValue(50));
      Object? flagged(Map<String, Object?> structure) =>
          ((structure['sheets']! as List).cast<Map<String, Object?>>())
              .firstWhere(
                (sheet) => sheet['name'] == 'Tâches',
              )['cells_breaking_a_constraint'];
      expect(flagged(before), 1);
      expect(flagged(await book.run('get_workbook_structure')), 2);
    });

    test('add_rows : une ligne qui rend une condition fausse n\'est pas '
        'ajoutée', () async {
      await constrain('Avancement', {
        'conditions': [
          {'formula': 'Avancement <= 100', 'severity': 'error'},
        ],
      });

      final message = await book.rejection('add_rows', {
        'sheet_id': book.tasks.id.value,
        'column_ids': [
          await book.columnId('Tâche'),
          await book.columnId('Avancement'),
        ],
        'rows': [
          ['Recette', 40],
          ['Bilan', 140],
        ],
      });

      expect(
        message,
        'Item 2 of "rows": Column "Avancement" has an error-level condition, '
        'the formula "Avancement <= 100", which is false for this row. '
        'Nothing was added.',
      );
      expect(await book.columnTexts('Tâche'), [
        'Maquette',
        'Import CSV',
        'Atelier client',
        '',
        '',
      ]);
    });

    test('les messages d\'Obligatoire et d\'Unique', () async {
      await constrain('Tâche', {'not_empty': 'error', 'unique': 'error'});
      final tache = await book.column('Tâche');

      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {'row': 2, 'column_id': tache.id.value, 'value': null},
          ],
        }),
        'Row 2: Column "Tâche" has an error-level not_empty constraint: its '
        'cell cannot be left empty in a row that holds other values. Nothing '
        'was changed.',
      );
      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {'row': 2, 'column_id': tache.id.value, 'value': 'maquette'},
          ],
        }),
        'Row 2: Column "Tâche" has an error-level unique constraint: row 1 '
        'already holds this value. Nothing was changed.',
      );
    });
  });
}
