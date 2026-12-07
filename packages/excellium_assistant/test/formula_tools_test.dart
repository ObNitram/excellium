import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  group('list_formula_functions', () {
    test('donne les fonctions du moteur avec un exemple', () async {
      final output = await book.run('list_formula_functions');

      final functions = (output['functions']! as List)
          .cast<Map<String, Object?>>();
      expect(
        functions.map((function) => function['name']),
        containsAllInOrder(['Somme', 'Moyenne', 'Arrondi', 'Arrondi.Sup']),
      );
      expect(functions.first, {
        'name': 'Somme',
        'applies_to': 'a whole column, to one value',
        'gives': 'the same type as its argument "colonne"',
        'example': 'Somme(Budget)',
      });
      expect(
        functions.firstWhere((function) => function['name'] == 'Arrondi'),
        containsPair('applies_to', 'each row'),
      );
    });

    test('dit ce que donne chaque fonction', () async {
      final output = await book.run('list_formula_functions');

      final gives = {
        for (final function
            in (output['functions']! as List).cast<Map<String, Object?>>())
          function['name']: function['gives'],
      };
      expect(gives['Nombre'], 'a number');
      expect(gives['Durée'], 'a duration');
      expect(gives['Aujourdhui'], 'a date');
      expect(gives['Maintenant'], 'a date and time');
      expect(gives['Et'], 'true or false');
      expect(gives['Arrondi'], 'the same type as its argument "valeur"');
      expect(gives['Gauche'], 'a text');
      expect(gives['Nbcar'], 'a number');
      expect(gives.values, everyElement(isA<String>()));
    });

    test('explique la syntaxe : crochets, point-virgule, signe égal des '
        'cases de calcul', () async {
      final syntax = (await book.run('list_formula_functions'))['syntax']!;

      expect(
        syntax,
        allOf(
          contains('[Prix unitaire]'),
          contains('Arrondi(Prix; 2)'),
          contains('=Somme(Budget)'),
          contains('Prénom & " " & Nom'),
        ),
      );
    });
  });

  group('set_column_formula', () {
    test('écrit la formule et compte les lignes calculées', () async {
      final output = await book.run('set_column_formula', {
        'column_id': await book.columnId('Double'),
        'formula': ' Budget × Avancement / 100 ',
      });

      expect(output['formula'], 'Budget × Avancement / 100');
      expect(output['computed_row_count'], 3);
      expect(
        (await book.column('Double')).formula,
        'Budget × Avancement / 100',
      );
    });

    test('accepte les noms entre crochets et l\'astérisque', () async {
      await book.service.renameColumn(
        await book.column('Budget'),
        'Budget prévu',
      );

      await book.run('set_column_formula', {
        'column_id': await book.columnId('Double'),
        'formula': '[Budget prévu] * 3',
      });

      expect((await book.column('Double')).formula, '[Budget prévu] * 3');
    });

    test('accepte une formule qui donne du texte', () async {
      final output = await book.run('set_column_formula', {
        'column_id': await book.columnId('Double'),
        'formula': 'Majuscule(Gauche(Tâche; 3)) & "-" & Budget',
      });

      expect(output['computed_row_count'], 3);
      final rows =
          (await book.run('read_rows', {
                'sheet_id': book.tasks.id.value,
              }))['rows']!
              as List;
      expect(
        [for (final row in rows) ((row as Map)['values']! as List).last],
        ['MAQ-1200', 'IMP-850,5', 'ATE-600'],
      );
    });

    test(
      'suit une référence vers la ligne liée d\'une autre feuille',
      () async {
        final output = await book.run('set_column_formula', {
          'column_id': await book.columnId('Double'),
          'formula': 'Responsable.Pôle',
        });

        expect(output['computed_row_count'], 2);
        final rows =
            (await book.run('read_rows', {
                  'sheet_id': book.tasks.id.value,
                }))['rows']!
                as List;
        expect(
          [for (final row in rows) ((row as Map)['values']! as List).last],
          ['Design', 'Développement', null],
        );
      },
    );

    test('résume, sur chaque ligne, les lignes d\'une autre feuille qui '
        'pointent vers elle', () async {
      await book.run('add_column', {
        'sheet_id': book.team.id.value,
        'name': 'Suivi',
        'type': 'formula',
      });
      final column = await book.columnId('Suivi', book.team);

      final output = await book.run('set_column_formula', {
        'column_id': column,
        'formula': 'Joindre.Texte(", "; Vrai; Tâches)',
      });

      expect(output['computed_row_count'], 2);
      final rows =
          (await book.run('read_rows', {
                'sheet_id': book.team.id.value,
              }))['rows']!
              as List;
      expect(
        [for (final row in rows) ((row as Map)['values']! as List).last],
        ['Maquette', 'Import CSV', null],
      );
      expect(
        await book.rejection('set_column_formula', {
          'column_id': column,
          'formula': 'Tâches.Budget + 1',
        }),
        contains('"Tâches.Budget" gives several values per row'),
      );
    });

    test('une formule vide laisse la colonne sans valeur', () async {
      final output = await book.run('set_column_formula', {
        'column_id': await book.columnId('Double'),
        'formula': '',
      });

      expect(output['computed_row_count'], 0);
      expect((await book.column('Double')).formula, '');
    });

    test('refuse une formule en erreur et dit pourquoi, sans rien '
        'changer', () async {
      final column = await book.columnId('Double');

      expect(
        await book.rejection('set_column_formula', {
          'column_id': column,
          'formula': 'Prix × 2',
        }),
        allOf(
          contains('no column of the sheet is called "Prix"'),
          contains('Nothing was changed'),
          contains('list_formula_functions'),
        ),
      );
      expect(
        await book.rejection('set_column_formula', {
          'column_id': column,
          'formula': 'Total(Budget)',
        }),
        contains('there is no function "Total"'),
      );
      expect(
        await book.rejection('set_column_formula', {
          'column_id': column,
          'formula': 'Tâche × 2',
        }),
        contains('column "Tâche" is not numeric'),
      );
      expect(
        await book.rejection('set_column_formula', {
          'column_id': column,
          'formula': 'Double + 1',
        }),
        contains('it depends on itself'),
      );
      expect(
        await book.rejection('set_column_formula', {
          'column_id': column,
          'formula': '(Budget',
        }),
        contains('a closing parenthesis is missing'),
      );
      expect((await book.column('Double')).formula, 'Budget × 2');
    });

    test('chaque sorte d\'erreur est expliquée', () async {
      final column = await book.columnId('Double');
      Future<String> rejectionOf(String formula) => book.rejection(
        'set_column_formula',
        {'column_id': column, 'formula': formula},
      );

      expect(
        await rejectionOf('Arrondi(Budget; 1; 2)'),
        contains('function Arrondi takes a different number of arguments'),
      );
      expect(
        await rejectionOf('Jour(Budget)'),
        contains('function Jour expects a date'),
      );
      expect(
        await rejectionOf('Somme(Échéance)'),
        contains('only Min, Max and Nombre accept dates'),
      );
      expect(
        await rejectionOf('Somme(Budget; Avancement) + 1'),
        contains('function Somme is given values of different natures'),
      );
      expect(
        await rejectionOf('Budget # 2'),
        contains('unexpected character "#"'),
      );
      expect(
        await rejectionOf('[Budget'),
        contains('a closing bracket "]" is missing'),
      );
      expect(
        await rejectionOf('Budget; 2'),
        contains('a semicolon only separates the arguments of a function'),
      );
      expect(
        await rejectionOf('Majuscule(Tâche) + 1'),
        contains('the text Majuscule(Tâche) does not enter a calculation'),
      );
      expect(
        await rejectionOf('Statut.Nom'),
        contains('column "Statut" is not a Reference column'),
      );
      expect(
        await rejectionOf('Responsable.Âge'),
        contains('the linked sheet has no column "Âge"'),
      );
      expect(
        await rejectionOf('Nombre(Équipe)'),
        contains(
          'sheet "Équipe" has no Reference column pointing to this sheet',
        ),
      );
      expect(
        await rejectionOf('Regex.Test(Tâche; "(")'),
        contains(
          'function Regex.Test is given a regular expression that '
          'cannot be read',
        ),
      );
      expect(await rejectionOf('Budget 2'), contains('unexpected "2"'));
      expect(await rejectionOf('Budget ×'), contains('it ends too early'));
    });

    test('refuse une formule qui cite une colonne Formule en erreur', () async {
      await book.run('add_column', {
        'sheet_id': book.tasks.id.value,
        'name': 'Triple',
        'type': 'formula',
      });
      await book.service.setFormula(await book.column('Triple'), 'Inconnue');

      expect(
        await book.rejection('set_column_formula', {
          'column_id': await book.columnId('Double'),
          'formula': 'Triple + 1',
        }),
        contains('it cites column "Triple", whose own formula is in error'),
      );
    });

    test('refuse une colonne qui n\'est pas de type Formule', () async {
      expect(
        await book.rejection('set_column_formula', {
          'column_id': await book.columnId('Budget'),
          'formula': 'Avancement × 2',
        }),
        allOf(
          contains('Column "Budget" is a number column'),
          contains('change_column_type'),
        ),
      );
    });
  });

  group('set_calc_cell', () {
    test('écrit un calcul, rend son résultat et ouvre le volet', () async {
      final budget = await book.column('Budget');

      final output = await book.run('set_calc_cell', {
        'column_id': budget.id.value,
        'line': 1,
        'content': '=Somme(Budget)',
      });

      expect(output, {
        'column_id': budget.id.value,
        'line': 1,
        'content': '=Somme(Budget)',
        'result': 2650.5,
      });
      expect((await book.column('Budget')).calcCells, {0: '=Somme(Budget)'});
      expect(book.calcCellsAreShown, isTrue);
    });

    test('écrit un libellé sur une autre ligne', () async {
      final output = await book.run('set_calc_cell', {
        'column_id': await book.columnId('Tâche'),
        'line': 2,
        'content': 'Total',
      });

      expect(output['result'], 'Total');
      expect((await book.column('Tâche')).calcCells, {1: 'Total'});
    });

    test('rend une date ou une durée dans sa forme', () async {
      expect(
        (await book.run('set_calc_cell', {
          'column_id': await book.columnId('Échéance'),
          'line': 1,
          'content': '=Max(Échéance)',
        }))['result'],
        '2026-12-11',
      );
      expect(
        (await book.run('set_calc_cell', {
          'column_id': await book.columnId('Durée'),
          'line': 1,
          'content': '=Moyenne(Durée)',
        }))['result'],
        '4 h 30 min',
      );
    });

    test('rend un texte calculé', () async {
      final output = await book.run('set_calc_cell', {
        'column_id': await book.columnId('Tâche'),
        'line': 1,
        'content': '=Joindre.Texte(", "; Vrai; Tâche)',
      });

      expect(output['result'], 'Maquette, Import CSV, Atelier client');
    });

    test('un contenu vide retire la case', () async {
      final budget = await book.column('Budget');
      await book.service.setCalcCell(budget, 0, '=Somme(Budget)');

      await book.run('set_calc_cell', {
        'column_id': budget.id.value,
        'line': 1,
        'content': '',
      });

      expect((await book.column('Budget')).calcCells, isEmpty);
    });

    test('refuse un calcul en erreur, sans rien changer ni ouvrir le '
        'volet', () async {
      expect(
        await book.rejection('set_calc_cell', {
          'column_id': await book.columnId('Budget'),
          'line': 1,
          'content': '=Somme(Prix)',
        }),
        contains('no column of the sheet is called "Prix"'),
      );
      expect(
        await book.rejection('set_calc_cell', {
          'column_id': await book.columnId('Budget'),
          'line': 1,
          'content': '=',
        }),
        contains('it ends too early'),
      );
      expect((await book.column('Budget')).calcCells, isEmpty);
      expect(book.calcCellsAreShown, isFalse);
    });

    test('refuse une ligne avant la première', () async {
      expect(
        await book.rejection('set_calc_cell', {
          'column_id': await book.columnId('Budget'),
          'line': 0,
          'content': 'Total',
        }),
        '"line" starts at 1.',
      );
    });

    test('formule et case de calcul s\'annulent ensemble dans un '
        'groupe', () async {
      await book.service.history.group(() async {
        await book.run('set_column_formula', {
          'column_id': await book.columnId('Double'),
          'formula': 'Budget × 3',
        });
        await book.run('set_calc_cell', {
          'column_id': await book.columnId('Double'),
          'line': 1,
          'content': '=Somme(Double)',
        });
      });

      expect(await book.service.undo(), isTrue);
      final double = await book.column('Double');
      expect(double.formula, 'Budget × 2');
      expect(double.calcCells, isEmpty);
      expect(double.type, ColumnType.formula);
    });
  });
}
