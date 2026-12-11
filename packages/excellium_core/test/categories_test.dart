import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

/// A cell holds its categories by their identifier: naming one the column
/// does not have defines it, renaming one writes the column alone, and
/// deleting one leaves in the cells an identifier that counts for nothing.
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
  Future<List<List<String>>> categoryNamesIn(ColumnDef column) async => [
    for (final row in await rows()) column.categoryNamesOf(row[column.id]),
  ];
  Future<String> idOf(Future<ColumnDef> column, String name) async =>
      (await column).categoryNamed(name)!.id;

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
      CategoryValue.ofNewCategories(['À faire']),
    );
    await service.setValue(
      all[1],
      await status(),
      CategoryValue.ofNewCategories(['Terminé']),
    );
    await service.setValue(
      all[0],
      await tags(),
      CategoryValue.ofNewCategories(['Design', 'Urgent']),
    );
    await service.setValue(
      all[1],
      await tags(),
      CategoryValue.single(await idOf(tags(), 'Urgent')),
    );
    service.history.clear();
  });

  group('écrire une catégorie la déclare sur sa colonne', () {
    test('une valeur donnée à une cellule ajoute ses catégories nouvelles, '
        'dans l\'ordre où elles viennent', () async {
      expect((await status()).categoryNames, ['À faire', 'Terminé']);
      expect((await tags()).categoryNames, ['Design', 'Urgent']);

      await service.setValue(
        (await rows())[2],
        await tags(),
        categoryValueNaming([
          'Client',
          'Urgent',
          'Bloqué',
        ], (await tags()).categories),
      );

      expect((await tags()).categoryNames, [
        'Design',
        'Urgent',
        'Client',
        'Bloqué',
      ]);
    });

    test('un texte saisi dans une colonne de catégories aussi', () async {
      await service.enterText((await rows())[2], await status(), ' En cours ');

      expect((await status()).categoryNames, [
        'À faire',
        'Terminé',
        'En cours',
      ]);
      expect((await categoryNamesIn(await status()))[2], ['En cours']);
    });

    test('une ligne créée avec une catégorie nouvelle aussi', () async {
      await service.addRowWith(sheet.id, {
        (await status()).id: CategoryValue.ofNewCategories(['Bloqué']),
      });

      expect((await status()).categoryNames, ['À faire', 'Terminé', 'Bloqué']);
    });

    test('cocher une catégorie nouvelle dans une cellule aussi', () async {
      await service.toggleCellCategory(
        (await rows())[2],
        await tags(),
        'Client',
      );

      expect((await tags()).categoryNames, ['Design', 'Urgent', 'Client']);
    });

    test('une catégorie déjà connue ne change rien à la colonne', () async {
      final before = await status();

      await service.setValue(
        (await rows())[2],
        before,
        CategoryValue.single(await idOf(status(), 'Terminé')),
      );

      expect(await status(), before);
    });

    test('la colonne garde une catégorie que plus aucune cellule ne '
        'porte', () async {
      await service.setValue(
        (await rows())[0],
        await status(),
        CategoryValue.single(await idOf(status(), 'Terminé')),
      );
      await service.setValue((await rows())[1], await status(), null);

      expect((await status()).categoryNames, ['À faire', 'Terminé']);
    });

    test('annuler l\'écriture retire aussi la catégorie qu\'elle avait '
        'apportée, en une étape', () async {
      await service.setValue(
        (await rows())[2],
        await status(),
        CategoryValue.ofNewCategories(['Bloqué']),
      );

      await service.history.undo();

      expect((await status()).categoryNames, ['À faire', 'Terminé']);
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

      expect((await title()).categoryNames, ['Refonte', 'Maquette']);
      expect(await categoryNamesIn(await title()), [
        ['Refonte'],
        ['Maquette'],
        ['Refonte'],
      ]);
    });

    test('une colonne Texte devenue Catégorie multiple déclare chaque '
        'catégorie de ses listes', () async {
      final all = await rows();
      await service.setValue(all[0], await title(), const TextValue('A, B'));
      await service.setValue(all[1], await title(), const TextValue('B; C'));

      await service.changeColumnType(await title(), ColumnType.multiCategory);

      expect((await title()).categoryNames, ['A', 'B', 'C']);
    });

    test('passer de Catégorie multiple à Catégorie unique garde dans chaque '
        'cellule la catégorie qu\'elle montre en premier', () async {
      await service.reorderCategories(await tags(), [
        await idOf(tags(), 'Urgent'),
        await idOf(tags(), 'Design'),
      ]);

      await service.changeColumnType(await tags(), ColumnType.singleCategory);

      expect(await categoryNamesIn(await tags()), [
        ['Urgent'],
        ['Urgent'],
        <String>[],
      ]);
    });

    test('passer de Catégorie multiple à Catégorie unique garde toutes les '
        'catégories de la colonne', () async {
      await service.changeColumnType(await tags(), ColumnType.singleCategory);

      expect((await tags()).categoryNames, ['Design', 'Urgent']);
      expect(await categoryNamesIn(await tags()), [
        ['Design'],
        ['Urgent'],
        <String>[],
      ]);
    });

    test('un groupe par catégorie de la colonne, même sans ligne', () async {
      await service.addCategory(await status(), 'En cours');

      final groups = groupRows(
        column: await status(),
        shown: await rows(),
        all: await rows(),
      );

      expect(groups.map((group) => group.categoryId), [
        await idOf(status(), 'À faire'),
        await idOf(status(), 'Terminé'),
        await idOf(status(), 'En cours'),
      ]);
      expect(groups.last.rows, isEmpty);
    });
  });

  group('supprimer une catégorie', () {
    test('la retire de la colonne : les cellules qui la portaient ne portent '
        'plus rien, sans être écrites ni toucher aux autres', () async {
      final valuesBefore = await valuesOf(await status());

      final done = await service.deleteCategory(
        await status(),
        await idOf(status(), 'À faire'),
      );

      expect(done, isTrue);
      expect((await status()).categoryNames, ['Terminé']);
      expect(await categoryNamesIn(await status()), [
        <String>[],
        ['Terminé'],
        <String>[],
      ]);
      expect(await valuesOf(await status()), valuesBefore);
      expect((await tags()).categoryNames, ['Design', 'Urgent']);
    });

    test('dans une colonne à catégories multiples, les cellules gardent leurs '
        'autres catégories', () async {
      await service.deleteCategory(await tags(), await idOf(tags(), 'Urgent'));

      expect((await tags()).categoryNames, ['Design']);
      expect(await categoryNamesIn(await tags()), [
        ['Design'],
        <String>[],
        <String>[],
      ]);
    });

    test('une catégorie nouvelle du même nom a un autre identifiant : les '
        'cellules de la catégorie supprimée ne la portent pas', () async {
      final deletedId = await idOf(status(), 'À faire');
      await service.deleteCategory(await status(), deletedId);

      await service.setValue(
        (await rows())[2],
        await status(),
        CategoryValue.ofNewCategories(['À faire']),
      );

      expect(await idOf(status(), 'À faire'), isNot(deletedId));
      expect(await categoryNamesIn(await status()), [
        <String>[],
        ['Terminé'],
        ['À faire'],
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
      final toDo = await idOf(status(), 'À faire');
      final done = await idOf(status(), 'Terminé');
      final urgent = await idOf(tags(), 'Urgent');
      await service.saveView(
        sheet.id,
        ViewSpec(
          query: RowQuery(
            filters: {
              statusId: CategoryAnyOf([toDo, done]),
              tagsId: CategoryAnyOf([urgent]),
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
              statusId: CategoryAnyOf([toDo]),
            },
          ),
        ),
        name: 'À faire',
      );

      await service.deleteCategory(await status(), toDo);

      final views = await store.views.getViews(sheet.id);
      expect(views.first.spec.query.filters, {
        statusId: CategoryAnyOf([done]),
        tagsId: CategoryAnyOf([urgent]),
        titleId: const TextContains('a'),
      });
      expect(views.last.spec.query.filters, isEmpty);
    });

    test('annuler rend la catégorie, les cellules et les vues, en une '
        'étape', () async {
      final statusId = (await status()).id;
      final toDo = await idOf(status(), 'À faire');
      await service.saveView(
        sheet.id,
        ViewSpec(
          query: RowQuery(
            filters: {
              statusId: CategoryAnyOf([toDo]),
            },
          ),
        ),
        name: 'À faire',
      );
      service.history.clear();

      await service.deleteCategory(await status(), toDo);
      await service.history.undo();

      expect((await status()).categoryNames, ['À faire', 'Terminé']);
      expect(await categoryNamesIn(await status()), [
        ['À faire'],
        ['Terminé'],
        <String>[],
      ]);
      expect((await store.views.getViews(sheet.id)).single.spec.query.filters, {
        statusId: CategoryAnyOf([toDo]),
      });
      expect(service.history.canUndo, isFalse);
    });
  });

  group('renommer une catégorie', () {
    test('elle garde sa place dans la colonne, et les cellules qui la '
        'portaient portent le nouveau nom, sans être écrites', () async {
      final valuesBefore = await valuesOf(await status());

      final done = await service.renameCategory(
        await status(),
        await idOf(status(), 'À faire'),
        'À trier',
      );

      expect(done, isTrue);
      expect((await status()).categoryNames, ['À trier', 'Terminé']);
      expect(await categoryNamesIn(await status()), [
        ['À trier'],
        ['Terminé'],
        <String>[],
      ]);
      expect(await valuesOf(await status()), valuesBefore);
      expect((await tags()).categoryNames, ['Design', 'Urgent']);
    });

    test('dans une colonne à catégories multiples, les cellules gardent leurs '
        'autres catégories, dans le même ordre', () async {
      await service.renameCategory(
        await tags(),
        await idOf(tags(), 'Design'),
        'Graphisme',
      );

      expect((await tags()).categoryNames, ['Graphisme', 'Urgent']);
      expect(await categoryNamesIn(await tags()), [
        ['Graphisme', 'Urgent'],
        ['Urgent'],
        <String>[],
      ]);
    });

    test('le nouveau nom perd ses espaces de bord', () async {
      await service.renameCategory(
        await status(),
        await idOf(status(), 'Terminé'),
        '  Fini ',
      );

      expect((await status()).categoryNames, ['À faire', 'Fini']);
      expect((await categoryNamesIn(await status()))[1], ['Fini']);
    });

    test('changer seulement la casse est un renommage', () async {
      expect(
        await service.renameCategory(
          await status(),
          await idOf(status(), 'À faire'),
          'À FAIRE',
        ),
        isTrue,
      );

      expect((await status()).categoryNames, ['À FAIRE', 'Terminé']);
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
          await service.renameCategory(
            before,
            before.categoryNamed(category)?.id ?? category,
            newName,
          ),
          isFalse,
        );

        expect(await status(), before);
        expect(await valuesOf(await status()), valuesBefore);
        expect(service.history.canUndo, isFalse);
      });
    }

    test('les filtres des vues enregistrées la citent toujours', () async {
      final statusId = (await status()).id;
      final tagsId = (await tags()).id;
      final toDo = await idOf(status(), 'À faire');
      final filters = {
        statusId: CategoryAnyOf([toDo, await idOf(status(), 'Terminé')]),
        tagsId: CategoryAnyOf([await idOf(tags(), 'Urgent')]),
      };
      await service.saveView(
        sheet.id,
        ViewSpec(query: RowQuery(filters: filters)),
        name: 'Suivi',
      );

      await service.renameCategory(await status(), toDo, 'À trier');

      expect(
        (await store.views.getViews(sheet.id)).single.spec.query.filters,
        filters,
      );
    });

    test('il part de la colonne enregistrée : une copie périmée ne défait pas '
        'une catégorie ajoutée entre-temps', () async {
      final stale = await status();
      await service.addCategory(stale, 'Bloqué');

      await service.renameCategory(
        stale,
        await idOf(status(), 'À faire'),
        'À trier',
      );

      expect((await status()).categoryNames, ['À trier', 'Terminé', 'Bloqué']);
    });

    test('annuler rend l\'ancien nom à la colonne et aux cellules, en une '
        'étape', () async {
      await service.renameCategory(
        await status(),
        await idOf(status(), 'À faire'),
        'À trier',
      );
      await service.history.undo();

      expect((await status()).categoryNames, ['À faire', 'Terminé']);
      expect(await categoryNamesIn(await status()), [
        ['À faire'],
        ['Terminé'],
        <String>[],
      ]);
      expect(service.history.canUndo, isFalse);
    });
  });

  group('réordonner les catégories', () {
    test('change l\'ordre de la colonne sans toucher aux cellules', () async {
      final valuesBefore = await valuesOf(await tags());

      await service.reorderCategories(await tags(), [
        await idOf(tags(), 'Urgent'),
        await idOf(tags(), 'Design'),
      ]);

      expect((await tags()).categoryNames, ['Urgent', 'Design']);
      expect(await valuesOf(await tags()), valuesBefore);
    });

    test('une cellule montre ses catégories dans l\'ordre de la colonne, pas '
        'dans celui de leur saisie', () async {
      final design = await idOf(tags(), 'Design');
      final urgent = await idOf(tags(), 'Urgent');
      await service.setValue(
        (await rows())[1],
        await tags(),
        CategoryValue([urgent, design]),
      );
      final [enteredDesignFirst, enteredUrgentFirst, _] = await valuesOf(
        await tags(),
      );

      expect(enteredUrgentFirst, enteredDesignFirst);
      expect(await categoryNamesIn(await tags()), [
        ['Design', 'Urgent'],
        ['Design', 'Urgent'],
        <String>[],
      ]);

      await service.reorderCategories(await tags(), [urgent, design]);

      expect(await categoryNamesIn(await tags()), [
        ['Urgent', 'Design'],
        ['Urgent', 'Design'],
        <String>[],
      ]);
    });

    test('les groupes suivent le nouvel ordre', () async {
      final toDo = await idOf(status(), 'À faire');
      final done = await idOf(status(), 'Terminé');
      await service.reorderCategories(await status(), [done, toDo]);

      final groups = groupRows(
        column: await status(),
        shown: await rows(),
        all: await rows(),
      );

      expect(groups.map((group) => group.categoryId), [done, toDo]);
    });

    test('annuler rend l\'ordre d\'avant, en une étape', () async {
      await service.reorderCategories(await status(), [
        await idOf(status(), 'Terminé'),
        await idOf(status(), 'À faire'),
      ]);
      await service.history.undo();

      expect((await status()).categoryNames, ['À faire', 'Terminé']);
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

  group('couleur des puces', () {
    test('une catégorie reçoit une couleur, en change, puis revient à celle '
        'par défaut', () async {
      final toDo = await idOf(status(), 'À faire');
      final done = await idOf(status(), 'Terminé');
      await service.setPillColor(await status(), toDo, 0xFFFFD4CF);
      expect((await status()).pillColors, {toDo: 0xFFFFD4CF});

      await service.setPillColor(await status(), done, 0xFFC9EACF);
      await service.setPillColor(await status(), toDo, 0xFFF8C396);
      expect((await status()).pillColors, {done: 0xFFC9EACF, toDo: 0xFFF8C396});

      await service.setPillColor(await status(), toDo, null);
      expect((await status()).pillColors, {done: 0xFFC9EACF});
      expect((await tags()).pillColors, isEmpty);
    });

    test('chaque changement s\'annule', () async {
      final toDo = await idOf(status(), 'À faire');
      await service.setPillColor(await status(), toDo, 0xFFFFD4CF);
      await service.setPillColor(await status(), toDo, null);

      await service.history.undo();
      expect((await status()).pillColors, {toDo: 0xFFFFD4CF});
      await service.history.undo();
      expect((await status()).pillColors, isEmpty);
    });

    test('renommer une catégorie lui garde sa couleur', () async {
      final design = await idOf(tags(), 'Design');
      await service.setPillColor(await tags(), design, 0xFFE9D7FA);

      await service.renameCategory(await tags(), design, 'Graphisme');

      expect((await tags()).pillColors, {design: 0xFFE9D7FA});
    });

    test('supprimer une catégorie supprime sa couleur, que l\'annulation '
        'rend', () async {
      final toDo = await idOf(status(), 'À faire');
      final done = await idOf(status(), 'Terminé');
      await service.setPillColor(await status(), toDo, 0xFFFFD4CF);
      await service.setPillColor(await status(), done, 0xFFC9EACF);

      await service.deleteCategory(await status(), toDo);
      expect((await status()).pillColors, {done: 0xFFC9EACF});

      await service.history.undo();
      expect((await status()).pillColors, {toDo: 0xFFFFD4CF, done: 0xFFC9EACF});
    });
  });
}
