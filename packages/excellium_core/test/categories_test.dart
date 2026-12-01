import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

/// A category is always one of those of its column: writing one the column
/// does not have adds it, and deleting one takes it away from the cells too.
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
}
