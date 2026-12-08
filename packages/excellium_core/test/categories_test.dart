import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

/// A category is always one of those of its column: writing one the column
/// does not have adds it, and deleting or renaming one also changes the cells
/// that hold it.
void main() {
  late InMemoryStore store;
  late WorkbookService service;
  late Sheet sheet;

  Future<List<ColumnDef>> columns() => store.columns.getColumns(sheet.id);
  Future<List<SheetRow>> rows() => store.rows.getRows(sheet.id);
  Future<ColumnDef> title() async => (await columns())[0];
  Future<ColumnDef> status() async => (await columns())[1];
  Future<ColumnDef> tags() async => (await columns())[2];
  Future<List<CellValue?>> valuesOf(ColumnDef column) async => [
    for (final row in await rows()) row[column.id],
  ];

  /// "Tâches": Titre (text), Statut (single category), Étiquettes (multiple
  /// categories); three rows, the last one empty.
  setUp(() async {
    store = InMemoryStore();
    service = WorkbookService(store);
    sheet = await service.createSheet(
      name: 'Tâches',
      columnCount: 3,
      rowCount: 3,
    );
    final created = await columns();
    await service.changeColumnType(created[1], ColumnType.singleCategory);
    await service.changeColumnType(created[2], ColumnType.multiCategory);
    final all = await rows();
    await service.setValue(
      all[0],
      await status(),
      CategoryValue.single('À faire'),
    );
    await service.setValue(
      all[1],
      await status(),
      CategoryValue.single('Terminé'),
    );
    await service.setValue(
      all[0],
      await tags(),
      CategoryValue(['Design', 'Urgent']),
    );
    await service.setValue(all[1], await tags(), CategoryValue(['Urgent']));
    service.history.clear();
  });

  group('écrire une catégorie la déclare sur sa colonne', () {
    test('une valeur donnée à une cellule ajoute ses catégories nouvelles, '
        'dans l\'ordre où elles viennent', () async {
      expect((await status()).options, ['À faire', 'Terminé']);
      expect((await tags()).options, ['Design', 'Urgent']);

      await service.setValue(
        (await rows())[2],
        await tags(),
        CategoryValue(['Client', 'Urgent', 'Bloqué']),
      );

      expect((await tags()).options, ['Design', 'Urgent', 'Client', 'Bloqué']);
    });

    test('un texte saisi dans une colonne de catégories aussi', () async {
      await service.enterText((await rows())[2], await status(), ' En cours ');

      expect((await status()).options, ['À faire', 'Terminé', 'En cours']);
      expect(
        (await valuesOf(await status()))[2],
        CategoryValue.single('En cours'),
      );
    });

    test('une ligne créée avec une catégorie nouvelle aussi', () async {
      await service.addRowWith(sheet.id, {
        (await status()).id: CategoryValue.single('Bloqué'),
      });

      expect((await status()).options, ['À faire', 'Terminé', 'Bloqué']);
    });

    test('cocher une catégorie nouvelle dans une cellule aussi', () async {
      await service.toggleCellCategory(
        (await rows())[2],
        await tags(),
        'Client',
      );

      expect((await tags()).options, ['Design', 'Urgent', 'Client']);
    });

    test('une catégorie déjà connue ne change rien à la colonne', () async {
      final before = await status();

      await service.setValue(
        (await rows())[2],
        before,
        CategoryValue.single('Terminé'),
      );

      expect(await status(), before);
    });

    test('la colonne garde une catégorie que plus aucune cellule ne '
        'porte', () async {
      await service.setValue(
        (await rows())[0],
        await status(),
        CategoryValue.single('Terminé'),
      );
      await service.setValue((await rows())[1], await status(), null);

      expect((await status()).options, ['À faire', 'Terminé']);
    });

    test('annuler l\'écriture retire aussi la catégorie qu\'elle avait '
        'apportée, en une étape', () async {
      await service.setValue(
        (await rows())[2],
        await status(),
        CategoryValue.single('Bloqué'),
      );

      await service.history.undo();

      expect((await status()).options, ['À faire', 'Terminé']);
      expect((await valuesOf(await status()))[2], isNull);
      expect(service.history.canUndo, isFalse);
    });

    test('une colonne Texte devenue Catégorie unique a pour catégories ses '
        'valeurs, dans l\'ordre des lignes et sans doublon', () async {
      final all = await rows();
      for (final (index, text) in ['Refonte', 'Maquette', 'Refonte'].indexed) {
        await service.setValue(all[index], await title(), TextValue(text));
      }

      await service.changeColumnType(await title(), ColumnType.singleCategory);

      expect((await title()).options, ['Refonte', 'Maquette']);
      expect(await valuesOf(await title()), [
        CategoryValue.single('Refonte'),
        CategoryValue.single('Maquette'),
        CategoryValue.single('Refonte'),
      ]);
    });

    test('une colonne Texte devenue Catégorie multiple déclare chaque '
        'catégorie de ses listes', () async {
      final all = await rows();
      await service.setValue(all[0], await title(), const TextValue('A, B'));
      await service.setValue(all[1], await title(), const TextValue('B; C'));

      await service.changeColumnType(await title(), ColumnType.multiCategory);

      expect((await title()).options, ['A', 'B', 'C']);
    });

    test('passer de Catégorie multiple à Catégorie unique garde toutes les '
        'catégories de la colonne', () async {
      await service.changeColumnType(await tags(), ColumnType.singleCategory);

      expect((await tags()).options, ['Design', 'Urgent']);
      expect(await valuesOf(await tags()), [
        CategoryValue.single('Design'),
        CategoryValue.single('Urgent'),
        null,
      ]);
    });

    test('un groupe par catégorie de la colonne, même sans ligne', () async {
      await service.addCategory(await status(), 'En cours');

      final groups = groupRows(
        column: await status(),
        shown: await rows(),
        all: await rows(),
      );

      expect(groups.map((group) => group.category), [
        'À faire',
        'Terminé',
        'En cours',
      ]);
      expect(groups.last.rows, isEmpty);
    });
  });

  group('supprimer une catégorie', () {
    test('la retire de la colonne et vide les cellules qui la portaient, sans '
        'toucher aux autres', () async {
      final done = await service.deleteCategory(await status(), 'À faire');

      expect(done, isTrue);
      expect((await status()).options, ['Terminé']);
      expect(await valuesOf(await status()), [
        null,
        CategoryValue.single('Terminé'),
        null,
      ]);
      expect((await tags()).options, ['Design', 'Urgent']);
    });

    test('dans une colonne à catégories multiples, les cellules gardent leurs '
        'autres catégories', () async {
      await service.deleteCategory(await tags(), 'Urgent');

      expect((await tags()).options, ['Design']);
      expect(await valuesOf(await tags()), [
        CategoryValue(['Design']),
        null,
        null,
      ]);
    });

    test('une catégorie que la colonne n\'a pas : rien ne change, rien à '
        'annuler', () async {
      final before = await status();

      expect(await service.deleteCategory(before, 'Inconnue'), isFalse);

      expect(await status(), before);
      expect(service.history.canUndo, isFalse);
    });

    test('elle sort des filtres des vues enregistrées ; un filtre qui ne '
        'citait qu\'elle disparaît', () async {
      final statusId = (await status()).id;
      final tagsId = (await tags()).id;
      final titleId = (await title()).id;
      await service.saveView(
        sheet.id,
        ViewSpec(
          query: RowQuery(
            filters: {
              statusId: CategoryAnyOf(['À faire', 'Terminé']),
              tagsId: CategoryAnyOf(['Urgent']),
              titleId: const TextContains('a'),
            },
          ),
        ),
        name: 'Suivi',
      );
      await service.saveView(
        sheet.id,
        ViewSpec(
          query: RowQuery(
            filters: {
              statusId: CategoryAnyOf(['À faire']),
            },
          ),
        ),
        name: 'À faire',
      );

      await service.deleteCategory(await status(), 'À faire');

      final views = await store.views.getViews(sheet.id);
      expect(views.first.spec.query.filters, {
        statusId: CategoryAnyOf(['Terminé']),
        tagsId: CategoryAnyOf(['Urgent']),
        titleId: const TextContains('a'),
      });
      expect(views.last.spec.query.filters, isEmpty);
    });

    test('annuler rend la catégorie, les cellules et les vues, en une '
        'étape', () async {
      final statusId = (await status()).id;
      await service.saveView(
        sheet.id,
        ViewSpec(
          query: RowQuery(
            filters: {
              statusId: CategoryAnyOf(['À faire']),
            },
          ),
        ),
        name: 'À faire',
      );
      service.history.clear();

      await service.deleteCategory(await status(), 'À faire');
      await service.history.undo();

      expect((await status()).options, ['À faire', 'Terminé']);
      expect(await valuesOf(await status()), [
        CategoryValue.single('À faire'),
        CategoryValue.single('Terminé'),
        null,
      ]);
      expect((await store.views.getViews(sheet.id)).single.spec.query.filters, {
        statusId: CategoryAnyOf(['À faire']),
      });
      expect(service.history.canUndo, isFalse);
    });
  });

  group('renommer une catégorie', () {
    test('elle garde sa place dans la colonne, et les cellules qui la '
        'portaient portent le nouveau nom', () async {
      final done = await service.renameCategory(
        await status(),
        'À faire',
        'À trier',
      );

      expect(done, isTrue);
      expect((await status()).options, ['À trier', 'Terminé']);
      expect(await valuesOf(await status()), [
        CategoryValue.single('À trier'),
        CategoryValue.single('Terminé'),
        null,
      ]);
      expect((await tags()).options, ['Design', 'Urgent']);
    });

    test('dans une colonne à catégories multiples, les cellules gardent leurs '
        'autres catégories, dans le même ordre', () async {
      await service.renameCategory(await tags(), 'Design', 'Graphisme');

      expect((await tags()).options, ['Graphisme', 'Urgent']);
      expect(await valuesOf(await tags()), [
        CategoryValue(['Graphisme', 'Urgent']),
        CategoryValue(['Urgent']),
        null,
      ]);
    });

    test('le nouveau nom perd ses espaces de bord', () async {
      await service.renameCategory(await status(), 'Terminé', '  Fini ');

      expect((await status()).options, ['À faire', 'Fini']);
      expect((await valuesOf(await status()))[1], CategoryValue.single('Fini'));
    });

    test('changer seulement la casse est un renommage', () async {
      expect(
        await service.renameCategory(await status(), 'À faire', 'À FAIRE'),
        isTrue,
      );

      expect((await status()).options, ['À FAIRE', 'Terminé']);
    });

    final refusals = {
      'un nom vide': ('À faire', '   '),
      'le nom d\'une autre catégorie': ('À faire', 'Terminé'),
      'le même nom': ('À faire', ' À faire '),
      'une catégorie que la colonne n\'a pas': ('Inconnue', 'Bloqué'),
    };
    for (final MapEntry(key: refusal, value: (category, newName))
        in refusals.entries) {
      test('$refusal : refusé, rien ne change, rien à annuler', () async {
        final before = await status();
        final valuesBefore = await valuesOf(before);

        expect(
          await service.renameCategory(before, category, newName),
          isFalse,
        );

        expect(await status(), before);
        expect(await valuesOf(await status()), valuesBefore);
        expect(service.history.canUndo, isFalse);
      });
    }

    test('les filtres des vues enregistrées la citent sous son nouveau '
        'nom', () async {
      final statusId = (await status()).id;
      final tagsId = (await tags()).id;
      await service.saveView(
        sheet.id,
        ViewSpec(
          query: RowQuery(
            filters: {
              statusId: CategoryAnyOf(['À faire', 'Terminé']),
              tagsId: CategoryAnyOf(['Urgent']),
            },
          ),
        ),
        name: 'Suivi',
      );

      await service.renameCategory(await status(), 'À faire', 'À trier');

      expect((await store.views.getViews(sheet.id)).single.spec.query.filters, {
        statusId: CategoryAnyOf(['À trier', 'Terminé']),
        tagsId: CategoryAnyOf(['Urgent']),
      });
    });

    test('il part de la colonne enregistrée : une copie périmée ne défait pas '
        'une catégorie ajoutée entre-temps', () async {
      final stale = await status();
      await service.addCategory(stale, 'Bloqué');

      await service.renameCategory(stale, 'À faire', 'À trier');

      expect((await status()).options, ['À trier', 'Terminé', 'Bloqué']);
    });

    test('annuler rend l\'ancien nom à la colonne, aux cellules et aux vues, '
        'en une étape', () async {
      final statusId = (await status()).id;
      await service.saveView(
        sheet.id,
        ViewSpec(
          query: RowQuery(
            filters: {
              statusId: CategoryAnyOf(['À faire']),
            },
          ),
        ),
        name: 'À faire',
      );
      service.history.clear();

      await service.renameCategory(await status(), 'À faire', 'À trier');
      await service.history.undo();

      expect((await status()).options, ['À faire', 'Terminé']);
      expect(await valuesOf(await status()), [
        CategoryValue.single('À faire'),
        CategoryValue.single('Terminé'),
        null,
      ]);
      expect((await store.views.getViews(sheet.id)).single.spec.query.filters, {
        statusId: CategoryAnyOf(['À faire']),
      });
      expect(service.history.canUndo, isFalse);
    });
  });

  group('réordonner les catégories', () {
    test('change l\'ordre de la colonne sans toucher aux cellules', () async {
      await service.reorderCategories(await tags(), ['Urgent', 'Design']);

      expect((await tags()).options, ['Urgent', 'Design']);
      expect(await valuesOf(await tags()), [
        CategoryValue(['Design', 'Urgent']),
        CategoryValue(['Urgent']),
        null,
      ]);
    });

    test('les groupes suivent le nouvel ordre', () async {
      await service.reorderCategories(await status(), ['Terminé', 'À faire']);

      final groups = groupRows(
        column: await status(),
        shown: await rows(),
        all: await rows(),
      );

      expect(groups.map((group) => group.category), ['Terminé', 'À faire']);
    });

    test('annuler rend l\'ordre d\'avant, en une étape', () async {
      await service.reorderCategories(await status(), ['Terminé', 'À faire']);
      await service.history.undo();

      expect((await status()).options, ['À faire', 'Terminé']);
      expect(service.history.canUndo, isFalse);
    });
  });

  group('une vue oublie une catégorie supprimée', () {
    const column = ColumnId('statut');
    const other = ColumnId('autre');

    ViewSpec filteredOn(Map<ColumnId, FilterSpec> filters) =>
        ViewSpec(query: RowQuery(filters: filters));

    test('le filtre de la colonne ne la cite plus', () {
      final view = filteredOn({
        column: CategoryAnyOf(['A', 'B']),
        other: CategoryAnyOf(['A']),
      });

      expect(view.withoutCategory(column, 'A').query.filters, {
        column: CategoryAnyOf(['B']),
        other: CategoryAnyOf(['A']),
      });
    });

    test('un filtre qui ne citait qu\'elle disparaît', () {
      final view = filteredOn({
        column: CategoryAnyOf(['A']),
      });

      expect(view.withoutCategory(column, 'A').query.filters, isEmpty);
    });

    test('une vue qui ne la citait pas reste la même, tri et affichage '
        'compris', () {
      final view = ViewSpec(
        layout: const ViewLayout.kanban(column),
        query: RowQuery(
          sort: const SortSpec(column, ascending: false),
          filters: {
            column: CategoryAnyOf(['B']),
          },
        ),
        groupBy: column,
      );

      expect(view.withoutCategory(column, 'A'), view);
      expect(view.withoutCategory(other, 'B'), view);
    });
  });

  group('une vue suit une catégorie renommée', () {
    const column = ColumnId('statut');
    const other = ColumnId('autre');

    test('le filtre de la colonne la cite sous son nouveau nom, celui d\'une '
        'autre colonne ne change pas', () {
      final view = ViewSpec(
        query: RowQuery(
          filters: {
            column: CategoryAnyOf(['A', 'B']),
            other: CategoryAnyOf(['A']),
          },
        ),
      );

      expect(view.withRenamedCategory(column, 'A', 'C').query.filters, {
        column: CategoryAnyOf(['C', 'B']),
        other: CategoryAnyOf(['A']),
      });
    });

    test('une vue qui ne la citait pas reste la même, tri et affichage '
        'compris', () {
      final view = ViewSpec(
        layout: const ViewLayout.kanban(column),
        query: RowQuery(
          sort: const SortSpec(column, ascending: false),
          filters: {
            column: CategoryAnyOf(['B']),
          },
        ),
        groupBy: column,
      );

      expect(view.withRenamedCategory(column, 'A', 'C'), view);
      expect(view.withRenamedCategory(other, 'B', 'C'), view);
    });
  });

  group('couleur des puces', () {
    test('une catégorie reçoit une couleur, en change, puis revient à celle '
        'par défaut', () async {
      await service.setPillColor(await status(), 'À faire', 0xFFFFD4CF);
      expect((await status()).pillColors, {'À faire': 0xFFFFD4CF});

      await service.setPillColor(await status(), 'Terminé', 0xFFC9EACF);
      await service.setPillColor(await status(), 'À faire', 0xFFF8C396);
      expect((await status()).pillColors, {
        'Terminé': 0xFFC9EACF,
        'À faire': 0xFFF8C396,
      });

      await service.setPillColor(await status(), 'À faire', null);
      expect((await status()).pillColors, {'Terminé': 0xFFC9EACF});
      expect((await tags()).pillColors, isEmpty);
    });

    test('chaque changement s\'annule', () async {
      await service.setPillColor(await status(), 'À faire', 0xFFFFD4CF);
      await service.setPillColor(await status(), 'À faire', null);

      await service.history.undo();
      expect((await status()).pillColors, {'À faire': 0xFFFFD4CF});
      await service.history.undo();
      expect((await status()).pillColors, isEmpty);
    });

    test('renommer une catégorie lui garde sa couleur', () async {
      await service.setPillColor(await tags(), 'Design', 0xFFE9D7FA);

      await service.renameCategory(await tags(), 'Design', 'Graphisme');

      expect((await tags()).pillColors, {'Graphisme': 0xFFE9D7FA});
    });

    test('supprimer une catégorie supprime sa couleur, que l\'annulation '
        'rend', () async {
      await service.setPillColor(await status(), 'À faire', 0xFFFFD4CF);
      await service.setPillColor(await status(), 'Terminé', 0xFFC9EACF);

      await service.deleteCategory(await status(), 'À faire');
      expect((await status()).pillColors, {'Terminé': 0xFFC9EACF});

      await service.history.undo();
      expect((await status()).pillColors, {
        'À faire': 0xFFFFD4CF,
        'Terminé': 0xFFC9EACF,
      });
    });
  });
}
