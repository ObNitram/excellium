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
      ]);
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

    test('refuse un type que le modèle ne peut pas choisir, sans rien '
        'créer', () async {
      final message = await book.rejection('create_sheet', {
        'name': 'Clients',
        'columns': [
          {'name': 'Société', 'type': 'reference'},
        ],
      });

      expect(message, contains('"reference" is not a column type'));
      expect(message, contains('single_category'));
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

    test('refuse un type inconnu sans ajouter de colonne', () async {
      await book.rejection('add_column', {
        'sheet_id': book.team.id.value,
        'type': 'couleur',
      });

      expect(await book.columns(book.team), hasLength(2));
    });
  });

  group('add_reference_column', () {
    test('ajoute à droite une colonne liée à une autre feuille, une ligne '
        'par cellule', () async {
      final output = await book.run('add_reference_column', {
        'sheet_id': book.team.id.value,
        'linked_sheet_id': book.tasks.id.value,
        'name': 'Tâche principale',
      });

      final added = (await book.columns(book.team)).last;
      expect(added.label, 'Tâche principale');
      expect(added.type, ColumnType.reference);
      expect(added.reference, ReferenceConfig(targetSheetId: book.tasks.id));
      expect(output, {
        'column_id': added.id.value,
        'letter': 'C',
        'name': 'Tâche principale',
        'type': 'reference',
        'linked_sheet_id': book.tasks.id.value,
        'several_rows_per_cell': false,
      });
      expect(await book.columnTexts('Tâche principale', book.team), [
        '',
        '',
        '',
      ]);
    });

    test('peut autoriser plusieurs lignes par cellule et choisir les '
        'colonnes de recherche', () async {
      final nom = await book.column('Nom', book.team);
      final pole = await book.column('Pôle', book.team);

      final output = await book.run('add_reference_column', {
        'sheet_id': book.tasks.id.value,
        'linked_sheet_id': book.team.id.value,
        'name': 'Participants',
        'several_rows_per_cell': true,
        'search_column_ids': [pole.id.value, nom.id.value],
      });

      expect(output['several_rows_per_cell'], isTrue);
      expect(
        (await book.column('Participants')).reference,
        ReferenceConfig(
          targetSheetId: book.team.id,
          cardinality: Cardinality.many,
          searchColumnIds: [pole.id, nom.id],
        ),
      );
    });

    test('sans nom, la colonne porte sa lettre', () async {
      final output = await book.run('add_reference_column', {
        'sheet_id': book.team.id.value,
        'linked_sheet_id': book.tasks.id.value,
      });

      expect(output['name'], 'C');
    });

    test('la structure du classeur décrit ensuite le lien', () async {
      await book.run('add_reference_column', {
        'sheet_id': book.team.id.value,
        'linked_sheet_id': book.tasks.id.value,
        'name': 'Tâches suivies',
        'several_rows_per_cell': true,
      });

      final structure = await book.run('get_workbook_structure');
      final teamColumns =
          ((structure['sheets']! as List).first as Map)['columns']! as List;
      expect(teamColumns.last, {
        'id': await book.columnId('Tâches suivies', book.team),
        'letter': 'C',
        'name': 'Tâches suivies',
        'type': 'reference',
        'linked_sheet_id': book.tasks.id.value,
        'several_rows_per_cell': true,
      });
    });

    test('refuse de lier une feuille à elle-même, sans ajouter de '
        'colonne', () async {
      expect(
        await book.rejection('add_reference_column', {
          'sheet_id': book.team.id.value,
          'linked_sheet_id': book.team.id.value,
        }),
        'A reference column points to the rows of another sheet: sheet '
        '"Équipe" cannot be linked to itself.',
      );
      expect(await book.columns(book.team), hasLength(2));
    });

    test('refuse une feuille liée inconnue', () async {
      expect(
        await book.rejection('add_reference_column', {
          'sheet_id': book.team.id.value,
          'linked_sheet_id': 'nope',
        }),
        contains('No sheet has the identifier "nope"'),
      );
      expect(await book.columns(book.team), hasLength(2));
    });

    test('refuse une colonne de recherche qui n\'est pas dans la feuille '
        'liée', () async {
      expect(
        await book.rejection('add_reference_column', {
          'sheet_id': book.tasks.id.value,
          'linked_sheet_id': book.team.id.value,
          'search_column_ids': [await book.columnId('Budget')],
        }),
        contains('Sheet "Équipe" has no column with the identifier'),
      );
      expect(await book.columns(), hasLength(10));
    });

    test('refuse un appel sans feuille liée', () async {
      expect(
        await book.rejection('add_reference_column', {
          'sheet_id': book.team.id.value,
        }),
        '"linked_sheet_id" is required.',
      );
    });

    test('s\'annule d\'un coup dans un groupe', () async {
      await book.service.history.group(
        () => book.run('add_reference_column', {
          'sheet_id': book.team.id.value,
          'linked_sheet_id': book.tasks.id.value,
          'name': 'Tâche principale',
        }),
      );

      expect(await book.service.undo(), isTrue);
      expect(await book.columns(book.team), hasLength(2));
      expect(book.service.history.canUndo, isFalse);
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

    test('refuse le type Référence en renvoyant vers son outil', () async {
      expect(
        await book.rejection('change_column_type', {
          'column_id': await book.columnId('Budget'),
          'type': 'reference',
        }),
        allOf(
          contains('"reference" is not a column type this tool can set'),
          contains('use add_reference_column'),
        ),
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

      expect(await book.cell(4, 'Statut'), CategoryValue.single('Bloqué'));
      expect(
        await book.cell(4, 'Étiquettes'),
        CategoryValue(['Client', 'Urgent']),
      );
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

    test('refuse d\'écrire dans une colonne Référence ou Formule', () async {
      for (final name in ['Responsable', 'Double']) {
        expect(
          await book.rejection('add_rows', {
            'sheet_id': book.tasks.id.value,
            'column_ids': [await book.columnId(name)],
            'rows': [
              ['x'],
            ],
          }),
          contains('its cells cannot be set'),
        );
      }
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
