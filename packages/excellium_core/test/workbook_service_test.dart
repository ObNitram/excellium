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
      'ordre des catégories': (c) => service.reorderCategories(c, ['Z']),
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
        status: CategoryValue.single('En cours'),
      });

      final written = await reloadRow();
      expect(written[title.id], const TextValue('Revue'));
      expect(written[status.id], CategoryValue.single('En cours'));
      expect((await store.columns.getColumns(sheet.id))[1].options, [
        'En cours',
      ]);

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
}
