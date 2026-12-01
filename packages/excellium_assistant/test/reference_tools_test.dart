import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  /// A reference column of "Équipe", not linked to any sheet yet.
  Future<String> addUnlinkedColumn(String name) async =>
      (await book.run('add_column', {
            'sheet_id': book.team.id.value,
            'name': name,
            'type': 'reference',
          }))['column_id']!
          as String;

  group('set_column_reference', () {
    test('lie une colonne Référence à une autre feuille, une ligne par '
        'cellule', () async {
      final columnId = await addUnlinkedColumn('Tâche principale');

      final output = await book.run('set_column_reference', {
        'column_id': columnId,
        'linked_sheet_id': book.tasks.id.value,
      });

      expect(output, {
        'column_id': columnId,
        'name': 'Tâche principale',
        'linked_sheet_id': book.tasks.id.value,
        'linked_sheet_name': 'Tâches',
        'several_rows_per_cell': false,
        'erased_cell_count': 0,
      });
      expect(
        (await book.column('Tâche principale', book.team)).reference,
        ReferenceConfig(targetSheetId: book.tasks.id),
      );
    });

    test('peut autoriser plusieurs lignes par cellule et choisir les '
        'colonnes de recherche', () async {
      final columnId = await addUnlinkedColumn('Tâches suivies');
      final tache = await book.column('Tâche');
      final statut = await book.column('Statut');

      final output = await book.run('set_column_reference', {
        'column_id': columnId,
        'linked_sheet_id': book.tasks.id.value,
        'several_rows_per_cell': true,
        'search_column_ids': [statut.id.value, tache.id.value],
      });

      expect(output['several_rows_per_cell'], isTrue);
      expect(
        (await book.column('Tâches suivies', book.team)).reference,
        ReferenceConfig(
          targetSheetId: book.tasks.id,
          cardinality: Cardinality.many,
          searchColumnIds: [statut.id, tache.id],
        ),
      );
    });

    test('la structure du classeur décrit ensuite le lien', () async {
      final columnId = await addUnlinkedColumn('Tâches suivies');
      Future<Map<String, Object?>> described() async {
        final structure = await book.run('get_workbook_structure');
        final teamColumns =
            ((structure['sheets']! as List).first as Map)['columns']! as List;
        return (teamColumns.last as Map).cast();
      }

      expect((await described())['linked_sheet_id'], isNull);

      await book.run('set_column_reference', {
        'column_id': columnId,
        'linked_sheet_id': book.tasks.id.value,
        'several_rows_per_cell': true,
      });

      expect(await described(), {
        'id': columnId,
        'letter': 'C',
        'name': 'Tâches suivies',
        'type': 'reference',
        'linked_sheet_id': book.tasks.id.value,
        'several_rows_per_cell': true,
      });
    });

    test('ne change que ce qui est donné : la relation, sans toucher au lien '
        'ni aux cellules', () async {
      final responsable = await book.column('Responsable');
      final nom = await book.column('Nom', book.team);
      await book.service.configureReference(
        responsable,
        ReferenceConfig(targetSheetId: book.team.id, searchColumnIds: [nom.id]),
      );

      final output = await book.run('set_column_reference', {
        'column_id': responsable.id.value,
        'several_rows_per_cell': true,
      });

      expect(output['linked_sheet_name'], 'Équipe');
      expect(output['erased_cell_count'], 0);
      expect(
        (await book.column('Responsable')).reference,
        ReferenceConfig(
          targetSheetId: book.team.id,
          cardinality: Cardinality.many,
          searchColumnIds: [nom.id],
        ),
      );
      expect(await book.cell(1, 'Responsable'), isNotNull);
    });

    test('lier à une autre feuille vide les cellules et oublie les colonnes '
        'de recherche', () async {
      final clients = await book.service.createSheet(name: 'Clients');
      final responsable = await book.column('Responsable');
      await book.service.configureReference(
        responsable,
        ReferenceConfig(
          targetSheetId: book.team.id,
          cardinality: Cardinality.many,
          searchColumnIds: [(await book.column('Nom', book.team)).id],
        ),
      );

      final output = await book.run('set_column_reference', {
        'column_id': responsable.id.value,
        'linked_sheet_id': clients.id.value,
      });

      expect(output['erased_cell_count'], 2);
      expect(output['linked_sheet_name'], 'Clients');
      expect(await book.columnTexts('Responsable'), ['', '', '', '', '']);
      expect(await book.cell(1, 'Responsable'), isNull);
      // The relation is kept; the search columns belonged to the other sheet.
      expect(
        (await book.column('Responsable')).reference,
        ReferenceConfig(
          targetSheetId: clients.id,
          cardinality: Cardinality.many,
        ),
      );
    });

    test('peut revenir à une seule ligne par cellule', () async {
      final responsable = await book.columnId('Responsable');
      await book.run('set_column_reference', {
        'column_id': responsable,
        'several_rows_per_cell': true,
      });

      final output = await book.run('set_column_reference', {
        'column_id': responsable,
        'several_rows_per_cell': false,
      });

      expect(output['several_rows_per_cell'], isFalse);
      expect(
        (await book.column('Responsable')).reference!.cardinality,
        Cardinality.one,
      );
    });

    test('redonner la même feuille ne vide rien', () async {
      final output = await book.run('set_column_reference', {
        'column_id': await book.columnId('Responsable'),
        'linked_sheet_id': book.team.id.value,
      });

      expect(output['erased_cell_count'], 0);
      expect(await book.cell(1, 'Responsable'), isNotNull);
    });

    test('refuse une colonne qui n\'est pas de type Référence', () async {
      expect(
        await book.rejection('set_column_reference', {
          'column_id': await book.columnId('Budget'),
          'linked_sheet_id': book.team.id.value,
        }),
        allOf(
          contains('Column "Budget" is a number column'),
          contains('change_column_type'),
          contains('add_column'),
        ),
      );
      expect((await book.column('Budget')).type, ColumnType.number);
    });

    test(
      'exige la feuille liée tant que la colonne n\'a pas de lien',
      () async {
        final columnId = await addUnlinkedColumn('Tâche principale');

        expect(
          await book.rejection('set_column_reference', {
            'column_id': columnId,
            'several_rows_per_cell': true,
          }),
          '"linked_sheet_id" is required: column "Tâche principale" is not '
          'linked to a sheet yet.',
        );
      },
    );

    test('refuse de lier une colonne à sa propre feuille', () async {
      final columnId = await addUnlinkedColumn('Binôme');

      expect(
        await book.rejection('set_column_reference', {
          'column_id': columnId,
          'linked_sheet_id': book.team.id.value,
        }),
        'A reference column points to the rows of another sheet: column '
        '"Binôme" cannot be linked to its own sheet, "Équipe".',
      );
      expect(
        (await book.column('Binôme', book.team)).reference,
        const ReferenceConfig(),
      );
    });

    test('refuse une feuille liée inconnue', () async {
      expect(
        await book.rejection('set_column_reference', {
          'column_id': await addUnlinkedColumn('Tâche principale'),
          'linked_sheet_id': 'nope',
        }),
        contains('No sheet has the identifier "nope"'),
      );
    });

    test('refuse une colonne de recherche qui n\'est pas dans la feuille '
        'liée, sans rien changer', () async {
      final before = (await book.column('Responsable')).reference;

      expect(
        await book.rejection('set_column_reference', {
          'column_id': await book.columnId('Responsable'),
          'search_column_ids': [await book.columnId('Budget')],
        }),
        contains('Sheet "Équipe" has no column with the identifier'),
      );
      expect((await book.column('Responsable')).reference, before);
    });

    test('créer, lier et remplir s\'annulent d\'un coup dans un '
        'groupe', () async {
      await book.service.history.group(() async {
        final columnId = await addUnlinkedColumn('Tâche principale');
        await book.run('set_column_reference', {
          'column_id': columnId,
          'linked_sheet_id': book.tasks.id.value,
        });
        await book.run('set_cells', {
          'sheet_id': book.team.id.value,
          'cells': [
            {'row': 1, 'column_id': columnId, 'value': 2},
          ],
        });
      });
      expect(await book.columns(book.team), hasLength(3));

      expect(await book.service.undo(), isTrue);
      expect(await book.columns(book.team), hasLength(2));
      expect(book.service.history.canUndo, isFalse);
    });
  });

  group('cellules Référence', () {
    Future<List<RowId>> people() async => [
      for (final row in await book.rows(book.team)) row.id,
    ];

    Future<String> rejectionOf(Object? value, {int row = 2}) async =>
        book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {
              'row': row,
              'column_id': await book.columnId('Responsable'),
              'value': value,
            },
          ],
        });

    test('set_cells pointe une cellule vers une ligne de la feuille liée, '
        'par son numéro', () async {
      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 3,
            'column_id': await book.columnId('Responsable'),
            'value': 3,
          },
          {
            'row': 1,
            'column_id': await book.columnId('Responsable'),
            'value': [2],
          },
        ],
      });

      final ids = await people();
      expect(await book.cell(3, 'Responsable'), ReferenceValue([ids[2]]));
      expect(await book.cell(1, 'Responsable'), ReferenceValue([ids[1]]));
    });

    test('ce que read_rows a rendu pour la cellule est accepté tel '
        'quel', () async {
      final read = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
      });
      final firstRowValues =
          ((read['rows']! as List).first as Map)['values']! as List;
      final responsable = firstRowValues[8];
      expect(responsable, [
        {'row': 1, 'label': 'Camille Martin'},
      ]);

      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 3,
            'column_id': await book.columnId('Responsable'),
            'value': responsable,
          },
        ],
      });

      expect(
        await book.cell(3, 'Responsable'),
        ReferenceValue([(await people())[0]]),
      );
    });

    test('un numéro de ligne écrit avec une décimale nulle est '
        'accepté', () async {
      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 3,
            'column_id': await book.columnId('Responsable'),
            'value': 2.0,
          },
        ],
      });

      expect(
        await book.cell(3, 'Responsable'),
        ReferenceValue([(await people())[1]]),
      );
    });

    test('null vide la cellule', () async {
      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 1,
            'column_id': await book.columnId('Responsable'),
            'value': null,
          },
        ],
      });

      expect(await book.cell(1, 'Responsable'), isNull);
    });

    test('plusieurs lignes par cellule quand la relation le permet', () async {
      final responsable = await book.columnId('Responsable');
      await book.run('set_column_reference', {
        'column_id': responsable,
        'several_rows_per_cell': true,
      });

      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 3,
            'column_id': responsable,
            'value': [3, 1, 3],
          },
        ],
      });

      final ids = await people();
      expect(
        await book.cell(3, 'Responsable'),
        ReferenceValue([ids[2], ids[0]]),
      );
    });

    test('refuse plusieurs lignes quand la relation n\'en permet '
        'qu\'une', () async {
      expect(
        await rejectionOf([1, 2]),
        'Column "Responsable" takes a single row of sheet "Équipe" per cell. '
        'set_column_reference can allow several.',
      );
      expect(
        await book.cell(2, 'Responsable'),
        ReferenceValue([(await people())[1]]),
      );
    });

    test('refuse une ligne qui n\'existe pas dans la feuille liée', () async {
      expect(
        await rejectionOf(7),
        'Sheet "Équipe" has no row 7: its rows go from 1 to 3.',
      );
    });

    test('refuse une ligne vide de la feuille liée, comme '
        'l\'application', () async {
      await book.service.addRow(book.team.id);

      expect(
        await rejectionOf(4),
        'Row 4 of sheet "Équipe" is empty: a cell cannot point to it.',
      );
    });

    test('refuse autre chose qu\'un numéro de ligne', () async {
      expect(
        await rejectionOf('Camille Martin'),
        'Column "Responsable" points to rows of sheet "Équipe": it takes the '
        'number of one of its rows, or a list of row numbers.',
      );
    });

    test('refuse d\'écrire dans une colonne qui n\'est pas encore '
        'liée', () async {
      final columnId = await addUnlinkedColumn('Tâche principale');

      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.team.id.value,
          'cells': [
            {'row': 1, 'column_id': columnId, 'value': 1},
          ],
        }),
        'Column "Tâche principale" is a reference column that is not linked '
        'to a sheet yet: link it with set_column_reference first.',
      );
    });

    test('add_rows remplit une colonne Référence avec les autres', () async {
      final output = await book.run('add_rows', {
        'sheet_id': book.tasks.id.value,
        'column_ids': [
          await book.columnId('Tâche'),
          await book.columnId('Responsable'),
        ],
        'rows': [
          ['Recette', 3],
          ['Mise en ligne', null],
        ],
      });

      expect(output['filled_rows'], [4, 5]);
      expect(
        await book.cell(4, 'Responsable'),
        ReferenceValue([(await people())[2]]),
      );
      expect(await book.cell(5, 'Responsable'), isNull);
    });

    test('une référence refusée annule tout l\'appel d\'add_rows', () async {
      expect(
        await book.rejection('add_rows', {
          'sheet_id': book.tasks.id.value,
          'column_ids': [
            await book.columnId('Tâche'),
            await book.columnId('Responsable'),
          ],
          'rows': [
            ['Recette', 1],
            ['Mise en ligne', 9],
          ],
        }),
        contains('Sheet "Équipe" has no row 9'),
      );
      expect(await book.cell(4, 'Tâche'), isNull);
    });

    test(
      'ce qui est écrit se relit avec le libellé de la ligne liée',
      () async {
        await book.run('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {
              'row': 3,
              'column_id': await book.columnId('Responsable'),
              'value': 3,
            },
          ],
        });

        final read = await book.run('read_rows', {
          'sheet_id': book.tasks.id.value,
        });
        expect((((read['rows']! as List)[2] as Map)['values']! as List)[8], [
          {'row': 3, 'label': 'Inès Moreau'},
        ]);
      },
    );
  });
}
