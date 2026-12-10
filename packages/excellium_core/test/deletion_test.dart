import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

/// Also covers renaming a sheet and creating rows from a layout.
void main() {
  late InMemoryStore store;
  late WorkbookService service;
  late Sheet team;
  late Sheet tasks;

  Future<List<ColumnDef>> columns(Sheet sheet) =>
      store.columns.getColumns(sheet.id);
  Future<List<SheetRow>> rows(Sheet sheet) => store.rows.getRows(sheet.id);

  /// "Équipe" (Nom, Pôle; 2 people) and "Tâches" (Titre, Statut, Responsable →
  /// Équipe; 2 tasks, 1 empty row).
  setUp(() async {
    store = InMemoryStore();
    service = WorkbookService(store);

    team = await service.createSheet(
      name: 'Équipe',
      columnCount: 2,
      rowCount: 2,
    );
    final teamColumns = await columns(team);
    final people = await rows(team);
    await store.rows.setCell(
      people[0].id,
      teamColumns[0].id,
      const TextValue('Camille'),
    );
    await store.rows.setCell(
      people[1].id,
      teamColumns[0].id,
      const TextValue('Hugo'),
    );

    tasks = await service.createSheet(
      name: 'Tâches',
      columnCount: 3,
      rowCount: 3,
    );
    var cols = await columns(tasks);
    await service.changeColumnType(cols[1], ColumnType.singleCategory);
    await service.changeColumnType(cols[2], ColumnType.reference);
    cols = await columns(tasks);
    await service.configureReference(
      cols[2],
      ReferenceConfig(
        targetSheetId: team.id,
        cardinality: Cardinality.many,
        searchColumnIds: [teamColumns[0].id, teamColumns[1].id],
      ),
    );
    await store.columns.updateColumn(
      (await columns(tasks))[1].copyWith(
        categories: const [
          Category.identifiedByItsName('À faire'),
          Category.identifiedByItsName('Terminé'),
        ],
      ),
    );
    final taskRows = await rows(tasks);
    await store.rows.setCell(
      taskRows[0].id,
      cols[0].id,
      const TextValue('Maquette'),
    );
    await store.rows.setCell(
      taskRows[0].id,
      cols[1].id,
      CategoryValue.single('À faire'),
    );
    await store.rows.setCell(
      taskRows[0].id,
      cols[2].id,
      ReferenceValue([people[0].id, people[1].id]),
    );
    await store.rows.setCell(
      taskRows[1].id,
      cols[0].id,
      const TextValue('Import'),
    );
    await store.rows.setCell(
      taskRows[1].id,
      cols[2].id,
      ReferenceValue([people[1].id]),
    );
  });

  tearDown(() => store.close());

  group('feuille', () {
    test('renommer enlève les espaces autour du nom', () async {
      await service.renameSheet(tasks, '  Projets ');

      expect((await store.sheets.getSheets()).last.name, 'Projets');
    });

    test('un nom vide est refusé', () async {
      await service.renameSheet(tasks, '   ');

      expect((await store.sheets.getSheets()).last.name, 'Tâches');
    });

    test(
      'le nom d\'une autre feuille est refusé, majuscules comprises',
      () async {
        final others = (await store.sheets.getSheets()).first.name;
        service.history.clear();

        expect(await service.renameSheet(tasks, others.toUpperCase()), isFalse);
        expect((await store.sheets.getSheets()).last.name, 'Tâches');
        expect(service.history.canUndo, isFalse);
        expect(await service.renameSheet(tasks, 'Projets'), isTrue);
      },
    );

    test('un nom vide ou identique ne touche pas à l\'historique', () async {
      // An undone change, which must still be redoable.
      service.history.clear();
      await service.renameSheet(tasks, 'Projets');
      await service.history.undo();

      for (final name in ['   ', 'Tâches', '  Tâches ']) {
        await service.renameSheet(tasks, name);
        expect(service.history.canUndo, isFalse, reason: 'nom « $name »');
        expect(service.history.canRedo, isTrue, reason: 'nom « $name »');
      }
    });

    test('supprimer retire la feuille et son contenu', () async {
      expect(await service.deleteSheet(tasks.id), isTrue);

      expect((await store.sheets.getSheets()).map((s) => s.name), ['Équipe']);
      expect(await columns(tasks), isEmpty);
      expect(await rows(tasks), isEmpty);
    });

    test('la dernière feuille ne se supprime pas', () async {
      await service.deleteSheet(tasks.id);

      expect(await service.deleteSheet(team.id), isFalse);
      expect(await store.sheets.getSheets(), hasLength(1));
    });

    test('les références vers la feuille supprimée sont vidées', () async {
      await service.deleteSheet(team.id);

      final reference = (await columns(tasks))[2];
      expect(reference.type, ColumnType.reference);
      expect(reference.reference?.targetSheetId, isNull);
      expect(reference.reference?.searchColumnIds, isEmpty);
      expect(reference.reference?.cardinality, Cardinality.many);
      for (final row in await rows(tasks)) {
        expect(row[reference.id], isNull);
      }
      expect(
        (await rows(tasks))[0][(await columns(tasks))[0].id],
        const TextValue('Maquette'),
      );
    });
  });

  group('colonne', () {
    test('supprimer retire la colonne et ses cellules', () async {
      final status = (await columns(tasks))[1];

      expect(await service.deleteColumn(status), isTrue);

      final left = await columns(tasks);
      expect(left.map((c) => c.type), [ColumnType.text, ColumnType.reference]);
      expect(left.map((c) => c.position), [0, 1]);
      expect((await rows(tasks))[0].cells.containsKey(status.id), isFalse);
    });

    test('la dernière colonne ne se supprime pas', () async {
      final cols = await columns(team);
      expect(await service.deleteColumn(cols[0]), isTrue);

      expect(await service.deleteColumn(cols[1]), isFalse);
      expect(await columns(team), hasLength(1));
    });

    test('elle sort des colonnes de recherche des références', () async {
      final pole = (await columns(team))[1];

      await service.deleteColumn(pole);

      final reference = (await columns(tasks))[2].reference!;
      expect(reference.searchColumnIds, [(await columns(team))[0].id]);
      expect(reference.targetSheetId, team.id);
    });

    test('elle sort des vues enregistrées de la feuille', () async {
      final cols = await columns(tasks);
      final status = cols[1];
      await service.saveView(
        tasks.id,
        ViewSpec(
          layout: ViewLayout.kanban(status.id),
          query: RowQuery(
            sort: SortSpec(status.id, ascending: true),
            filters: {
              status.id: CategoryAnyOf(['À faire']),
              cols[0].id: const TextContains('a'),
            },
          ),
          hiddenColumnIds: [status.id, cols[2].id],
        ),
        name: 'Suivi',
      );
      await service.saveView(tasks.id, ViewSpec.full, name: 'Tout');

      await service.deleteColumn(status);

      final views = await store.views.getViews(tasks.id);
      expect(views.map((v) => v.name), ['Suivi', 'Tout']);
      final spec = views.first.spec;
      expect(spec.layout, const ViewLayout.kanban());
      expect(spec.query.sort, isNull);
      expect(spec.query.filters.keys, [cols[0].id]);
      expect(spec.hiddenColumnIds, {cols[2].id});
      expect(views.last.spec, ViewSpec.full);
    });
  });

  group('plusieurs colonnes', () {
    test('supprimer retire chacune, et s\'annule d\'un coup', () async {
      service.history.clear();
      final before = await columns(tasks);

      expect(await service.deleteColumns([before[0], before[1]]), isTrue);

      final left = await columns(tasks);
      expect(left.map((c) => c.id), [before[2].id]);
      expect(left.single.position, 0);
      expect((await rows(tasks))[0].cells.keys, [before[2].id]);

      await service.undo();
      expect((await columns(tasks)).map((c) => c.id), [
        for (final column in before) column.id,
      ]);
      expect((await rows(tasks))[0][before[0].id], const TextValue('Maquette'));
      expect(service.history.canUndo, isFalse);
    });

    test('toutes les colonnes d\'une feuille ne se suppriment pas, et rien '
        'n\'entre dans l\'historique', () async {
      service.history.clear();
      final teamColumns = await columns(team);

      expect(await service.deleteColumns(teamColumns), isFalse);
      expect(await columns(team), hasLength(2));
      expect(service.history.canUndo, isFalse);
    });

    test('elles sortent des colonnes de recherche des références', () async {
      await service.addColumn(team.id);
      final teamColumns = await columns(team);

      await service.deleteColumns([teamColumns[0], teamColumns[1]]);

      final reference = (await columns(tasks))[2].reference!;
      expect(reference.searchColumnIds, isEmpty);
      expect(reference.targetSheetId, team.id);
    });

    test('elles sortent des vues enregistrées de la feuille', () async {
      final cols = await columns(tasks);
      await service.saveView(
        tasks.id,
        ViewSpec(
          query: RowQuery(
            sort: SortSpec(cols[0].id, ascending: true),
            filters: {
              cols[1].id: CategoryAnyOf(['À faire']),
              cols[2].id: ReferenceAnyOf([(await rows(team))[0].id]),
            },
          ),
          hiddenColumnIds: [cols[0].id, cols[1].id],
        ),
        name: 'Suivi',
      );

      await service.deleteColumns([cols[0], cols[1]]);

      final spec = (await store.views.getViews(tasks.id)).single.spec;
      expect(spec.query.sort, isNull);
      expect(spec.query.filters.keys, [cols[2].id]);
      expect(spec.hiddenColumnIds, isEmpty);
    });
  });

  group('plusieurs lignes', () {
    test('supprimer resserre les rangs, et s\'annule d\'un coup', () async {
      service.history.clear();
      final before = await rows(tasks);

      await service.deleteRows([before[0], before[2]]);

      final after = await rows(tasks);
      expect(after.map((r) => r.id), [before[1].id]);
      expect(after.single.position, 0);

      await service.undo();
      final restored = await rows(tasks);
      expect(restored.map((r) => r.id), [for (final row in before) row.id]);
      expect(restored.map((r) => r.position), [0, 1, 2]);
      expect(service.history.canUndo, isFalse);
    });

    test('elles sortent des cellules Référence qui les visaient', () async {
      final people = await rows(team);
      final reference = (await columns(tasks))[2];

      await service.deleteRows(people);

      for (final row in await rows(tasks)) {
        expect(row[reference.id], isNull);
      }
    });
  });

  group('ligne', () {
    test('supprimer retire la ligne et resserre les rangs', () async {
      final before = await rows(tasks);

      await service.deleteRow(before[0]);

      final after = await rows(tasks);
      expect(after.map((r) => r.id), [before[1].id, before[2].id]);
      expect(after.map((r) => r.position), [0, 1]);
    });

    test('elle sort des cellules Référence qui la visaient', () async {
      final people = await rows(team);
      final reference = (await columns(tasks))[2];

      await service.deleteRow(people[1]);

      final after = await rows(tasks);
      // Another reference remained, so it is kept.
      expect(after[0][reference.id], ReferenceValue([people[0].id]));
      // It was the only reference, so the cell is emptied.
      expect(after[1][reference.id], isNull);
    });
  });

  group('création depuis un affichage', () {
    test(
      'une ligne créée avec des valeurs prend la première ligne vide',
      () async {
        final cols = await columns(tasks);
        final before = await rows(tasks);

        final created = await service.addRowWith(tasks.id, {
          cols[0].id: const TextValue('Recette'),
          cols[1].id: CategoryValue.single('Terminé'),
        });

        expect(created.id, before[2].id);
        expect(created[cols[0].id], const TextValue('Recette'));
        expect(created[cols[1].id], CategoryValue.single('Terminé'));
        expect(await rows(tasks), hasLength(3));
      },
    );

    test('sans ligne vide, une ligne est ajoutée à la fin', () async {
      final cols = await columns(tasks);
      await service.addRowWith(tasks.id, {cols[0].id: const TextValue('A')});

      final created = await service.addRowWith(tasks.id, {
        cols[0].id: const TextValue('B'),
      });

      expect(created.position, 3);
      expect(await rows(tasks), hasLength(4));
    });

    test('une valeur d\'un autre type que la colonne est refusée', () async {
      final cols = await columns(tasks);

      await expectLater(
        service.addRowWith(tasks.id, {cols[1].id: const NumberValue(3)}),
        throwsArgumentError,
      );
      expect((await rows(tasks))[2].isEmpty, isTrue);
    });

    test(
      'ajouter une catégorie la place à la fin, sans toucher aux cellules',
      () async {
        final status = (await columns(tasks))[1];

        expect(await service.addCategory(status, ' En recette '), isTrue);

        final after = (await columns(tasks))[1];
        expect(after.categoryNames, ['À faire', 'Terminé', 'En recette']);
      },
    );

    test('une catégorie vide ou déjà définie est refusée', () async {
      final status = (await columns(tasks))[1];

      expect(await service.addCategory(status, '  '), isFalse);
      expect(await service.addCategory(status, 'Terminé'), isFalse);
      expect((await columns(tasks))[1].categoryNames, ['À faire', 'Terminé']);
    });
  });
}
