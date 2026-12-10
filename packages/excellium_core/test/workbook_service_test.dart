import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryStore store;
  late WorkbookService service;

  setUp(() {
    store = InMemoryStore();
    service = WorkbookService(store);
  });

  tearDown(() => store.close());

  group('création de feuille', () {
    test('crée les colonnes Texte et les lignes vides par défaut', () async {
      final sheet = await service.createSheet();

      final columns = await store.columns.getColumns(sheet.id);
      final rows = await store.rows.getRows(sheet.id);
      expect(columns, hasLength(WorkbookService.defaultColumnCount));
      expect(columns.every((c) => c.type == ColumnType.text), isTrue);
      expect(columns.map((c) => c.letter).take(3), ['A', 'B', 'C']);
      expect(rows, hasLength(WorkbookService.defaultRowCount));
    });

    test('numérote les feuilles sans nom', () async {
      await service.createSheet();
      await service.createSheet();

      final sheets = await store.sheets.getSheets();
      expect(sheets.map((s) => s.name), ['Feuille 1', 'Feuille 2']);
    });

    test('ne réutilise pas un nom déjà pris', () async {
      await service.createSheet(name: 'Feuille 2');

      final created = await service.createSheet();
      expect(created.name, 'Feuille 3');
    });

    test(
      'ensureDefaultSheet ne crée une feuille que si le classeur est vide',
      () async {
        await service.ensureDefaultSheet();
        await service.ensureDefaultSheet();

        expect(await store.sheets.getSheets(), hasLength(1));
      },
    );
  });

  group('déplacement', () {
    test('déplace une colonne et décale les autres', () async {
      final sheet = await service.createSheet(columnCount: 0, rowCount: 0);
      for (final name in ['A', 'B', 'C', 'D']) {
        await store.columns.addColumn(sheet.id, name: name);
      }

      await service.moveColumn(sheet.id, 0, 2);

      final columns = await store.columns.getColumns(sheet.id);
      expect(columns.map((c) => c.name), ['B', 'C', 'A', 'D']);
    });

    test('les cellules suivent leur colonne', () async {
      final sheet = await service.createSheet(columnCount: 2, rowCount: 1);
      final columns = await store.columns.getColumns(sheet.id);
      final row = (await store.rows.getRows(sheet.id)).single;
      await store.rows.setCell(row.id, columns[0].id, const TextValue('a'));

      await service.moveColumn(sheet.id, 0, 1);

      final moved = await store.columns.getColumns(sheet.id);
      final saved = (await store.rows.getRows(sheet.id)).single;
      expect(moved[1].id, columns[0].id);
      expect(saved[moved[1].id], const TextValue('a'));
    });

    test('un déplacement hors limites ne change rien', () async {
      final sheet = await service.createSheet(columnCount: 2, rowCount: 0);
      final before = await store.columns.getColumns(sheet.id);

      await service.moveColumn(sheet.id, 0, 5);
      await service.moveColumn(sheet.id, -1, 0);

      expect(await store.columns.getColumns(sheet.id), before);
    });

    group('déplacer une ligne', () {
      late Sheet sheet;
      late List<SheetRow> rows;

      Future<List<RowId>> order() async => [
        for (final row in await store.rows.getRows(sheet.id)) row.id,
      ];

      setUp(() async {
        sheet = await service.createSheet(columnCount: 1, rowCount: 4);
        rows = await store.rows.getRows(sheet.id);
      });

      test('vers le bas, elle prend la place de la ligne visée', () async {
        await service.moveRow(sheet.id, rows[0].id, rows[2].id);

        expect(await order(), [rows[1].id, rows[2].id, rows[0].id, rows[3].id]);
      });

      test('vers le haut, elle prend la place de la ligne visée', () async {
        await service.moveRow(sheet.id, rows[3].id, rows[1].id);

        expect(await order(), [rows[0].id, rows[3].id, rows[1].id, rows[2].id]);
      });

      test('déposée sur sa voisine, elle échange sa place avec elle', () async {
        await service.moveRow(sheet.id, rows[1].id, rows[2].id);

        expect(await order(), [rows[0].id, rows[2].id, rows[1].id, rows[3].id]);
      });

      test('ses cellules la suivent', () async {
        final column = (await store.columns.getColumns(sheet.id)).single;
        await store.rows.setCell(rows[0].id, column.id, const TextValue('a'));

        await service.moveRow(sheet.id, rows[0].id, rows[3].id);

        final moved = (await store.rows.getRows(sheet.id)).last;
        expect(moved.id, rows[0].id);
        expect(moved[column.id], const TextValue('a'));
      });

      test('s\'annule d\'un coup, sous son nom', () async {
        await service.moveRow(sheet.id, rows[0].id, rows[3].id);

        expect(service.history.done.last.label, 'Déplacement d\'une ligne');
        expect(await service.undo(), isTrue);
        expect(await order(), [for (final row in rows) row.id]);
      });

      test('sur elle-même ou vers une ligne inconnue, rien ne change ni '
          'n\'entre dans l\'historique', () async {
        final entries = service.history.done.length;

        await service.moveRow(sheet.id, rows[1].id, rows[1].id);
        await service.moveRow(sheet.id, rows[1].id, const RowId('inconnue'));
        await service.moveRow(sheet.id, const RowId('inconnue'), rows[1].id);

        expect(await order(), [for (final row in rows) row.id]);
        expect(service.history.done, hasLength(entries));
      });
    });

    group('déplacer plusieurs lignes', () {
      late Sheet sheet;
      late List<RowId> ids;

      Future<List<RowId>> order() async => [
        for (final row in await store.rows.getRows(sheet.id)) row.id,
      ];

      setUp(() async {
        sheet = await service.createSheet(columnCount: 1, rowCount: 6);
        ids = [for (final row in await store.rows.getRows(sheet.id)) row.id];
      });

      test('vers le bas, elles prennent ensemble la place de la ligne visée, '
          'dans l\'ordre de la feuille', () async {
        await service.moveRows(
          sheet.id,
          {ids[2], ids[1]},
          grabbed: ids[1],
          target: ids[4],
        );

        expect(await order(), [ids[0], ids[3], ids[4], ids[1], ids[2], ids[5]]);
      });

      test('vers le haut aussi', () async {
        await service.moveRows(
          sheet.id,
          {ids[3], ids[4]},
          grabbed: ids[4],
          target: ids[1],
        );

        expect(await order(), [ids[0], ids[3], ids[4], ids[1], ids[2], ids[5]]);
      });

      test('éparses, elles se rassemblent du côté de la ligne visée où va '
          'celle qui est glissée', () async {
        await service.moveRows(
          sheet.id,
          {ids[1], ids[4]},
          grabbed: ids[1],
          target: ids[2],
        );
        expect(await order(), [ids[0], ids[2], ids[1], ids[4], ids[3], ids[5]]);

        await service.undo();
        await service.moveRows(
          sheet.id,
          {ids[1], ids[4]},
          grabbed: ids[4],
          target: ids[2],
        );
        expect(await order(), [ids[0], ids[1], ids[4], ids[2], ids[3], ids[5]]);
      });

      test('s\'annulent d\'un coup, sous leur nom', () async {
        await service.moveRows(
          sheet.id,
          {ids[0], ids[1]},
          grabbed: ids[0],
          target: ids[5],
        );

        expect(service.history.done.last.label, 'Déplacement de 2 lignes');
        expect(await service.undo(), isTrue);
        expect(await order(), ids);
      });

      test('déposées sur l\'une d\'elles, rien ne change ni n\'entre dans '
          'l\'historique', () async {
        final entries = service.history.done.length;

        await service.moveRows(
          sheet.id,
          {ids[1], ids[3]},
          grabbed: ids[1],
          target: ids[3],
        );

        expect(await order(), ids);
        expect(service.history.done, hasLength(entries));
      });
    });

    group('déplacer plusieurs colonnes', () {
      late Sheet sheet;

      Future<List<String>> names() async => [
        for (final column in await store.columns.getColumns(sheet.id))
          column.name,
      ];

      setUp(() async {
        sheet = await service.createSheet(columnCount: 0, rowCount: 1);
        for (final name in ['A', 'B', 'C', 'D', 'E']) {
          await store.columns.addColumn(sheet.id, name: name);
        }
      });

      Future<ColumnId> idOf(String name) async =>
          (await store.columns.getColumns(sheet.id))
              .firstWhere((column) => column.name == name)
              .id;

      test('elles prennent ensemble la place de la colonne visée, avec leurs '
          'cellules, et s\'annulent d\'un coup', () async {
        final row = (await store.rows.getRows(sheet.id)).single;
        await store.rows.setCell(row.id, await idOf('B'), const TextValue('b'));

        await service.moveColumns(
          sheet.id,
          {await idOf('A'), await idOf('B')},
          grabbed: await idOf('A'),
          target: await idOf('D'),
        );

        expect(await names(), ['C', 'D', 'A', 'B', 'E']);
        final saved = (await store.rows.getRows(sheet.id)).single;
        expect(saved[await idOf('B')], const TextValue('b'));
        expect(service.history.done.last.label, 'Déplacement de 2 colonnes');
        expect(await service.undo(), isTrue);
        expect(await names(), ['A', 'B', 'C', 'D', 'E']);
      });

      test('une seule garde le nom du déplacement d\'une colonne', () async {
        await service.moveColumns(
          sheet.id,
          {await idOf('E')},
          grabbed: await idOf('E'),
          target: await idOf('A'),
        );

        expect(await names(), ['E', 'A', 'B', 'C', 'D']);
        expect(service.history.done.last.label, 'Déplacement d\'une colonne');
      });
    });

    test('déplace une feuille', () async {
      await service.createSheet(name: 'A');
      await service.createSheet(name: 'B');
      await service.createSheet(name: 'C');

      await service.moveSheet(2, 0);

      final sheets = await store.sheets.getSheets();
      expect(sheets.map((s) => s.name), ['C', 'A', 'B']);
    });
  });

  group('colonne', () {
    late Sheet sheet;
    late ColumnDef column;
    late SheetRow row;

    setUp(() async {
      sheet = await service.createSheet(columnCount: 1, rowCount: 1);
      column = (await store.columns.getColumns(sheet.id)).single;
      row = (await store.rows.getRows(sheet.id)).single;
    });

    Future<ColumnDef> reloadColumn() async =>
        (await store.columns.getColumns(sheet.id)).single;

    Future<SheetRow> reloadRow() async =>
        (await store.rows.getRows(sheet.id)).single;

    test(
      'renommer retire les espaces de bord ; vide rétablit la lettre',
      () async {
        await service.renameColumn(column, '  Budget ');
        expect((await reloadColumn()).label, 'Budget');

        await service.renameColumn(await reloadColumn(), '   ');
        expect((await reloadColumn()).label, 'A');
      },
    );

    // The screen acts on the copy of the column it has at hand, which may
    // predate a change that is still being saved.
    final changes = <String, Future<void> Function(ColumnDef stale)>{
      'style': (c) => service.styleColumn(c, const CellStyle(bold: true)),
      'type': (c) => service.changeColumnType(c, ColumnType.multiCategory),
      'largeur': (c) => service.resizeColumn(c, 222),
      'catégorie': (c) => service.addCategory(c, 'Neuve'),
      'ordre des catégories': (c) async {
        await store.columns.updateColumn(
          (await reloadColumn()).copyWith(
            categories: const [
              Category.identifiedByItsName('A'),
              Category.identifiedByItsName('Z'),
            ],
          ),
        );
        await service.reorderCategories(c, ['Z', 'A']);
      },
      'référence': (c) => service.configureReference(
        c,
        const ReferenceConfig(cardinality: Cardinality.many),
      ),
      'formule': (c) => service.setFormula(c, 'Budget × 2'),
      'calcul de groupe': (c) => service.setGroupCalc(c, '=Somme(Budget)'),
      'case de calcul': (c) => service.setCalcCell(c, 0, '=Somme(Budget)'),
    };
    for (final MapEntry(key: name, value: change) in changes.entries) {
      test('$name : une copie périmée ne défait pas un renommage', () async {
        final stale = await reloadColumn();
        await service.renameColumn(stale, 'Prix');
        await change(stale);

        final after = await reloadColumn();
        expect(after.name, 'Prix');
        expect(after.copyWith(name: stale.name), isNot(stale));
      });

      test('$name : renommer une copie périmée ne la défait pas', () async {
        final stale = await reloadColumn();
        await change(stale);
        final changed = await reloadColumn();
        await service.renameColumn(stale, 'Prix');

        expect(await reloadColumn(), changed.copyWith(name: 'Prix'));
      });
    }

    test('deux styles partis de la même copie s\'ajoutent', () async {
      final stale = await reloadColumn();
      await service.styleColumn(stale, const CellStyle(bold: true));
      await service.styleColumn(stale, const CellStyle(italic: true));

      final style = (await reloadColumn()).style;
      expect((style.bold, style.italic), (true, true));
    });

    test('modifier une colonne supprimée entre-temps ne fait rien', () async {
      final other = await service.addColumn(column.sheetId);
      await service.deleteColumn(other);
      await service.renameColumn(other, 'Fantôme');

      final names = [
        for (final c in await store.columns.getColumns(column.sheetId)) c.name,
      ];
      expect(names, isNot(contains('Fantôme')));
    });

    test('renommer sans rien changer ne touche pas à l\'historique', () async {
      // An undone change, which must still be redoable.
      await service.renameColumn(column, 'Budget');
      service.history.clear();
      await service.renameColumn(await reloadColumn(), 'Coût');
      await service.history.undo();

      for (final name in ['Budget', '  Budget ']) {
        await service.renameColumn(await reloadColumn(), name);
        expect(service.history.canUndo, isFalse, reason: 'nom « $name »');
        expect(service.history.canRedo, isTrue, reason: 'nom « $name »');
      }
    });

    test('la largeur est bornée', () async {
      await service.resizeColumn(column, 10);
      expect((await reloadColumn()).width, ColumnDef.minWidth);

      await service.resizeColumn(column, 5000);
      expect((await reloadColumn()).width, ColumnDef.maxWidth);
    });

    test('changer de type convertit les valeurs lisibles', () async {
      await store.rows.setCell(row.id, column.id, const TextValue('12,5'));

      await service.changeColumnType(column, ColumnType.number);

      expect((await reloadColumn()).type, ColumnType.number);
      expect((await reloadRow())[column.id], const NumberValue(12.5));
    });

    test('changer de type efface les valeurs devenues illisibles', () async {
      await store.rows.setCell(row.id, column.id, const TextValue('Import'));

      await service.changeColumnType(column, ColumnType.date);

      expect((await reloadRow()).isEmpty, isTrue);
    });

    test(
      'passer en Référence crée la configuration, en sortir la retire',
      () async {
        await service.changeColumnType(column, ColumnType.reference);
        final asReference = await reloadColumn();
        expect(asReference.reference, const ReferenceConfig());

        await service.changeColumnType(asReference, ColumnType.text);
        expect((await reloadColumn()).reference, isNull);
      },
    );
  });

  group('saisie', () {
    late ColumnDef column;
    late SheetRow row;
    late Sheet sheet;

    setUp(() async {
      sheet = await service.createSheet(columnCount: 1, rowCount: 1);
      column = (await store.columns.getColumns(sheet.id)).single;
      row = (await store.rows.getRows(sheet.id)).single;
    });

    Future<SheetRow> reloadRow() async =>
        (await store.rows.getRows(sheet.id)).single;

    test(
      'une saisie valide est enregistrée dans le type de la colonne',
      () async {
        await service.changeColumnType(column, ColumnType.number);
        final numeric = (await store.columns.getColumns(sheet.id)).single;

        final error = await service.enterText(row, numeric, '1 234,5');

        expect(error, isNull);
        expect((await reloadRow())[column.id], const NumberValue(1234.5));
      },
    );

    test('une saisie refusée laisse la cellule inchangée', () async {
      await service.changeColumnType(column, ColumnType.number);
      final numeric = (await store.columns.getColumns(sheet.id)).single;
      await service.enterText(row, numeric, '10');

      final error = await service.enterText(await reloadRow(), numeric, 'dix');

      expect(error, const UnreadableCellInput(CellInputError.notANumber));
      expect((await reloadRow())[column.id], const NumberValue(10));
    });

    test('une saisie vide vide la cellule', () async {
      await service.enterText(row, column, 'bonjour');

      await service.enterText(await reloadRow(), column, '');

      expect((await reloadRow()).isEmpty, isTrue);
    });

    test('setValue refuse une valeur incompatible avec la colonne', () async {
      expect(
        () => service.setValue(row, column, const BoolValue(true)),
        throwsArgumentError,
      );
    });
  });

  group('plusieurs cellules d\'une ligne', () {
    late Sheet sheet;
    late ColumnDef title;
    late ColumnDef status;
    late SheetRow row;

    setUp(() async {
      sheet = await service.createSheet(columnCount: 2, rowCount: 1);
      await service.changeColumnType(
        (await store.columns.getColumns(sheet.id))[1],
        ColumnType.singleCategory,
      );
      [title, status] = await store.columns.getColumns(sheet.id);
      row = (await store.rows.getRows(sheet.id)).single;
      await service.setValue(row, title, const TextValue('Maquette'));
      row = (await store.rows.getRows(sheet.id)).single;
      service.history.clear();
    });

    Future<SheetRow> reloadRow() async =>
        (await store.rows.getRows(sheet.id)).single;

    test('sont écrites en une seule modification, qui déclare les '
        'catégories', () async {
      await service.setValues(row, {
        title: const TextValue('Revue'),
        status: CategoryValue.ofNewCategories(['En cours']),
      });

      final written = await reloadRow();
      final stored = (await store.columns.getColumns(sheet.id))[1];
      expect(written[title.id], const TextValue('Revue'));
      expect(stored.categoryNamesOf(written[status.id]), ['En cours']);
      expect(stored.categoryNames, ['En cours']);

      expect(await service.undo(), isTrue);
      expect((await reloadRow())[title.id], const TextValue('Maquette'));
      expect((await reloadRow())[status.id], isNull);
      expect(await service.undo(), isFalse);
    });

    test('une valeur inchangée est laissée de côté ; sans changement, rien '
        'à annuler', () async {
      await service.setValues(row, {
        title: const TextValue('Maquette'),
        status: null,
      });

      expect(await service.undo(), isFalse);
    });

    test('une valeur incompatible fait tout refuser', () async {
      expect(
        () => service.setValues(row, {
          title: const TextValue('Revue'),
          status: const NumberValue(3),
        }),
        throwsArgumentError,
      );
      expect((await reloadRow())[title.id], const TextValue('Maquette'));
    });
  });

  group('plusieurs cellules de plusieurs lignes', () {
    late Sheet sheet;
    late ColumnDef title;
    late ColumnDef budget;
    late ColumnDef status;
    late ColumnDef computed;
    late List<SheetRow> rows;

    Future<List<SheetRow>> reloadRows() => store.rows.getRows(sheet.id);

    Future<List<ColumnDef>> reloadColumns() =>
        store.columns.getColumns(sheet.id);

    List<String> labels() => [
      for (final entry in service.history.done) entry.label,
    ];

    setUp(() async {
      sheet = await service.createSheet(columnCount: 4, rowCount: 4);
      final [_, second, third, fourth] = await reloadColumns();
      await service.changeColumnType(second, ColumnType.number);
      await service.changeColumnType(third, ColumnType.singleCategory);
      await service.changeColumnType(fourth, ColumnType.formula);
      [title, budget, status, computed] = await reloadColumns();
      rows = await reloadRows();
      for (final (index, (text, number)) in [
        ('Maquette', 1.0),
        ('Import', 2.0),
      ].indexed) {
        final rowId = rows[index].id;
        await store.rows.setCell(rowId, title.id, TextValue(text));
        await store.rows.setCell(rowId, budget.id, NumberValue(number));
        await store.rows.setCell(
          rowId,
          computed.id,
          const TextValue('calculé'),
        );
      }
      rows = await reloadRows();
      service.history.clear();
    });

    test('effacer les vide en une modification, sans compter les cellules '
        'vides ni celles des formules', () async {
      await service.clearCells(rows.take(3), [title, budget, computed]);

      final cleared = await reloadRows();
      for (final row in cleared.take(2)) {
        expect(row[title.id], isNull);
        expect(row[budget.id], isNull);
        expect(row[computed.id], const TextValue('calculé'));
      }
      expect(labels(), ['Effacement de 4 cellules']);

      expect(await service.undo(), isTrue);
      final restored = await reloadRows();
      expect(restored[0][title.id], const TextValue('Maquette'));
      expect(restored[1][budget.id], const NumberValue(2));
      expect(await service.undo(), isFalse);
    });

    test('effacer une seule cellule nomme la cellule', () async {
      await service.clearCells(rows.skip(1).take(2), [budget]);

      expect(labels(), ['Effacement de « B », ligne 2']);
    });

    test('rien à effacer, rien à annuler', () async {
      await service.clearCells(rows.skip(2), [title, budget, status]);

      expect(labels(), isEmpty);
      expect(await service.undo(), isFalse);
    });

    test('une contrainte bloquante fait refuser l\'effacement', () async {
      await service.setColumnConstraints(
        title,
        const ColumnConstraints(notEmpty: ConstraintSeverity.error),
      );
      title = (await reloadColumns()).first;
      service.history.clear();

      await expectLater(
        service.clearCells(rows.take(2), [title]),
        throwsA(isA<ConstraintRefusalException>()),
      );

      final kept = await reloadRows();
      expect(kept[0][title.id], const TextValue('Maquette'));
      expect(kept[1][title.id], const TextValue('Import'));
      expect(labels(), isEmpty);
    });

    test('recopier écrit la suite en une modification, sans les '
        'formules', () async {
      await service.fillCells(
        filledCells(
          rows: rows.take(2).toList(),
          columns: [title, budget, computed],
          newRows: rows.skip(2).toList(),
        ),
      );

      final filled = await reloadRows();
      expect(
        [for (final row in filled) row[title.id]],
        [
          const TextValue('Maquette'),
          const TextValue('Import'),
          const TextValue('Maquette'),
          const TextValue('Import'),
        ],
      );
      expect(
        [for (final row in filled) row[budget.id]],
        [
          const NumberValue(1),
          const NumberValue(2),
          const NumberValue(3),
          const NumberValue(4),
        ],
      );
      expect(filled[2][computed.id], isNull);
      expect(labels(), ['Recopie dans 4 cellules']);

      expect(await service.undo(), isTrue);
      final restored = await reloadRows();
      expect(restored[2][title.id], isNull);
      expect(restored[3][budget.id], isNull);
      expect(await service.undo(), isFalse);
    });

    test('recopier une seule cellule nomme la cellule, et déclare sa '
        'catégorie', () async {
      await service.fillCells([
        (
          row: rows[2],
          values: {
            status: CategoryValue.ofNewCategories(['Nouveau']),
          },
        ),
      ]);

      final stored = (await reloadColumns())[2];
      expect(stored.categoryNamesOf((await reloadRows())[2][status.id]), [
        'Nouveau',
      ]);
      expect(stored.categoryNames, ['Nouveau']);
      expect(labels(), ['Recopie dans « C », ligne 3']);
    });

    test('une valeur qui casse une contrainte bloquante fait tout '
        'refuser', () async {
      await service.setColumnConstraints(
        title,
        const ColumnConstraints(unique: ConstraintSeverity.error),
      );
      title = (await reloadColumns()).first;
      service.history.clear();

      await expectLater(
        service.fillCells(
          filledCells(
            rows: rows.take(2).toList(),
            columns: [budget, title],
            newRows: rows.skip(2).toList(),
          ),
        ),
        throwsA(isA<ConstraintRefusalException>()),
      );

      final kept = await reloadRows();
      expect(kept[2][budget.id], isNull);
      expect(kept[2][title.id], isNull);
      expect(labels(), isEmpty);
    });

    test('une valeur incompatible avec sa colonne fait tout refuser', () async {
      expect(
        () => service.fillCells([
          (
            row: rows[2],
            values: {
              title: const TextValue('Revue'),
              budget: const TextValue('x'),
            },
          ),
        ]),
        throwsArgumentError,
      );
      expect((await reloadRows())[2][title.id], isNull);
    });
  });
}
