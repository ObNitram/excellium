import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  group('create_sheet', () {
    test('crée la feuille avec ses colonnes typées et la montre', () async {
      final output = await book.run('create_sheet', {
        'name': 'Clients',
        'columns': [
          {'name': 'Nom'},
          {'name': 'Chiffre d\'affaires', 'type': 'number'},
          {'name': 'Actif', 'type': 'boolean'},
          {'name': 'Marge', 'type': 'formula'},
          {'name': 'Commercial', 'type': 'reference'},
        ],
      });

      final sheet = (await book.sheets()).last;
      expect(sheet.name, 'Clients');
      expect(output['sheet_id'], sheet.id.value);
      expect(book.shownSheetId, sheet.id);

      final columns = await book.columns(sheet);
      expect(columns.map((c) => (c.label, c.type)), [
        ('Nom', ColumnType.text),
        ('Chiffre d\'affaires', ColumnType.number),
        ('Actif', ColumnType.boolean),
        ('Marge', ColumnType.formula),
        ('Commercial', ColumnType.reference),
      ]);
      // Not linked yet: set_column_reference does that.
      expect(columns.last.reference, const ReferenceConfig());
      expect(
        (output['columns']! as List).map((c) => (c as Map)['id']),
        columns.map((c) => c.id.value),
      );
      expect(
        await book.rows(sheet),
        hasLength(WorkbookService.defaultRowCount),
      );
    });

    test('sans rien préciser, la feuille par défaut', () async {
      await book.run('create_sheet');

      final sheet = (await book.sheets()).last;
      expect(sheet.name, 'Feuille 3');
      expect(
        await book.columns(sheet),
        hasLength(WorkbookService.defaultColumnCount),
      );
    });

    test('refuse un type inconnu en listant ceux qui existent, sans rien '
        'créer', () async {
      final message = await book.rejection('create_sheet', {
        'name': 'Clients',
        'columns': [
          {'name': 'Société', 'type': 'couleur'},
        ],
      });

      expect(message, contains('"couleur" is not a column type'));
      expect(message, contains('single_category'));
      expect(message, contains('reference'));
      expect(await book.sheets(), hasLength(2));
    });

    test('s\'annule d\'un coup dans un groupe', () async {
      await book.service.history.group(
        () => book.run('create_sheet', {
          'name': 'Clients',
          'columns': [
            {'name': 'Nom'},
            {'name': 'Total', 'type': 'number'},
          ],
        }),
      );

      expect(await book.service.undo(), isTrue);
      expect(await book.sheets(), hasLength(2));
      expect(book.service.history.canUndo, isFalse);
    });
  });

  group('rename_sheet', () {
    test('renomme la feuille', () async {
      await book.run('rename_sheet', {
        'sheet_id': book.team.id.value,
        'name': '  Collègues ',
      });

      expect((await book.sheets()).first.name, 'Collègues');
    });

    test('refuse un nom vide', () async {
      expect(
        await book.rejection('rename_sheet', {
          'sheet_id': book.team.id.value,
          'name': '  ',
        }),
        'The name of a sheet cannot be empty.',
      );
      expect((await book.sheets()).first.name, 'Équipe');
    });
  });

  group('add_column', () {
    test('ajoute la colonne à droite, nommée et typée', () async {
      final output = await book.run('add_column', {
        'sheet_id': book.team.id.value,
        'name': 'Arrivée',
        'type': 'date',
      });

      final added = (await book.columns(book.team)).last;
      expect((added.label, added.type), ('Arrivée', ColumnType.date));
      expect(output, {
        'column_id': added.id.value,
        'letter': 'C',
        'name': 'Arrivée',
        'type': 'date',
      });
    });

    test('sans nom ni type, une colonne Texte à sa lettre', () async {
      final output = await book.run('add_column', {
        'sheet_id': book.team.id.value,
      });

      expect(output['name'], 'C');
      expect(output['type'], 'text');
    });

    test('une colonne Référence est ajoutée sans lien', () async {
      final output = await book.run('add_column', {
        'sheet_id': book.team.id.value,
        'name': 'Tâche principale',
        'type': 'reference',
      });

      final added = (await book.columns(book.team)).last;
      expect(output['type'], 'reference');
      expect(added.type, ColumnType.reference);
      expect(added.reference, const ReferenceConfig());
    });

    test('refuse un type inconnu sans ajouter de colonne', () async {
      await book.rejection('add_column', {
        'sheet_id': book.team.id.value,
        'type': 'couleur',
      });

      expect(await book.columns(book.team), hasLength(2));
    });
  });

  group('rename_column', () {
    test('renomme la colonne', () async {
      final output = await book.run('rename_column', {
        'column_id': await book.columnId('Pôle', book.team),
        'name': 'Service',
      });

      expect(output['name'], 'Service');
      expect((await book.columns(book.team)).last.name, 'Service');
    });

    test('un nom vide rend sa lettre à la colonne', () async {
      final output = await book.run('rename_column', {
        'column_id': await book.columnId('Pôle', book.team),
        'name': '',
      });

      expect(output['name'], 'B');
    });

    test('refuse une colonne inconnue', () async {
      expect(
        await book.rejection('rename_column', {
          'column_id': 'nope',
          'name': 'X',
        }),
        contains('No column has the identifier "nope"'),
      );
    });
  });

  group('change_column_type', () {
    test('convertit ce qui a un sens et compte ce qui est effacé', () async {
      final teamRows = await book.rows(book.team);
      final pole = await book.column('Pôle', book.team);
      await book.store.rows.setCell(
        teamRows[0].id,
        pole.id,
        const TextValue('12'),
      );

      final output = await book.run('change_column_type', {
        'column_id': pole.id.value,
        'type': 'number',
      });

      expect(output['type'], 'number');
      expect(output['erased_cell_count'], 2);
      expect(await book.columnTexts('Pôle', book.team), ['12', '', '']);
    });

    test('une colonne devenue Formule perd toutes ses valeurs', () async {
      final output = await book.run('change_column_type', {
        'column_id': await book.columnId('Budget'),
        'type': 'formula',
      });

      expect(output['erased_cell_count'], 3);
      expect((await book.column('Budget')).type, ColumnType.formula);
    });

    test('une colonne devenue Référence perd ses valeurs et attend son '
        'lien', () async {
      final output = await book.run('change_column_type', {
        'column_id': await book.columnId('Pôle', book.team),
        'type': 'reference',
      });

      final pole = await book.column('Pôle', book.team);
      expect(output['erased_cell_count'], 3);
      expect(pole.type, ColumnType.reference);
      expect(pole.reference, const ReferenceConfig());
    });

    test('refuse un type inconnu', () async {
      expect(
        await book.rejection('change_column_type', {
          'column_id': await book.columnId('Budget'),
          'type': 'couleur',
        }),
        contains('"couleur" is not a column type'),
      );
      expect((await book.column('Budget')).type, ColumnType.number);
    });
  });

  group('add_rows', () {
    test('remplit d\'abord les lignes vides, puis en ajoute', () async {
      final output = await book.run('add_rows', {
        'sheet_id': book.tasks.id.value,
        'column_ids': [
          await book.columnId('Tâche'),
          await book.columnId('Budget'),
        ],
        'rows': [
          ['Recette', 400],
          ['Mise en ligne', '250,5'],
          ['Bilan', null],
        ],
      });

      expect(output['filled_rows'], [4, 5, 6]);
      expect(await book.rows(), hasLength(6));
      expect(await book.columnTexts('Tâche'), [
        'Maquette',
        'Import CSV',
        'Atelier client',
        'Recette',
        'Mise en ligne',
        'Bilan',
      ]);
      expect(await book.cell(5, 'Budget'), const NumberValue(250.5));
      expect(await book.cell(6, 'Budget'), isNull);
    });

    test('accepte chaque type dans sa forme', () async {
      await book.run('add_rows', {
        'sheet_id': book.tasks.id.value,
        'column_ids': [
          for (final name in [
            'Tâche',
            'Statut',
            'Étiquettes',
            'Validé',
            'Échéance',
            'Durée',
            'Avancement',
          ])
            await book.columnId(name),
        ],
        'rows': [
          [
            'Recette',
            'Bloqué',
            ['Client', ' Urgent ', 'Client'],
            true,
            '2026-12-18',
            '1:30',
            12.5,
          ],
        ],
      });

      expect((await book.columnTexts('Statut'))[3], 'Bloqué');
      // In the order of the column, not in the order they were given.
      expect((await book.columnTexts('Étiquettes'))[3], 'Urgent, Client');
      // A category the model writes for the first time becomes one of those
      // of its column.
      expect((await book.column('Statut')).categoryNames, [
        'À faire',
        'En cours',
        'Terminé',
        'Bloqué',
      ]);
      expect(await book.cell(4, 'Validé'), const BoolValue(true));
      expect(await book.cell(4, 'Échéance'), DateValue(2026, 12, 18));
      expect(
        await book.cell(4, 'Durée'),
        const DurationValue(Duration(hours: 1, minutes: 30)),
      );
      expect(await book.cell(4, 'Avancement'), const NumberValue(12.5));
    });

    test('une valeur refusée annule tout l\'appel et dit ce que la colonne '
        'attend', () async {
      final message = await book.rejection('add_rows', {
        'sheet_id': book.tasks.id.value,
        'column_ids': [
          await book.columnId('Tâche'),
          await book.columnId('Budget'),
        ],
        'rows': [
          ['Recette', 400],
          ['Mise en ligne', 'beaucoup'],
        ],
      });

      expect(
        message,
        'Column "Budget" is a number column: "beaucoup" is not a number such '
        'as 1200.5.',
      );
      expect(await book.columnTexts('Tâche'), [
        'Maquette',
        'Import CSV',
        'Atelier client',
        '',
        '',
      ]);
    });

    test('refuse d\'écrire dans une colonne Formule', () async {
      expect(
        await book.rejection('add_rows', {
          'sheet_id': book.tasks.id.value,
          'column_ids': [await book.columnId('Double')],
          'rows': [
            [12],
          ],
        }),
        'Column "Double" is a formula column: its cells are computed and '
        'cannot be set. set_column_formula changes its formula.',
      );
    });

    test('refuse une ligne qui n\'a pas une valeur par colonne', () async {
      expect(
        await book.rejection('add_rows', {
          'sheet_id': book.tasks.id.value,
          'column_ids': [
            await book.columnId('Tâche'),
            await book.columnId('Budget'),
          ],
          'rows': [
            ['Recette'],
          ],
        }),
        contains('Item 1 of "rows" must be a list of 2 values'),
      );
    });

    test('refuse une ligne sans aucune valeur', () async {
      expect(
        await book.rejection('add_rows', {
          'sheet_id': book.tasks.id.value,
          'column_ids': [await book.columnId('Tâche')],
          'rows': [
            ['Recette'],
            [null],
          ],
        }),
        'Item 2 of "rows" has no value.',
      );
      expect(await book.cell(4, 'Tâche'), isNull);
    });

    test('refuse une colonne d\'une autre feuille', () async {
      expect(
        await book.rejection('add_rows', {
          'sheet_id': book.tasks.id.value,
          'column_ids': [await book.columnId('Nom', book.team)],
          'rows': [
            ['x'],
          ],
        }),
        contains('Sheet "Tâches" has no column with the identifier'),
      );
    });
  });

  group('set_cells', () {
    test('modifie et vide des cellules', () async {
      final output = await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 1,
            'column_id': await book.columnId('Statut'),
            'value': 'Terminé',
          },
          {'row': 2, 'column_id': await book.columnId('Budget'), 'value': 900},
          {'row': 3, 'column_id': await book.columnId('Tâche'), 'value': null},
          {
            'row': 2,
            'column_id': await book.columnId('Validé'),
            'value': 'oui',
          },
        ],
      });

      expect(output['set_cell_count'], 4);
      expect(await book.cell(1, 'Statut'), CategoryValue.single('Terminé'));
      expect(await book.cell(2, 'Budget'), const NumberValue(900));
      expect(await book.cell(3, 'Tâche'), isNull);
      expect(await book.cell(2, 'Validé'), const BoolValue(true));
    });

    test('une cellule refusée annule tout l\'appel', () async {
      final message = await book.rejection('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {'row': 1, 'column_id': await book.columnId('Budget'), 'value': 1},
          {
            'row': 2,
            'column_id': await book.columnId('Échéance'),
            'value': 'demain',
          },
        ],
      });

      expect(message, contains('"demain" is not a date written "YYYY-MM-DD"'));
      expect(await book.cell(1, 'Budget'), const NumberValue(1200));
    });

    test('chaque type refuse ce qu\'il n\'attend pas en disant ce qu\'il '
        'attend', () async {
      Future<String> rejectionOf(String columnName, Object? value) async =>
          book.rejection('set_cells', {
            'sheet_id': book.tasks.id.value,
            'cells': [
              {
                'row': 1,
                'column_id': await book.columnId(columnName),
                'value': value,
              },
            ],
          });

      expect(
        await rejectionOf('Validé', 'peut-être'),
        'Column "Validé" is a boolean column: "peut-être" is not true or '
        'false.',
      );
      expect(
        await rejectionOf('Durée', 'longtemps'),
        contains('is not a duration such as "1 j 2 h 30 min"'),
      );
      expect(
        await rejectionOf('Avancement', 'beaucoup'),
        contains('is a percent column: "beaucoup" is not a number'),
      );
      expect(
        await rejectionOf('Étiquettes', [1, 2]),
        'Column "Étiquettes" takes a list of category names.',
      );
      // A value that is neither a text, a number nor a boolean.
      const somethingElse = {'value': 1};
      expect(
        await rejectionOf('Tâche', somethingElse),
        'Column "Tâche" is a text column: it takes a string.',
      );
      expect(
        await rejectionOf('Statut', somethingElse),
        contains('it takes a category name'),
      );
      expect(
        await rejectionOf('Étiquettes', somethingElse),
        contains('it takes a list of category names'),
      );
      expect(
        await rejectionOf('Budget', ['12']),
        contains('it takes a number such as 1200.5'),
      );
      expect(
        await rejectionOf('Échéance', somethingElse),
        contains('it takes a date written "YYYY-MM-DD"'),
      );
      expect(
        await rejectionOf('Validé', somethingElse),
        contains('it takes true or false'),
      );
      expect(await book.cell(1, 'Tâche'), const TextValue('Maquette'));
    });

    test('refuse une colonne d\'une autre feuille', () async {
      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {
              'row': 1,
              'column_id': await book.columnId('Nom', book.team),
              'value': 'x',
            },
          ],
        }),
        contains('Sheet "Tâches" has no column with the identifier'),
      );
    });

    test('refuse une ligne qui n\'existe pas en donnant l\'étendue', () async {
      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {'row': 9, 'column_id': await book.columnId('Budget'), 'value': 1},
          ],
        }),
        allOf(
          contains('has no row 9'),
          contains('from 1 to 5'),
          contains('add_rows'),
        ),
      );
    });

    test('refuse une liste vide', () async {
      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': <Object?>[],
        }),
        '"cells" is empty.',
      );
    });
  });

  group('set_style', () {
    test('met en forme toute la colonne', () async {
      final output = await book.run('set_style', {
        'column_id': await book.columnId('Budget'),
        'bold': true,
        'align': 'center',
        'font': 'mono',
        'font_size': 12,
        'text_color': '#B3261E',
        'fill_color': 'default',
        'border': 'box',
        'wrap': true,
        'number_format': 'currency',
        'decimals': 2,
      });

      expect(output['styled'], 'whole column');
      expect(
        (await book.column('Budget')).style,
        const CellStyle(
          bold: true,
          align: TextAlignment.center,
          font: CellFont.mono,
          fontSize: 12,
          textColor: 0xFFB3261E,
          fillColor: 0,
          border: CellBorder.box,
          wrap: true,
          numberFormat: NumberDisplay.currency,
          decimals: 2,
        ),
      );
    });

    test('met en forme les cellules de certaines lignes seulement', () async {
      final output = await book.run('set_style', {
        'column_id': await book.columnId('Tâche'),
        'rows': [3, 1],
        'italic': true,
      });

      expect(output['styled'], 'cells');
      expect(output['rows'], [1, 3]);
      final tache = await book.column('Tâche');
      final rows = await book.rows();
      expect(rows[0].styles[tache.id], const CellStyle(italic: true));
      expect(rows[1].styles[tache.id], isNull);
      expect(rows[2].styles[tache.id], const CellStyle(italic: true));
      expect(tache.style, CellStyle.none);
    });

    test('règle l\'affichage des booléens et des pourcentages', () async {
      await book.run('set_style', {
        'column_id': await book.columnId('Validé'),
        'boolean_display': 'toggle',
      });
      await book.run('set_style', {
        'column_id': await book.columnId('Avancement'),
        'percent_display': 'bar',
      });

      expect(
        (await book.column('Validé')).style.boolDisplay,
        BoolDisplay.toggle,
      );
      expect(
        (await book.column('Avancement')).style.percentDisplay,
        PercentDisplay.bar,
      );
    });

    test('refuse un appel sans propriété de style', () async {
      expect(
        await book.rejection('set_style', {
          'column_id': await book.columnId('Budget'),
        }),
        'Give at least one style property to change.',
      );
    });

    test('refuse une couleur, une taille ou un choix inconnus', () async {
      final column = await book.columnId('Budget');
      expect(
        await book.rejection('set_style', {
          'column_id': column,
          'text_color': 'rouge',
        }),
        '"text_color" must be "#RRGGBB" or "default".',
      );
      expect(
        await book.rejection('set_style', {
          'column_id': column,
          'font_size': 13,
        }),
        contains('"font_size" must be one of: 8, 9, 10'),
      );
      expect(
        await book.rejection('set_style', {
          'column_id': column,
          'align': 'top',
        }),
        '"align" must be one of: left, center, right.',
      );
      expect(
        await book.rejection('set_style', {'column_id': column, 'decimals': 9}),
        '"decimals" must be between -1 and 6.',
      );
      expect((await book.column('Budget')).style, CellStyle.none);
    });

    test('refuse une ligne qui n\'existe pas', () async {
      expect(
        await book.rejection('set_style', {
          'column_id': await book.columnId('Budget'),
          'rows': [1, 12],
          'bold': true,
        }),
        contains('has no row 12'),
      );
      expect((await book.rows()).first.styles, isEmpty);
    });
  });
}
