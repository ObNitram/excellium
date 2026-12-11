/// Every storage engine must pass this suite. To plug in a new engine, write
/// its implementation of the interfaces, then call [runStoreContractTests] from
/// its tests.
library;

import 'dart:async';

import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

/// [open] must return an empty and independent store on each call.
void runStoreContractTests(
  String engine,
  FutureOr<ExcelliumStore> Function() open,
) {
  group('contrat de stockage — $engine', () {
    late ExcelliumStore store;

    setUp(() async => store = await open());
    tearDown(() => store.close());

    group('feuilles', () {
      test('une feuille créée se place en dernière position', () async {
        final a = await store.sheets.createSheet(name: 'A');
        final b = await store.sheets.createSheet(name: 'B');

        final sheets = await store.sheets.getSheets();
        expect(sheets.map((s) => s.id), [a.id, b.id]);
        expect(sheets.map((s) => s.position), [0, 1]);
        expect(sheets.map((s) => s.name), ['A', 'B']);
      });

      test('renommer et réordonner', () async {
        final a = await store.sheets.createSheet(name: 'A');
        final b = await store.sheets.createSheet(name: 'B');
        final c = await store.sheets.createSheet(name: 'C');

        await store.sheets.renameSheet(b.id, 'Clients');
        await store.sheets.reorderSheets([c.id, a.id, b.id]);

        final sheets = await store.sheets.getSheets();
        expect(sheets.map((s) => s.name), ['C', 'A', 'Clients']);
        expect(sheets.map((s) => s.position), [0, 1, 2]);
      });

      test(
        'supprimer une feuille supprime son contenu et resserre les rangs',
        () async {
          final a = await store.sheets.createSheet(name: 'A');
          final b = await store.sheets.createSheet(name: 'B');
          final column = await store.columns.addColumn(a.id);
          final row = await store.rows.addRow(a.id);
          await store.rows.setCell(row.id, column.id, const TextValue('x'));

          await store.sheets.deleteSheet(a.id);

          final sheets = await store.sheets.getSheets();
          expect(sheets.map((s) => s.id), [b.id]);
          expect(sheets.single.position, 0);
          expect(await store.columns.getColumns(a.id), isEmpty);
          expect(await store.rows.getRows(a.id), isEmpty);
        },
      );
    });

    group('colonnes', () {
      late Sheet sheet;

      setUp(() async => sheet = await store.sheets.createSheet(name: 'S'));

      test(
        'une colonne ajoutée est de type Texte, en dernière position',
        () async {
          final first = await store.columns.addColumn(sheet.id);
          final second = await store.columns.addColumn(
            sheet.id,
            name: 'Budget',
            type: ColumnType.number,
          );

          final columns = await store.columns.getColumns(sheet.id);
          expect(columns.map((c) => c.id), [first.id, second.id]);
          expect(columns.map((c) => c.position), [0, 1]);
          expect(columns[0].type, ColumnType.text);
          expect(columns[0].name, '');
          expect(columns[1].type, ColumnType.number);
          expect(columns[1].name, 'Budget');
        },
      );

      test('l\'unité d\'une colonne Quantité est relue, et gardée quand la '
          'colonne change de type', () async {
        final column = await store.columns.addColumn(
          sheet.id,
          type: ColumnType.quantity,
        );
        Future<ColumnDef> saved() async =>
            (await store.columns.getColumns(sheet.id)).single;
        expect((await saved()).quantityUnit, isNull);

        await store.columns.updateColumn(
          column.copyWith(quantityUnit: QuantityUnit.squareMeter),
        );
        expect((await saved()).quantityUnit, QuantityUnit.squareMeter);

        await store.columns.updateColumn(
          (await saved()).copyWith(type: ColumnType.text),
        );
        expect((await saved()).type, ColumnType.text);
        expect((await saved()).quantityUnit, QuantityUnit.squareMeter);
      });

      test('modifier le nom, le type, la largeur et la référence', () async {
        final target = await store.sheets.createSheet(name: 'Cible');
        final searched = await store.columns.addColumn(target.id);
        final column = await store.columns.addColumn(sheet.id);

        await store.columns.updateColumn(
          column.copyWith(
            name: 'Responsable',
            type: ColumnType.reference,
            width: 200,
            reference: ReferenceConfig(
              targetSheetId: target.id,
              cardinality: Cardinality.many,
              searchColumnIds: [searched.id],
            ),
          ),
        );

        final saved = (await store.columns.getColumns(sheet.id)).single;
        expect(saved.name, 'Responsable');
        expect(saved.type, ColumnType.reference);
        expect(saved.width, 200);
        expect(saved.reference?.targetSheetId, target.id);
        expect(saved.reference?.cardinality, Cardinality.many);
        expect(saved.reference?.searchColumnIds, [searched.id]);
        expect(saved.position, column.position);
      });

      test('réordonner les colonnes', () async {
        final a = await store.columns.addColumn(sheet.id, name: 'A');
        final b = await store.columns.addColumn(sheet.id, name: 'B');
        final c = await store.columns.addColumn(sheet.id, name: 'C');

        await store.columns.reorderColumns(sheet.id, [b.id, c.id, a.id]);

        final columns = await store.columns.getColumns(sheet.id);
        expect(columns.map((x) => x.name), ['B', 'C', 'A']);
        expect(columns.map((x) => x.position), [0, 1, 2]);
      });

      test(
        'supprimer une colonne efface ses cellules et resserre les rangs',
        () async {
          final a = await store.columns.addColumn(sheet.id, name: 'A');
          final b = await store.columns.addColumn(sheet.id, name: 'B');
          final row = await store.rows.addRow(sheet.id);
          await store.rows.setCell(row.id, a.id, const TextValue('a'));
          await store.rows.setCell(row.id, b.id, const TextValue('b'));

          await store.columns.deleteColumn(a.id);

          final columns = await store.columns.getColumns(sheet.id);
          expect(columns.map((x) => x.name), ['B']);
          expect(columns.single.position, 0);
          final saved = (await store.rows.getRows(sheet.id)).single;
          expect(saved.cells, {b.id: const TextValue('b')});
        },
      );

      test('les contraintes d\'une colonne sont relues, conditions et '
          'messages compris, dans leur ordre', () async {
        final column = await store.columns.addColumn(
          sheet.id,
          name: 'Fin',
          type: ColumnType.date,
        );
        Future<ColumnDef> saved() async =>
            (await store.columns.getColumns(sheet.id)).single;
        expect((await saved()).constraints, ColumnConstraints.none);

        const constraints = ColumnConstraints(
          notEmpty: ConstraintSeverity.error,
          unique: ConstraintSeverity.warning,
          conditions: [
            ConstraintCondition(
              'Fin >= Début',
              ConstraintSeverity.error,
              message: 'La fin suit le début.',
            ),
            ConstraintCondition(
              'Fin <= Aujourdhui() + 30',
              ConstraintSeverity.warning,
            ),
          ],
        );
        await store.columns.updateColumn(
          column.copyWith(constraints: constraints),
        );
        expect((await saved()).constraints, constraints);

        await store.columns.updateColumn(
          (await saved()).copyWith(constraints: ColumnConstraints.none),
        );
        expect((await saved()).constraints, ColumnConstraints.none);
      });

      test('les colonnes sont propres à chaque feuille', () async {
        final other = await store.sheets.createSheet(name: 'Autre');
        await store.columns.addColumn(sheet.id);
        await store.columns.addColumn(other.id);
        await store.columns.addColumn(other.id);

        expect(await store.columns.getColumns(sheet.id), hasLength(1));
        expect(await store.columns.getColumns(other.id), hasLength(2));
      });
    });

    group('lignes et cellules', () {
      late Sheet sheet;
      late ColumnDef column;

      setUp(() async {
        sheet = await store.sheets.createSheet(name: 'S');
        column = await store.columns.addColumn(sheet.id);
      });

      test('une ligne ajoutée est vide, en dernière position', () async {
        final first = await store.rows.addRow(sheet.id);
        final second = await store.rows.addRow(sheet.id);

        final rows = await store.rows.getRows(sheet.id);
        expect(rows.map((r) => r.id), [first.id, second.id]);
        expect(rows.map((r) => r.position), [0, 1]);
        expect(rows.every((r) => r.isEmpty), isTrue);
      });

      test('déplacer des lignes : leurs cases, styles et hauteurs les '
          'suivent', () async {
        final rows = [
          for (var index = 0; index < 3; index++)
            await store.rows.addRow(sheet.id),
        ];
        const bold = CellStyle(bold: true);
        await store.rows.setCell(rows[0].id, column.id, const TextValue('a'));
        await store.rows.setCellStyle(rows[0].id, column.id, bold);
        await store.rows.setRowHeight(rows[0].id, 40);

        await store.rows.moveRowsTo(sheet.id, {rows[2].id: 0});

        final reordered = await store.rows.getRows(sheet.id);
        expect(reordered.map((r) => r.id), [
          rows[2].id,
          rows[0].id,
          rows[1].id,
        ]);
        expect(reordered.map((r) => r.position), [0, 1, 2]);
        expect(reordered[1][column.id], const TextValue('a'));
        expect(reordered[1].styles[column.id], bold);
        expect(reordered[1].height, 40);
      });

      test(
        'déplacer les lignes d\'une feuille laisse celles des autres',
        () async {
          final other = await store.sheets.createSheet(name: 'Autre');
          final otherRows = [
            await store.rows.addRow(other.id),
            await store.rows.addRow(other.id),
          ];
          final first = await store.rows.addRow(sheet.id);
          final second = await store.rows.addRow(sheet.id);

          await store.rows.moveRowsTo(sheet.id, {
            second.id: 0,
            otherRows[1].id: 1,
          });

          final kept = await store.rows.getRows(other.id);
          expect(kept.map((r) => r.id), otherRows.map((r) => r.id));
          expect(kept.map((r) => r.position), [0, 1]);
          expect(await store.rows.getRowIds(sheet.id), [second.id, first.id]);
        },
      );

      test('des lignes déplacées prennent leur position, les autres gardent '
          'leur ordre dans les positions laissées libres', () async {
        final rows = [
          for (var index = 0; index < 8; index++)
            await store.rows.addRow(sheet.id),
        ];
        RowId at(int index) => rows[index].id;

        await store.rows.moveRowsTo(sheet.id, {at(6): 1, at(1): 4});
        expect(
          await store.rows.getRowIds(sheet.id),
          [0, 6, 2, 3, 1, 4, 5, 7].map(at),
        );

        await store.rows.moveRowsTo(sheet.id, {at(0): 7, at(7): 0});
        final moved = await store.rows.getRows(sheet.id);
        expect(moved.map((r) => r.id), [7, 6, 2, 3, 1, 4, 5, 0].map(at));
        expect(moved.map((r) => r.position), [0, 1, 2, 3, 4, 5, 6, 7]);
      });

      test('des lignes ajoutées d\'un coup suivent les autres, avec leurs '
          'identifiants, hauteurs, cases et styles', () async {
        final first = await store.rows.addRow(sheet.id);
        const bold = CellStyle(bold: true);
        final added = [
          SheetRow(
            id: const RowId('r1'),
            sheetId: sheet.id,
            position: 7,
            height: 44,
            cells: {column.id: const TextValue('Maquette')},
            styles: {column.id: bold},
          ),
          SheetRow(id: const RowId('r2'), sheetId: sheet.id, position: 3),
        ];

        await store.rows.addRows(sheet.id, added);

        final rows = await store.rows.getRows(sheet.id);
        expect(rows.map((r) => r.id), [first.id, ...added.map((r) => r.id)]);
        expect(rows.map((r) => r.position), [0, 1, 2]);
        expect(rows[1].height, 44);
        expect(rows[1][column.id], const TextValue('Maquette'));
        expect(rows[1].styles, {column.id: bold});
        expect(rows[2].isEmpty, isTrue);
      });

      test('chaque type de valeur est relu à l\'identique', () async {
        final values = <CellValue>[
          const TextValue('Maquette « accueil »'),
          const NumberValue(1234.5),
          const NumberValue(-0.25),
          DateValue(2026, 12, 4),
          EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
          EventValue.timed(
            DateTime(2026, 12, 4, 22, 15),
            DateTime(2026, 12, 5, 1, 45),
          ),
          const DurationValue(Duration(hours: 6, minutes: 30)),
          CategoryValue.single('En cours'),
          CategoryValue(['Design', 'Urgent']),
          const BoolValue(true),
          const BoolValue(false),
          ReferenceValue(const [RowId('r1'), RowId('r2')]),
        ];
        final rows = <SheetRow>[];
        for (final value in values) {
          final row = await store.rows.addRow(sheet.id);
          await store.rows.setCell(row.id, column.id, value);
          rows.add(row);
        }

        final saved = await store.rows.getRows(sheet.id);
        expect([for (final row in saved) row[column.id]], values);
      });

      test('écrire remplace la valeur, écrire null vide la cellule', () async {
        final row = await store.rows.addRow(sheet.id);

        await store.rows.setCell(row.id, column.id, const TextValue('un'));
        await store.rows.setCell(row.id, column.id, const TextValue('deux'));
        expect(
          (await store.rows.getRows(sheet.id)).single[column.id],
          const TextValue('deux'),
        );

        await store.rows.setCell(row.id, column.id, null);
        expect((await store.rows.getRows(sheet.id)).single.isEmpty, isTrue);
      });

      test('supprimer une ligne resserre les rangs', () async {
        final a = await store.rows.addRow(sheet.id);
        final b = await store.rows.addRow(sheet.id);
        final c = await store.rows.addRow(sheet.id);

        await store.rows.deleteRow(b.id);

        final rows = await store.rows.getRows(sheet.id);
        expect(rows.map((r) => r.id), [a.id, c.id]);
        expect(rows.map((r) => r.position), [0, 1]);
      });

      test('supprimer plusieurs lignes, avec leurs cellules, resserre les '
          'rangs ; une ligne inconnue est ignorée', () async {
        final a = await store.rows.addRow(sheet.id);
        final b = await store.rows.addRow(sheet.id);
        final c = await store.rows.addRow(sheet.id);
        final d = await store.rows.addRow(sheet.id);
        await store.rows.setCell(b.id, column.id, const TextValue('b'));

        await store.rows.deleteRows([d.id, b.id, const RowId('inconnue')]);

        final rows = await store.rows.getRows(sheet.id);
        expect(rows.map((r) => r.id), [a.id, c.id]);
        expect(rows.map((r) => r.position), [0, 1]);
        expect(rows.every((r) => r.isEmpty), isTrue);
      });
    });

    group('lire et écrire beaucoup de lignes à la fois', () {
      late Sheet sheet;
      late ColumnDef title;
      late ColumnDef note;

      setUp(() async {
        sheet = await store.sheets.createSheet(name: 'S');
        title = await store.columns.addColumn(sheet.id, name: 'Titre');
        note = await store.columns.addColumn(sheet.id, name: 'Note');
      });

      /// More rows than a statement takes identifiers, and more cells than it
      /// takes records.
      List<SheetRow> manyRows() => [
        for (var index = 0; index < 1200; index++)
          SheetRow(
            id: RowId('r$index'),
            sheetId: sheet.id,
            position: index,
            height: index % 7 == 0 ? 40 : null,
            cells: {
              title.id: TextValue('Tâche $index'),
              if (index.isEven) note.id: NumberValue(index.toDouble()),
            },
            styles: {if (index % 5 == 0) title.id: const CellStyle(bold: true)},
          ),
      ];

      test('getRowIds rend les lignes de la feuille seule, dans son '
          'ordre', () async {
        final other = await store.sheets.createSheet(name: 'Autre');
        await store.rows.addRow(other.id);
        final a = await store.rows.addRow(sheet.id);
        final b = await store.rows.addRow(sheet.id);
        final c = await store.rows.addRow(sheet.id);
        await store.rows.moveRowsTo(sheet.id, {c.id: 0});

        expect(await store.rows.getRowIds(sheet.id), [c.id, a.id, b.id]);
      });

      test('getRowsById rend celles des lignes demandées qui existent, de '
          'toutes les feuilles, avec leurs cases, styles et hauteur', () async {
        final other = await store.sheets.createSheet(name: 'Autre');
        final elsewhere = await store.rows.addRow(other.id);
        await store.rows.setCell(elsewhere.id, title.id, const TextValue('a'));
        await store.rows.addRow(sheet.id);
        final asked = await store.rows.addRow(sheet.id);
        await store.rows.setCell(asked.id, title.id, const TextValue('b'));
        await store.rows.setCellStyle(
          asked.id,
          note.id,
          const CellStyle(italic: true),
        );
        await store.rows.setRowHeight(asked.id, 40);

        final read = await store.rows.getRowsById([
          asked.id,
          const RowId('inconnue'),
          elsewhere.id,
          asked.id,
        ]);

        expect(
          read,
          unorderedEquals([
            (await store.rows.getRows(sheet.id))[1],
            (await store.rows.getRows(other.id)).single,
          ]),
        );
      });

      test('getRowsById lit plus de lignes qu\'une requête ne prend '
          'd\'identifiants', () async {
        final rows = manyRows();
        await store.rows.addRows(sheet.id, rows);
        final asked = [
          for (final row in rows)
            if (row.position.isOdd) row,
        ];

        final read = await store.rows.getRowsById([
          for (final row in asked) row.id,
        ]);

        expect(read, unorderedEquals(asked));
      });

      test('getCellsOfColumn et getCellStylesOfColumn ne rendent que les '
          'cases remplies ou stylées de la colonne', () async {
        final a = await store.rows.addRow(sheet.id);
        final b = await store.rows.addRow(sheet.id);
        final c = await store.rows.addRow(sheet.id);
        await store.rows.setCell(a.id, title.id, const TextValue('a'));
        await store.rows.setCell(b.id, note.id, const TextValue('note'));
        await store.rows.setCell(c.id, title.id, const NumberValue(3));
        await store.rows.setCellStyle(
          b.id,
          title.id,
          const CellStyle(bold: true),
        );
        await store.rows.setCellStyle(
          a.id,
          note.id,
          const CellStyle(italic: true),
        );

        expect(await store.rows.getCellsOfColumn(title.id), {
          a.id: const TextValue('a'),
          c.id: const NumberValue(3),
        });
        expect(await store.rows.getCellStylesOfColumn(title.id), {
          b.id: const CellStyle(bold: true),
        });
        expect(
          await store.rows.getCellsOfColumn(const ColumnId('inconnue')),
          isEmpty,
        );
      });

      test('setCellsOfColumn écrit, remplace et vide des cases de la colonne '
          'seule', () async {
        final a = await store.rows.addRow(sheet.id);
        final b = await store.rows.addRow(sheet.id);
        final c = await store.rows.addRow(sheet.id);
        final untouched = await store.rows.addRow(sheet.id);
        await store.rows.setCell(a.id, title.id, const TextValue('avant'));
        await store.rows.setCell(b.id, title.id, const TextValue('avant'));
        await store.rows.setCell(a.id, note.id, const TextValue('note'));
        await store.rows.setCell(
          untouched.id,
          title.id,
          const TextValue('gardée'),
        );

        await store.rows.setCellsOfColumn(title.id, {
          a.id: const TextValue('après'),
          b.id: null,
          c.id: const NumberValue(3),
        });

        final rows = await store.rows.getRows(sheet.id);
        expect(rows[0].cells, {
          title.id: const TextValue('après'),
          note.id: const TextValue('note'),
        });
        expect(rows[1].isEmpty, isTrue);
        expect(rows[2].cells, {title.id: const NumberValue(3)});
        expect(rows[3].cells, {title.id: const TextValue('gardée')});
      });

      test('setCellsOfColumn écrit plus de cases qu\'une requête n\'en '
          'prend', () async {
        await store.rows.addRows(sheet.id, manyRows());
        final values = <RowId, CellValue?>{
          for (var index = 0; index < 1200; index++)
            RowId('r$index'): index % 3 == 0
                ? null
                : NumberValue(index.toDouble()),
        };

        await store.rows.setCellsOfColumn(title.id, values);

        expect(await store.rows.getCellsOfColumn(title.id), {
          for (final MapEntry(key: rowId, :value) in values.entries)
            rowId: ?value,
        });
        expect(
          await store.rows.getCellsOfColumn(note.id),
          hasLength(600),
          reason: 'L\'autre colonne garde ses cases.',
        );
      });

      test(
        'des lignes ajoutées en nombre sont relues à l\'identique',
        () async {
          final rows = manyRows();

          await store.rows.addRows(sheet.id, rows);

          expect(await store.rows.getRows(sheet.id), rows);
        },
      );

      test('des lignes remises en nombre reprennent leur place', () async {
        final rows = manyRows();
        await store.rows.addRows(sheet.id, rows);
        final deleted = [
          for (final row in rows)
            if (row.position % 3 != 1) row,
        ];

        await store.rows.deleteRows([for (final row in deleted) row.id]);
        await store.rows.insertRows(deleted);

        expect(await store.rows.getRows(sheet.id), rows);
      });
    });

    group('les lignes suivies rejoignent les lignes enregistrées', () {
      late Sheet sheet;
      late ColumnDef title;
      late ColumnDef note;
      late _LastRowsEmitted watched;

      /// Waits for the watched rows to be those of the sheet, read from the
      /// store after [write].
      Future<void> expectWatchedRowsAfter(String write) async =>
          watched.waitFor(await store.rows.getRows(sheet.id), after: write);

      RowId rowAt(int position) => RowId('r$position');

      setUp(() async {
        sheet = await store.sheets.createSheet(name: 'S');
        title = await store.columns.addColumn(sheet.id, name: 'Titre');
        note = await store.columns.addColumn(sheet.id, name: 'Note');
        await store.rows.addRows(sheet.id, [
          for (var index = 0; index < 10; index++)
            SheetRow(
              id: rowAt(index),
              sheetId: sheet.id,
              position: index,
              cells: {title.id: TextValue('Tâche $index')},
            ),
        ]);
        watched = _LastRowsEmitted(store.rows.watchRows(sheet.id));
        await expectWatchedRowsAfter('l\'ouverture du flux');
      });

      tearDown(() => watched.cancel());

      test('après l\'écriture d\'une case, d\'un style ou d\'une '
          'hauteur', () async {
        await store.rows.setCell(rowAt(1), note.id, const NumberValue(4));
        await expectWatchedRowsAfter('setCell');
        await store.rows.setCell(rowAt(2), title.id, null);
        await expectWatchedRowsAfter('setCell à null');
        await store.rows.setCellStyle(
          rowAt(3),
          title.id,
          const CellStyle(bold: true),
        );
        await expectWatchedRowsAfter('setCellStyle');
        await store.rows.setCellStyle(rowAt(3), title.id, null);
        await expectWatchedRowsAfter('setCellStyle à null');
        await store.rows.setRowHeight(rowAt(4), 60);
        await expectWatchedRowsAfter('setRowHeight');
        await store.rows.setRowHeight(rowAt(4), null);
        await expectWatchedRowsAfter('setRowHeight à null');
      });

      test('après des lignes ajoutées, déplacées, supprimées et '
          'remises', () async {
        final added = await store.rows.addRow(sheet.id);
        await expectWatchedRowsAfter('addRow');
        await store.rows.addRows(sheet.id, [
          SheetRow(
            id: const RowId('ajoutée'),
            sheetId: sheet.id,
            position: 0,
            cells: {note.id: const TextValue('nouvelle')},
          ),
        ]);
        await expectWatchedRowsAfter('addRows');
        final order = await store.rows.getRowIds(sheet.id);
        await store.rows.moveRowsTo(sheet.id, {
          for (final (position, id) in order.reversed.indexed) id: position,
        });
        await expectWatchedRowsAfter('moveRowsTo de toutes les lignes');
        await store.rows.moveRowsTo(sheet.id, {order[3]: 9});
        await expectWatchedRowsAfter('moveRowsTo d\'une ligne vers le bas');
        await store.rows.moveRowsTo(sheet.id, {
          order[8]: 0,
          order[2]: 5,
          order[0]: 6,
        });
        await expectWatchedRowsAfter('moveRowsTo de lignes dispersées');
        await store.rows.deleteRow(added.id);
        await expectWatchedRowsAfter('deleteRow');
        final before = await store.rows.getRows(sheet.id);
        await store.rows.deleteRows([before[2].id, before[5].id]);
        await expectWatchedRowsAfter('deleteRows');
        await store.rows.insertRows([before[2], before[5]]);
        await expectWatchedRowsAfter('insertRows');
        final other = await store.sheets.createSheet(name: 'Autre');
        await store.rows.addRow(other.id);
        await expectWatchedRowsAfter(
          'l\'ajout d\'une ligne à une autre feuille',
        );
      });

      test('après les cases écrites, supprimées et remises d\'une '
          'colonne', () async {
        await store.rows.setCellsOfColumn(title.id, {
          rowAt(0): const TextValue('converti'),
          rowAt(1): null,
          rowAt(2): const NumberValue(2),
        });
        await expectWatchedRowsAfter('setCellsOfColumn');
        await store.rows.setCellStyle(
          rowAt(3),
          title.id,
          const CellStyle(italic: true),
        );
        final column = (await store.columns.getColumn(title.id))!;
        final cells = await store.rows.getCellsOfColumn(title.id);
        final styles = await store.rows.getCellStylesOfColumn(title.id);
        await store.columns.deleteColumn(title.id);
        await expectWatchedRowsAfter('deleteColumn');
        await store.columns.insertColumn(column, cells: cells, styles: styles);
        await expectWatchedRowsAfter('insertColumn');
      });

      test('après une transaction qui mêle colonnes, cases et '
          'lignes', () async {
        await store.transaction(() async {
          await store.rows.setCellsOfColumn(title.id, {
            rowAt(0): const TextValue('converti'),
          });
          await store.rows.setCell(
            rowAt(0),
            title.id,
            const TextValue('puis écrit'),
          );
        });
        await expectWatchedRowsAfter(
          'setCellsOfColumn puis setCell sur la même case',
        );

        final column = (await store.columns.getColumn(title.id))!;
        await store.transaction(() async {
          await store.columns.deleteColumn(title.id);
          await store.columns.insertColumn(
            column,
            cells: {rowAt(1): const TextValue('remise')},
          );
        });
        await expectWatchedRowsAfter('deleteColumn puis insertColumn');

        final order = await store.rows.getRowIds(sheet.id);
        await store.transaction(() async {
          await store.rows.setCell(rowAt(2), note.id, const TextValue('x'));
          await store.rows.moveRowsTo(sheet.id, {
            for (final (position, id) in order.reversed.indexed) id: position,
          });
          await store.rows.setCellsOfColumn(note.id, {
            rowAt(3): const TextValue('y'),
          });
          await store.rows.deleteRow(rowAt(4));
        });
        await expectWatchedRowsAfter(
          'setCell, moveRowsTo, setCellsOfColumn puis deleteRow',
        );

        // The row is deleted first; the order its deletion reads again is
        // read once the transaction, which waits for it, has moved the rows.
        final rowDeleted = store.rows.deleteRow(rowAt(5));
        await store.transaction(() async {
          await store.rows.moveRowsTo(sheet.id, {rowAt(0): 1});
          await store.rows.moveRowsTo(sheet.id, {rowAt(2): 0});
        });
        await rowDeleted;
        await expectWatchedRowsAfter(
          'deleteRow puis deux moveRowsTo, sans attendre l\'un pour l\'autre',
        );
      });

      test('après une écriture qui touche la plupart des lignes', () async {
        await store.transaction(() async {
          for (var index = 1; index < 9; index++) {
            await store.rows.setCell(
              rowAt(index),
              note.id,
              NumberValue(index.toDouble()),
            );
          }
        });
        await expectWatchedRowsAfter('huit setCell sur dix lignes');
      });

      test('après la suppression de la feuille', () async {
        await store.sheets.deleteSheet(sheet.id);
        await expectWatchedRowsAfter('deleteSheet');
      });

      test('un flux ouvert juste après une écriture la voit', () async {
        await store.rows.setCell(rowAt(0), note.id, const TextValue('vue'));

        final rows = await store.rows.watchRows(sheet.id).first;

        expect(rows.first[note.id], const TextValue('vue'));
      });
    });

    group('styles, catégories et hauteur', () {
      late Sheet sheet;
      late ColumnDef column;
      late SheetRow row;

      setUp(() async {
        sheet = await store.sheets.createSheet(name: 'S');
        column = await store.columns.addColumn(sheet.id);
        row = await store.rows.addRow(sheet.id);
      });

      test('une colonne neuve n\'a ni style ni catégories', () async {
        final saved = (await store.columns.getColumns(sheet.id)).single;
        expect(saved.style, CellStyle.none);
        expect(saved.categories, isEmpty);
        expect(saved.pillColors, isEmpty);
      });

      test('les couleurs des puces d\'une colonne sont relues, et se '
          'retirent', () async {
        await store.columns.updateColumn(
          column.copyWith(
            categories: const [
              Category.identifiedByItsName('À faire'),
              Category.identifiedByItsName('Terminé'),
            ],
            pillColors: {'À faire': 0xFFFFD4CF, 'Terminé': 0xFF2E7D32},
          ),
        );
        expect((await store.columns.getColumns(sheet.id)).single.pillColors, {
          'À faire': 0xFFFFD4CF,
          'Terminé': 0xFF2E7D32,
        });

        await store.columns.updateColumn(column.copyWith(pillColors: {}));
        expect(
          (await store.columns.getColumns(sheet.id)).single.pillColors,
          isEmpty,
        );
      });

      test('le style et les catégories d\'une colonne sont relus', () async {
        const style = CellStyle(
          bold: true,
          italic: false,
          align: TextAlignment.center,
          boolDisplay: BoolDisplay.toggle,
          percentDisplay: PercentDisplay.bar,
        );
        const categories = [
          Category(id: 'to-do', name: 'À faire'),
          Category(id: 'done', name: 'Terminé'),
        ];
        await store.columns.updateColumn(
          column.copyWith(style: style, categories: categories),
        );

        final saved = (await store.columns.getColumns(sheet.id)).single;
        expect(saved.style, style);
        expect(saved.categories, categories);
      });

      test('toutes les propriétés du style sont relues', () async {
        const style = CellStyle(
          font: CellFont.serif,
          fontSize: 14,
          textColor: 0xFFB3261E,
          fillColor: 0xFFFFF4CC,
          border: CellBorder.box,
          wrap: true,
          numberFormat: NumberDisplay.currency,
          decimals: 2,
        );
        await store.rows.setCellStyle(row.id, column.id, style);
        await store.columns.updateColumn(column.copyWith(style: style));

        expect((await store.rows.getRows(sheet.id)).single.styles, {
          column.id: style,
        });
        expect((await store.columns.getColumns(sheet.id)).single.style, style);
      });

      test('le style d\'une cellule est relu, même si elle est vide', () async {
        const style = CellStyle(underline: true, align: TextAlignment.right);
        await store.rows.setCellStyle(row.id, column.id, style);

        final saved = (await store.rows.getRows(sheet.id)).single;
        expect(saved.styles, {column.id: style});
        expect(saved.cells, isEmpty);
      });

      test('valeur et style d\'une cellule sont indépendants', () async {
        const style = CellStyle(bold: true);
        await store.rows.setCell(row.id, column.id, const TextValue('x'));
        await store.rows.setCellStyle(row.id, column.id, style);
        await store.rows.setCell(row.id, column.id, null);

        var saved = (await store.rows.getRows(sheet.id)).single;
        expect(saved.cells, isEmpty);
        expect(saved.styles, {column.id: style});

        await store.rows.setCell(row.id, column.id, const TextValue('y'));
        await store.rows.setCellStyle(row.id, column.id, null);
        saved = (await store.rows.getRows(sheet.id)).single;
        expect(saved.cells, {column.id: const TextValue('y')});
        expect(saved.styles, isEmpty);
      });

      test('un style vide retire le style de la cellule', () async {
        await store.rows.setCellStyle(
          row.id,
          column.id,
          const CellStyle(bold: true),
        );
        await store.rows.setCellStyle(row.id, column.id, CellStyle.none);

        expect((await store.rows.getRows(sheet.id)).single.styles, isEmpty);
      });

      test(
        'plusieurs cellules stylées et remplies sur une même ligne',
        () async {
          final second = await store.columns.addColumn(sheet.id);
          await store.rows.setCell(row.id, column.id, const TextValue('a'));
          await store.rows.setCell(row.id, second.id, const TextValue('b'));
          await store.rows.setCellStyle(
            row.id,
            column.id,
            const CellStyle(bold: true),
          );
          await store.rows.setCellStyle(
            row.id,
            second.id,
            const CellStyle(italic: true),
          );

          final saved = (await store.rows.getRows(sheet.id)).single;
          expect(saved.cells, {
            column.id: const TextValue('a'),
            second.id: const TextValue('b'),
          });
          expect(saved.styles, {
            column.id: const CellStyle(bold: true),
            second.id: const CellStyle(italic: true),
          });
        },
      );

      test(
        'supprimer une colonne retire aussi les styles de ses cellules',
        () async {
          await store.rows.setCellStyle(
            row.id,
            column.id,
            const CellStyle(bold: true),
          );
          await store.columns.deleteColumn(column.id);

          expect((await store.rows.getRows(sheet.id)).single.styles, isEmpty);
        },
      );

      test('la hauteur d\'une ligne se règle et se rétablit', () async {
        expect((await store.rows.getRows(sheet.id)).single.height, isNull);

        await store.rows.setRowHeight(row.id, 44);
        expect((await store.rows.getRows(sheet.id)).single.height, 44);

        await store.rows.setRowHeight(row.id, null);
        expect((await store.rows.getRows(sheet.id)).single.height, isNull);
      });
    });

    group('formules et cases de calcul', () {
      late Sheet sheet;

      setUp(() async => sheet = await store.sheets.createSheet(name: 'F'));

      test('une colonne Formule garde sa formule', () async {
        final column = await store.columns.addColumn(
          sheet.id,
          name: 'Total',
          type: ColumnType.formula,
        );
        expect(column.type, ColumnType.formula);
        expect(column.formula, isEmpty);

        await store.columns.updateColumn(
          column.copyWith(formula: 'Quantité × Prix'),
        );

        final saved = (await store.columns.getColumns(sheet.id)).single;
        expect(saved.type, ColumnType.formula);
        expect(saved.formula, 'Quantité × Prix');
      });

      test('la case de regroupement et les cases de calcul sont '
          'enregistrées', () async {
        final column = await store.columns.addColumn(sheet.id, name: 'Budget');

        await store.columns.updateColumn(
          column.copyWith(
            groupCalc: '=Somme(Budget)',
            calcCells: const {0: 'Total', 2: '=Moyenne(Budget)'},
          ),
        );

        final saved = (await store.columns.getColumns(sheet.id)).single;
        expect(saved.groupCalc, '=Somme(Budget)');
        expect(saved.calcCells, {0: 'Total', 2: '=Moyenne(Budget)'});

        // Emptying them removes them.
        await store.columns.updateColumn(
          saved.copyWith(groupCalc: '', calcCells: const {}),
        );
        final cleared = (await store.columns.getColumns(sheet.id)).single;
        expect(cleared.groupCalc, isEmpty);
        expect(cleared.calcCells, isEmpty);
      });

      test('le regroupement fait partie d\'une vue', () async {
        final column = await store.columns.addColumn(
          sheet.id,
          type: ColumnType.singleCategory,
        );
        final spec = ViewSpec(groupBy: column.id);

        await store.views.createView(sheet.id, name: 'Par statut', spec: spec);

        final saved = (await store.views.getViews(sheet.id)).single;
        expect(saved.spec.groupBy, column.id);
        expect(saved.spec, spec);
      });
    });

    group('vues enregistrées', () {
      late Sheet sheet;
      late ColumnDef status;
      late ColumnDef due;

      setUp(() async {
        sheet = await store.sheets.createSheet(name: 'S');
        status = await store.columns.addColumn(
          sheet.id,
          type: ColumnType.singleCategory,
        );
        due = await store.columns.addColumn(sheet.id, type: ColumnType.date);
      });

      test(
        'une vue est relue à l\'identique, avec tous les critères',
        () async {
          final text = await store.columns.addColumn(sheet.id);
          final number = await store.columns.addColumn(sheet.id);
          final duration = await store.columns.addColumn(sheet.id);
          final flag = await store.columns.addColumn(sheet.id);
          final link = await store.columns.addColumn(sheet.id);
          final spec = ViewSpec(
            layout: ViewLayout.kanban(status.id),
            query: RowQuery(
              sort: SortSpec(due.id, ascending: false),
              filters: {
                status.id: CategoryAnyOf(['En cours', 'À faire']),
                due.id: DateRange(
                  from: DateValue(2026, 12, 1),
                  to: DateValue(2026, 12, 31),
                ),
                text.id: const TextContains('client'),
                number.id: const NumberRange(min: 10.5),
                duration.id: const DurationRange(max: Duration(hours: 2)),
                flag.id: const BoolIs(false),
                link.id: ReferenceAnyOf(const [RowId('r1')]),
              },
            ),
            hiddenColumnIds: [due.id],
          );

          final created = await store.views.createView(
            sheet.id,
            name: 'À traiter',
            spec: spec,
          );

          final saved = (await store.views.getViews(sheet.id)).single;
          expect(saved, created);
          expect(saved.name, 'À traiter');
          expect(saved.spec, spec);
          expect(saved.position, 0);
        },
      );

      test('chaque affichage est relu, avec sa colonne et son '
          'regroupement', () async {
        final layouts = [
          const ViewLayout.grid(),
          ViewLayout.kanban(status.id),
          ViewLayout.calendar(due.id),
          ViewLayout.timeline(due.id),
          const ViewLayout.timeline(),
        ];
        for (final (index, layout) in layouts.indexed) {
          await store.views.createView(
            sheet.id,
            name: 'Vue $index',
            spec: ViewSpec(layout: layout, groupBy: status.id),
          );
        }

        final views = await store.views.getViews(sheet.id);
        expect([for (final view in views) view.spec.layout], layouts);
        expect(views.map((view) => view.spec.groupBy), everyElement(status.id));
      });

      test('les vues sont ordonnées et propres à chaque feuille', () async {
        final other = await store.sheets.createSheet(name: 'Autre');
        await store.views.createView(sheet.id, name: 'A', spec: ViewSpec.full);
        await store.views.createView(sheet.id, name: 'B', spec: ViewSpec.full);
        await store.views.createView(other.id, name: 'C', spec: ViewSpec.full);

        final views = await store.views.getViews(sheet.id);
        expect(views.map((v) => v.name), ['A', 'B']);
        expect(views.map((v) => v.position), [0, 1]);
        expect(await store.views.getViews(other.id), hasLength(1));
      });

      test('supprimer une vue resserre les rangs', () async {
        final a = await store.views.createView(
          sheet.id,
          name: 'A',
          spec: ViewSpec.full,
        );
        await store.views.createView(sheet.id, name: 'B', spec: ViewSpec.full);

        await store.views.deleteView(a.id);

        final views = await store.views.getViews(sheet.id);
        expect(views.map((v) => v.name), ['B']);
        expect(views.single.position, 0);
      });

      test(
        'modifier une vue change son nom et son contenu, pas son rang',
        () async {
          await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );
          final b = await store.views.createView(
            sheet.id,
            name: 'B',
            spec: ViewSpec.full,
          );
          final spec = ViewSpec(layout: const ViewLayout.kanban());

          await store.views.updateView(
            b.copyWith(name: 'Suivi', spec: spec, position: 0),
          );

          final views = await store.views.getViews(sheet.id);
          expect(views.map((v) => v.name), ['A', 'Suivi']);
          expect(views.last.spec, spec);
          expect(views.last.position, 1);
        },
      );

      group('vue par défaut', () {
        Future<List<String>> defaultViewNames(SheetId sheetId) async => [
          for (final view in await store.views.getViews(sheetId))
            if (view.isDefault) view.name,
        ];

        test('une vue créée n\'est pas la vue par défaut', () async {
          final created = await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );

          expect(created.isDefault, isFalse);
          expect(await defaultViewNames(sheet.id), isEmpty);
        });

        test('en choisir une retire ce rôle à l\'ancienne, et null le rend à '
            'la vue complète', () async {
          final a = await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );
          final b = await store.views.createView(
            sheet.id,
            name: 'B',
            spec: ViewSpec.full,
          );

          await store.views.setDefaultView(sheet.id, a.id);
          expect(await defaultViewNames(sheet.id), ['A']);

          await store.views.setDefaultView(sheet.id, b.id);
          expect(await defaultViewNames(sheet.id), ['B']);

          await store.views.setDefaultView(sheet.id, null);
          expect(await defaultViewNames(sheet.id), isEmpty);
        });

        test('chaque feuille a la sienne', () async {
          final other = await store.sheets.createSheet(name: 'Autre');
          final a = await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );
          final c = await store.views.createView(
            other.id,
            name: 'C',
            spec: ViewSpec.full,
          );

          await store.views.setDefaultView(sheet.id, a.id);
          await store.views.setDefaultView(other.id, c.id);

          expect(await defaultViewNames(sheet.id), ['A']);
          expect(await defaultViewNames(other.id), ['C']);
        });

        test('modifier la vue par défaut la laisse par défaut', () async {
          final a = await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );
          await store.views.setDefaultView(sheet.id, a.id);

          // The copy says otherwise: updateView does not save that role.
          await store.views.updateView(
            a.copyWith(
              name: 'Suivi',
              spec: ViewSpec(groupBy: status.id),
            ),
          );

          expect(await defaultViewNames(sheet.id), ['Suivi']);
        });

        test('supprimer la vue par défaut rend ce rôle à la vue complète, '
            'pas à une autre vue', () async {
          final a = await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );
          await store.views.createView(
            sheet.id,
            name: 'B',
            spec: ViewSpec.full,
          );
          await store.views.setDefaultView(sheet.id, a.id);

          await store.views.deleteView(a.id);

          expect(await defaultViewNames(sheet.id), isEmpty);
        });

        test('watchViews émet après un changement de vue par défaut', () async {
          final a = await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );
          final defaults = store.views
              .watchViews(sheet.id)
              .map((views) => [for (final v in views) v.isDefault]);
          final seen = expectLater(defaults, emitsThrough(equals([true])));

          await store.views.setDefaultView(sheet.id, a.id);

          await seen;
        });

        test('annuler remet la vue par défaut', () async {
          final a = await store.views.createView(
            sheet.id,
            name: 'A',
            spec: ViewSpec.full,
          );
          final b = await store.views.createView(
            sheet.id,
            name: 'B',
            spec: ViewSpec.full,
          );
          await store.views.setDefaultView(sheet.id, a.id);
          final history = UndoHistory(store);

          await history.change(
            'Vue par défaut',
            () => history.recordingStore.views.setDefaultView(sheet.id, b.id),
          );
          await history.undo();

          expect(await defaultViewNames(sheet.id), ['A']);
        });
      });

      test('supprimer une feuille supprime ses vues', () async {
        await store.views.createView(sheet.id, name: 'A', spec: ViewSpec.full);
        await store.sheets.deleteSheet(sheet.id);

        expect(await store.views.getViews(sheet.id), isEmpty);
      });

      test('watchViews émet après un enregistrement', () async {
        final names = store.views
            .watchViews(sheet.id)
            .map((views) => views.map((v) => v.name).toList());
        final seen = expectLater(names, emitsThrough(equals(['Suivi'])));
        await store.views.createView(
          sheet.id,
          name: 'Suivi',
          spec: ViewSpec(layout: ViewLayout.calendar(due.id)),
        );
        await seen;
      });
    });

    group('flux', () {
      test('watchSheets émet l\'état courant puis les changements', () async {
        await store.sheets.createSheet(name: 'A');

        final names = store.sheets.watchSheets().map(
          (sheets) => sheets.map((s) => s.name).toList(),
        );
        final seen = expectLater(names, emitsThrough(equals(['A', 'B'])));
        await store.sheets.createSheet(name: 'B');
        await seen;
      });

      test('watchRows émet après l\'écriture d\'une cellule', () async {
        final sheet = await store.sheets.createSheet(name: 'S');
        final column = await store.columns.addColumn(sheet.id);
        final row = await store.rows.addRow(sheet.id);

        final values = store.rows
            .watchRows(sheet.id)
            .map((rows) => rows.isEmpty ? null : rows.single[column.id]);
        final seen = expectLater(values, emitsThrough(const NumberValue(42)));
        await store.rows.setCell(row.id, column.id, const NumberValue(42));
        await seen;
      });

      test('watchRows émet le nouvel ordre des lignes', () async {
        final sheet = await store.sheets.createSheet(name: 'S');
        final first = await store.rows.addRow(sheet.id);
        final second = await store.rows.addRow(sheet.id);

        final ids = store.rows
            .watchRows(sheet.id)
            .map((rows) => rows.map((r) => r.id).toList());
        final seen = expectLater(
          ids,
          emitsThrough(equals([second.id, first.id])),
        );
        await store.rows.moveRowsTo(sheet.id, {second.id: 0});
        await seen;
      });

      test('watchColumns émet après un changement de colonne', () async {
        final sheet = await store.sheets.createSheet(name: 'S');
        final column = await store.columns.addColumn(sheet.id);

        final names = store.columns
            .watchColumns(sheet.id)
            .map((columns) => columns.map((c) => c.name).toList());
        final seen = expectLater(names, emitsThrough(equals(['Statut'])));
        await store.columns.updateColumn(column.copyWith(name: 'Statut'));
        await seen;
      });
    });

    group('transaction', () {
      test('tout est enregistré quand l\'action réussit', () async {
        final sheet = await store.transaction(() async {
          final created = await store.sheets.createSheet(name: 'S');
          await store.columns.addColumn(created.id);
          await store.rows.addRow(created.id);
          return created;
        });

        expect(await store.sheets.getSheets(), hasLength(1));
        expect(await store.columns.getColumns(sheet.id), hasLength(1));
        expect(await store.rows.getRows(sheet.id), hasLength(1));
      });

      test('rien n\'est enregistré quand l\'action échoue', () async {
        await store.sheets.createSheet(name: 'Avant');

        await expectLater(
          store.transaction(() async {
            await store.sheets.createSheet(name: 'Pendant');
            throw StateError('échec volontaire');
          }),
          throwsStateError,
        );

        final sheets = await store.sheets.getSheets();
        expect(sheets.map((s) => s.name), ['Avant']);
      });
    });

    group('relire un élément seul et le remettre en place', () {
      test(
        'getColumn, getRow et getView rendent l\'élément, ou null',
        () async {
          final sheet = await store.sheets.createSheet(name: 'Tâches');
          final column = await store.columns.addColumn(sheet.id, name: 'Titre');
          final row = await store.rows.addRow(sheet.id);
          await store.rows.setCell(row.id, column.id, const TextValue('A'));
          await store.rows.setCellStyle(
            row.id,
            column.id,
            const CellStyle(bold: true),
          );
          await store.rows.setRowHeight(row.id, 40);
          final view = await store.views.createView(
            sheet.id,
            name: 'Vue',
            spec: ViewSpec(hiddenColumnIds: {column.id}),
          );

          expect(
            await store.columns.getColumn(column.id),
            (await store.columns.getColumns(sheet.id)).single,
          );
          expect(
            await store.rows.getRow(row.id),
            (await store.rows.getRows(sheet.id)).single,
          );
          expect(
            await store.views.getView(view.id),
            (await store.views.getViews(sheet.id)).single,
          );
          expect(
            await store.columns.getColumn(const ColumnId('absente')),
            isNull,
          );
          expect(await store.rows.getRow(const RowId('absente')), isNull);
          expect(await store.views.getView(const ViewId('absente')), isNull);
        },
      );

      test('une ligne sans cellule se relit seule', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final row = await store.rows.addRow(sheet.id);

        expect(await store.rows.getRow(row.id), row);
      });

      test('une feuille remise reprend sa place, ou la dernière au-delà de '
          'la fin', () async {
        final a = await store.sheets.createSheet(name: 'A');
        final b = await store.sheets.createSheet(name: 'B');
        final c = await store.sheets.createSheet(name: 'C');

        await store.sheets.deleteSheet(b.id);
        await store.sheets.insertSheet(b);
        expect(await store.sheets.getSheets(), [a, b, c]);

        await store.sheets.deleteSheet(b.id);
        await store.sheets.insertSheet(b.copyWith(position: 10));
        expect(await store.sheets.getSheets(), [
          a,
          c.copyWith(position: 1),
          b.copyWith(position: 2),
        ]);
      });

      test('une colonne remise reprend sa place, ses réglages et ses '
          'cellules', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        await store.columns.addColumn(sheet.id, name: 'Titre');
        final budget = await store.columns.addColumn(
          sheet.id,
          name: 'Budget',
          type: ColumnType.quantity,
        );
        await store.columns.addColumn(sheet.id, name: 'Statut');
        await store.columns.updateColumn(
          budget.copyWith(
            width: 200,
            style: const CellStyle(bold: true),
            quantityUnit: QuantityUnit.kilometer,
            groupCalc: '=Somme(Budget)',
            calcCells: {0: '=1'},
            pillColors: {'x': 0xFF00FF00},
            constraints: const ColumnConstraints(
              notEmpty: ConstraintSeverity.error,
            ),
          ),
        );
        final first = await store.rows.addRow(sheet.id);
        final second = await store.rows.addRow(sheet.id);
        await store.rows.setCell(first.id, budget.id, const NumberValue(3));
        await store.rows.setCell(second.id, budget.id, const NumberValue(5));
        await store.rows.setCellStyle(
          second.id,
          budget.id,
          const CellStyle(italic: true),
        );
        final columnsBefore = await store.columns.getColumns(sheet.id);
        final rowsBefore = await store.rows.getRows(sheet.id);

        await store.columns.deleteColumn(budget.id);
        await store.columns.insertColumn(
          columnsBefore[1],
          cells: {
            first.id: const NumberValue(3),
            second.id: const NumberValue(5),
          },
          styles: {second.id: const CellStyle(italic: true)},
        );

        expect(await store.columns.getColumns(sheet.id), columnsBefore);
        expect(await store.rows.getRows(sheet.id), rowsBefore);
      });

      test(
        'une colonne remise au-delà de la fin se place en dernière',
        () async {
          final sheet = await store.sheets.createSheet(name: 'Tâches');
          final a = await store.columns.addColumn(sheet.id, name: 'A');
          final b = await store.columns.addColumn(sheet.id, name: 'B');

          await store.columns.deleteColumn(a.id);
          await store.columns.insertColumn(a.copyWith(position: 10));

          final columns = await store.columns.getColumns(sheet.id);
          expect(columns.map((c) => c.id), [b.id, a.id]);
          expect(columns.map((c) => c.position), [0, 1]);
        },
      );

      test('des lignes remises reprennent leur place, avec leur hauteur, '
          'leurs cellules et leurs styles', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final column = await store.columns.addColumn(sheet.id);
        final rows = [
          for (var i = 0; i < 5; i++) await store.rows.addRow(sheet.id),
        ];
        for (final (index, row) in rows.indexed) {
          await store.rows.setCell(row.id, column.id, TextValue('$index'));
        }
        await store.rows.setRowHeight(rows[3].id, 40);
        await store.rows.setCellStyle(
          rows[1].id,
          column.id,
          const CellStyle(bold: true),
        );
        final before = await store.rows.getRows(sheet.id);

        await store.rows.deleteRows([rows[1].id, rows[3].id]);
        await store.rows.insertRows([before[1], before[3]]);

        expect(await store.rows.getRows(sheet.id), before);
      });

      test('une ligne remise au-delà de la fin se place en dernière', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final first = await store.rows.addRow(sheet.id);
        final second = await store.rows.addRow(sheet.id);

        await store.rows.deleteRows([first.id]);
        await store.rows.insertRows([first.copyWith(position: 10)]);

        final rows = await store.rows.getRows(sheet.id);
        expect(rows.map((r) => r.id), [second.id, first.id]);
        expect(rows.map((r) => r.position), [0, 1]);
      });

      test('des lignes de plusieurs feuilles se remettent ensemble', () async {
        final a = await store.sheets.createSheet(name: 'A');
        final b = await store.sheets.createSheet(name: 'B');
        final rowsOfA = [
          await store.rows.addRow(a.id),
          await store.rows.addRow(a.id),
        ];
        final rowsOfB = [
          await store.rows.addRow(b.id),
          await store.rows.addRow(b.id),
        ];

        await store.rows.deleteRows([rowsOfA[0].id, rowsOfB[1].id]);
        await store.rows.insertRows([rowsOfA[0], rowsOfB[1]]);

        expect(await store.rows.getRows(a.id), rowsOfA);
        expect(await store.rows.getRows(b.id), rowsOfB);
      });

      test('une vue remise reprend sa place et son contenu, sans être la vue '
          'par défaut', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final column = await store.columns.addColumn(sheet.id);
        final a = await store.views.createView(
          sheet.id,
          name: 'A',
          spec: ViewSpec.full,
        );
        final b = await store.views.createView(
          sheet.id,
          name: 'B',
          spec: ViewSpec(hiddenColumnIds: {column.id}),
        );
        final c = await store.views.createView(
          sheet.id,
          name: 'C',
          spec: ViewSpec.full,
        );
        await store.views.setDefaultView(sheet.id, b.id);
        final defaultB = (await store.views.getView(b.id))!;

        await store.views.deleteView(b.id);
        await store.views.insertView(defaultB);

        expect(await store.views.getViews(sheet.id), [a, b, c]);
      });

      test('les flux ouverts voient ce qui est remis en place', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final column = await store.columns.addColumn(sheet.id, name: 'Titre');
        await store.columns.addColumn(sheet.id, name: 'Note');
        await store.columns.deleteColumn(column.id);

        final names = store.columns
            .watchColumns(sheet.id)
            .map((columns) => [for (final c in columns) c.name]);
        final seen = expectLater(
          names,
          emitsThrough(equals(['Titre', 'Note'])),
        );
        await store.columns.insertColumn(column);

        await seen;
      });
    });

    group('annulation par opérations inverses', () {
      test('annuler remet tout le classeur à l\'identique, rétablir refait '
          'tout', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final other = await store.sheets.createSheet(name: 'Équipe');
        final column = await store.columns.addColumn(
          sheet.id,
          name: 'Titre',
          type: ColumnType.text,
        );
        await store.columns.updateColumn(
          column.copyWith(style: const CellStyle(bold: true), formula: 'x'),
        );
        final second = await store.columns.addColumn(sheet.id, name: 'Note');
        final row = await store.rows.addRow(sheet.id);
        final next = await store.rows.addRow(sheet.id);
        await store.rows.setCell(row.id, column.id, const TextValue('A'));
        await store.rows.setCell(next.id, column.id, const TextValue('C'));
        await store.rows.setCell(next.id, second.id, const TextValue('D'));
        await store.rows.setCellStyle(
          row.id,
          column.id,
          const CellStyle(fillColor: 0xFFFFF4CC),
        );
        await store.rows.setRowHeight(row.id, 40);
        final view = await store.views.createView(
          sheet.id,
          name: 'Vue',
          spec: ViewSpec(hiddenColumnIds: {column.id}),
        );
        await store.views.setDefaultView(sheet.id, view.id);
        final otherColumn = await store.columns.addColumn(other.id);
        final otherRow = await store.rows.addRow(other.id);
        await store.rows.setCell(
          otherRow.id,
          otherColumn.id,
          const TextValue('E'),
        );
        await store.views.createView(
          other.id,
          name: 'Équipe',
          spec: ViewSpec.full,
        );

        Future<List<Object>> read() async => [
          await store.sheets.getSheets(),
          for (final s in await store.sheets.getSheets()) ...[
            await store.columns.getColumns(s.id),
            await store.rows.getRows(s.id),
            await store.views.getViews(s.id),
          ],
        ];
        final before = await read();
        final history = UndoHistory(store);
        final recording = history.recordingStore;

        // Everything changes: content, styles, additions, deletions.
        await history.change('Tout', () async {
          await recording.rows.setCell(row.id, column.id, const TextValue('B'));
          await recording.rows.setCellStyle(row.id, column.id, null);
          await recording.rows.setRowHeight(row.id, null);
          await recording.columns.updateColumn(
            column.copyWith(name: 'Intitulé', formula: ''),
          );
          final added = await recording.rows.addRow(sheet.id);
          await recording.rows.moveRowsTo(sheet.id, {added.id: 0, row.id: 2});
          await recording.columns.addColumn(sheet.id, name: 'Neuve');
          await recording.columns.reorderColumns(sheet.id, [
            second.id,
            column.id,
            for (final c in await recording.columns.getColumns(sheet.id))
              if (c.id != second.id && c.id != column.id) c.id,
          ]);
          await recording.views.updateView(view.copyWith(name: 'Renommée'));
          await recording.views.deleteView(view.id);
          await recording.rows.deleteRows([row.id]);
          await recording.columns.deleteColumn(second.id);
          await recording.sheets.renameSheet(sheet.id, 'Tâches 2');
          await recording.sheets.deleteSheet(other.id);
        });
        final after = await read();
        expect(after, isNot(before));

        expect(await history.undo(), isTrue);
        expect(await read(), before);
        final restored = (await store.rows.getRows(sheet.id)).first;
        expect(restored.id, row.id);
        expect(restored.cells, {column.id: const TextValue('A')});

        expect(await history.redo(), isTrue);
        expect(await read(), after);
        expect(await history.undo(), isTrue);
        expect(await read(), before);
      });

      test('l\'unité d\'une colonne revient en annulant', () async {
        final sheet = await store.sheets.createSheet(name: 'Trajets');
        final column = await store.columns.addColumn(
          sheet.id,
          type: ColumnType.quantity,
        );
        await store.columns.updateColumn(
          column.copyWith(quantityUnit: QuantityUnit.kilometer),
        );
        Future<ColumnDef> saved() async =>
            (await store.columns.getColumns(sheet.id)).single;
        final history = UndoHistory(store);

        await history.change(
          'Unité',
          () async => history.recordingStore.columns.updateColumn(
            (await saved()).copyWith(quantityUnit: QuantityUnit.meter),
          ),
        );
        await history.undo();

        expect((await saved()).quantityUnit, QuantityUnit.kilometer);
      });

      test('les flux ouverts voient l\'annulation', () async {
        final sheet = await store.sheets.createSheet(name: 'A');
        final history = UndoHistory(store);
        await history.change(
          'Renommage',
          () => history.recordingStore.sheets.renameSheet(sheet.id, 'B'),
        );

        final names = store.sheets.watchSheets().map(
          (sheets) => sheets.map((s) => s.name).join(),
        );
        final seen = <String>[];
        final subscription = names.listen(seen.add);
        await pumpEventQueue();
        await history.undo();
        await pumpEventQueue();
        await subscription.cancel();

        expect(seen.first, 'B');
        expect(seen.last, 'A');
      });

      test('annuler et rétablir se répètent', () async {
        final sheet = await store.sheets.createSheet(name: 'A');
        final history = UndoHistory(store);
        await history.change(
          'Renommage',
          () => history.recordingStore.sheets.renameSheet(sheet.id, 'B'),
        );
        for (var i = 0; i < 2; i++) {
          await history.undo();
          expect((await store.sheets.getSheets()).single.name, 'A');
          await history.redo();
          expect((await store.sheets.getSheets()).single.name, 'B');
        }
      });

      test('annuler seule une étape laisse de côté ce qui a été supprimé '
          'depuis', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final column = await store.columns.addColumn(sheet.id);
        await store.columns.addColumn(sheet.id);
        final row = await store.rows.addRow(sheet.id);
        final history = UndoHistory(store);
        final recording = history.recordingStore;
        await history.change(
          'Saisie',
          () => recording.rows.setCell(row.id, column.id, const TextValue('A')),
        );
        await history.change(
          'Suppression',
          () => recording.columns.deleteColumn(column.id),
        );

        await history.revert(history.done.first);

        expect(await store.columns.getColumn(column.id), isNull);
        expect(history.done.map((entry) => entry.label), [
          'Saisie',
          'Suppression',
        ]);
      });

      test(
        'un déplacement de lignes, annulé seul, remet les lignes '
        'déplacées dans leur ordre et laisse celles ajoutées depuis',
        () async {
          final sheet = await store.sheets.createSheet(name: 'Tâches');
          final first = await store.rows.addRow(sheet.id);
          final second = await store.rows.addRow(sheet.id);
          final third = await store.rows.addRow(sheet.id);
          final history = UndoHistory(store);
          final recording = history.recordingStore;
          await history.change(
            'Déplacement',
            () => recording.rows.moveRowsTo(sheet.id, {third.id: 0}),
          );
          final added = await history.change(
            'Ajout',
            () => recording.rows.addRow(sheet.id),
          );

          await history.revert(history.done.first);

          final rows = await store.rows.getRows(sheet.id);
          expect(rows.map((r) => r.id), [
            first.id,
            second.id,
            third.id,
            added.id,
          ]);
          expect(rows.map((r) => r.position), [0, 1, 2, 3]);
        },
      );

      test(
        'un déplacement de lignes, annulé seul après la suppression de '
        'lignes, met en dernier une ligne dont la place n\'existe plus',
        () async {
          final sheet = await store.sheets.createSheet(name: 'Tâches');
          final rows = [
            for (var index = 0; index < 4; index++)
              await store.rows.addRow(sheet.id),
          ];
          final history = UndoHistory(store);
          final recording = history.recordingStore;
          await history.change(
            'Déplacement',
            () => recording.rows.moveRowsTo(sheet.id, {rows[3].id: 0}),
          );
          await history.change(
            'Suppression',
            () => recording.rows.deleteRows([rows[0].id, rows[1].id]),
          );

          await history.revert(history.done.first);

          final kept = await store.rows.getRows(sheet.id);
          expect(kept.map((r) => r.id), [rows[2].id, rows[3].id]);
          expect(kept.map((r) => r.position), [0, 1]);
        },
      );

      test('une colonne supprimée, annulée seule, revient avec les cellules '
          'des lignes encore là', () async {
        final sheet = await store.sheets.createSheet(name: 'Tâches');
        final column = await store.columns.addColumn(sheet.id);
        await store.columns.addColumn(sheet.id);
        final kept = await store.rows.addRow(sheet.id);
        final deleted = await store.rows.addRow(sheet.id);
        await store.rows.setCell(kept.id, column.id, const TextValue('A'));
        await store.rows.setCell(deleted.id, column.id, const TextValue('B'));
        final history = UndoHistory(store);
        final recording = history.recordingStore;
        await history.change(
          'Suppression de la colonne',
          () => recording.columns.deleteColumn(column.id),
        );
        await history.change(
          'Suppression de la ligne',
          () => recording.rows.deleteRows([deleted.id]),
        );

        await history.revert(history.done.first);

        expect(await store.columns.getColumn(column.id), isNotNull);
        final rows = await store.rows.getRows(sheet.id);
        expect(rows.map((row) => row.id), [kept.id]);
        expect(rows.single[column.id], const TextValue('A'));

        // Undoing the revert deletes the column again.
        await history.undo();
        expect(await store.columns.getColumn(column.id), isNull);
      });
    });

    group('modifications simultanées', () {
      test(
        'renommer et styler une colonne en même temps garde les deux',
        () async {
          final service = WorkbookService(store);
          final sheet = await service.createSheet(columnCount: 1, rowCount: 1);
          // The copy the screen has at hand for both actions.
          final copy = (await store.columns.getColumns(sheet.id)).single;

          await Future.wait([
            service.renameColumn(copy, 'Prix'),
            service.styleColumn(copy, const CellStyle(bold: true)),
            service.resizeColumn(copy, 222),
          ]);

          final column = (await store.columns.getColumns(sheet.id)).single;
          expect(column.name, 'Prix');
          expect(column.style.bold, isTrue);
          expect(column.width, 222);
        },
      );
    });

    group('fichier de classeur', () {
      test('un classeur écrit dans un fichier se rouvre à l\'identique dans '
          'un autre stockage', () async {
        final service = WorkbookService(store);
        final team = await service.createSheet(
          name: 'Équipe',
          columnCount: 1,
          rowCount: 2,
        );
        final name = (await store.columns.getColumns(team.id)).single;
        final people = await store.rows.getRows(team.id);
        await store.rows.setCell(people[0].id, name.id, const TextValue('A'));
        await store.rows.setCell(people[1].id, name.id, const TextValue('B'));

        final tasks = await service.createSheet(
          name: 'Tâches',
          columnCount: 8,
          rowCount: 2,
        );
        const types = [
          ColumnType.text,
          ColumnType.number,
          ColumnType.date,
          ColumnType.duration,
          ColumnType.multiCategory,
          ColumnType.boolean,
          ColumnType.reference,
          ColumnType.formula,
        ];
        for (final (index, type) in types.indexed) {
          await service.changeColumnType(
            (await store.columns.getColumns(tasks.id))[index],
            type,
          );
        }
        var columns = await store.columns.getColumns(tasks.id);
        await service.configureReference(
          columns[6],
          ReferenceConfig(
            targetSheetId: team.id,
            cardinality: Cardinality.many,
            searchColumnIds: [name.id],
          ),
        );
        await service.setFormula(columns[7], '[B] × 2');
        columns = await store.columns.getColumns(tasks.id);
        await service.setCalcCell(columns[1], 2, '=SOMME([B])');
        await service.styleColumn(
          columns[1],
          const CellStyle(bold: true, decimals: 2, textColor: 0xFF1C2026),
        );
        await service.resizeColumn(columns[0], 155.33203125);
        await service.reorderCategories(columns[4], ['Design', 'Urgent']);
        final rows = await store.rows.getRows(tasks.id);
        final values = <CellValue>[
          const TextValue('Maquette'),
          const NumberValue(1200.5),
          DateValue(2026, 12, 4),
          const DurationValue(Duration(hours: 6, minutes: 30)),
          CategoryValue(['Design', 'Urgent']),
          const BoolValue(true),
          ReferenceValue([people[1].id, people[0].id]),
        ];
        for (final (index, value) in values.indexed) {
          await store.rows.setCell(rows[0].id, columns[index].id, value);
        }
        await service.styleCell(
          rows[0],
          columns[0],
          const CellStyle(italic: true, fillColor: 0xFFFFF4C2),
        );
        await service.resizeRow(rows[1], 44.5);
        await service.saveView(
          tasks.id,
          ViewSpec(
            layout: ViewLayout.calendar(columns[2].id),
            query: RowQuery(
              sort: SortSpec(columns[1].id, ascending: false),
              filters: {
                columns[6].id: ReferenceAnyOf([people[1].id]),
              },
            ),
            hiddenColumnIds: [columns[3].id],
            groupBy: columns[4].id,
          ),
          name: 'Suivi',
        );
        await service.setDefaultView(
          tasks.id,
          (await store.views.getViews(tasks.id)).single.id,
        );

        final file = encodeWorkbookJson(await service.exportWorkbook());
        final other = await open();
        addTearDown(other.close);
        final otherService = WorkbookService(other);
        await otherService.createSheet(name: 'À remplacer');
        await otherService.replaceWorkbook(decodeWorkbookJson(file));
        final reopened = encodeWorkbookJson(
          await otherService.exportWorkbook(),
        );

        // Same content, identifiers aside: each one is replaced with its rank
        // of appearance in the file.
        String shape(String text) {
          final seen = <String, String>{};
          return text.replaceAllMapped(
            RegExp(
              '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
            ),
            (match) => seen.putIfAbsent(match[0]!, () => '#${seen.length}'),
          );
        }

        expect(shape(reopened), shape(file));
        expect(reopened, isNot(file));
        expect(reopened, contains('"Suivi"'));
        expect(reopened, contains('"default":true'));

        // Undoing gives the previous workbook back.
        await otherService.undo();
        expect((await other.sheets.getSheets()).single.name, 'À remplacer');
      });
    });

    group('conversations avec l\'assistant', () {
      SavedAssistantConversation conversation(
        String id, {
        String? title,
        DateTime? lastMessageAt,
        String modelId = 'modele-a',
        String transcript = '[]',
        String modelMemory = '[]',
      }) => SavedAssistantConversation(
        summary: AssistantConversationSummary(
          id: AssistantConversationId(id),
          title: title ?? 'Conversation $id',
          lastMessageAt: lastMessageAt ?? DateTime(2026, 12, 2, 10, 30),
          modelId: modelId,
        ),
        transcript: transcript,
        modelMemory: modelMemory,
      );

      Future<List<String>> listedIds() async => [
        for (final summary
            in await store.assistantConversations.getConversations())
          summary.id.value,
      ];

      test('aucune au départ', () async {
        expect(await store.assistantConversations.getConversations(), isEmpty);
        expect(
          await store.assistantConversations.getConversation(
            const AssistantConversationId('inconnue'),
          ),
          isNull,
        );
      });

      test('une conversation enregistrée se relit entière, date à la '
          'milliseconde', () async {
        final saved = conversation(
          'a',
          title: 'Combien de tâches ?',
          lastMessageAt: DateTime(2026, 12, 2, 10, 30, 15, 123),
          modelId: 'claude-opus-5-5',
          transcript: '[{"user":"Combien de tâches ?"}]',
          modelMemory: '[{"role":"user"}]',
        );
        await store.assistantConversations.saveConversation(saved);

        expect(
          await store.assistantConversations.getConversation(saved.summary.id),
          saved,
        );
        expect(await store.assistantConversations.getConversations(), [
          saved.summary,
        ]);
      });

      test('un contenu long, avec des guillemets, des retours à la ligne et '
          'des émojis, se relit tel quel', () async {
        final transcript = '[{"user":"Il a dit « non »,\\npuis \'oui\' 🙂"}]';
        final modelMemory = List.filled(20000, '{"role":"tool"}').join(',');
        await store.assistantConversations.saveConversation(
          conversation('a', transcript: transcript, modelMemory: modelMemory),
        );

        final read = await store.assistantConversations.getConversation(
          const AssistantConversationId('a'),
        );
        expect(read!.transcript, transcript);
        expect(read.modelMemory, modelMemory);
      });

      test('enregistrer de nouveau une conversation remplace ce qui en était '
          'gardé', () async {
        await store.assistantConversations.saveConversation(
          conversation('a', title: 'Avant', transcript: '["avant"]'),
        );
        final after = conversation(
          'a',
          title: 'Après',
          lastMessageAt: DateTime(2026, 12, 3),
          modelId: 'modele-b',
          transcript: '["après"]',
          modelMemory: '["souvenir"]',
        );
        await store.assistantConversations.saveConversation(after);

        expect(await store.assistantConversations.getConversations(), [
          after.summary,
        ]);
        expect(
          await store.assistantConversations.getConversation(after.summary.id),
          after,
        );
      });

      test('la liste va de la conversation la plus récemment utilisée à la '
          'plus ancienne', () async {
        await store.assistantConversations.saveConversation(
          conversation('milieu', lastMessageAt: DateTime(2026, 12, 2)),
        );
        await store.assistantConversations.saveConversation(
          conversation('ancienne', lastMessageAt: DateTime(2026, 11, 30)),
        );
        await store.assistantConversations.saveConversation(
          conversation(
            'recente',
            lastMessageAt: DateTime(2026, 12, 2, 0, 0, 1),
          ),
        );
        expect(await listedIds(), ['recente', 'milieu', 'ancienne']);

        await store.assistantConversations.saveConversation(
          conversation('ancienne', lastMessageAt: DateTime(2026, 12, 5)),
        );
        expect(await listedIds(), ['ancienne', 'recente', 'milieu']);
      });

      test('watchConversations émet l\'état courant puis les '
          'changements', () async {
        await store.assistantConversations.saveConversation(
          conversation('a', lastMessageAt: DateTime(2026, 12, 1)),
        );

        final ids = store.assistantConversations.watchConversations().map(
          (summaries) => [for (final summary in summaries) summary.id.value],
        );
        final seen = expectLater(ids, emitsThrough(equals(['b', 'a'])));
        await store.assistantConversations.saveConversation(
          conversation('b', lastMessageAt: DateTime(2026, 12, 2)),
        );
        await seen;
      });

      test('supprimer une conversation la retire pour de bon, et elle '
          'seule', () async {
        final kept = conversation('a', lastMessageAt: DateTime(2026, 12, 1));
        await store.assistantConversations.saveConversation(kept);
        await store.assistantConversations.saveConversation(
          conversation('b', lastMessageAt: DateTime(2026, 12, 2)),
        );

        await store.assistantConversations.deleteConversation(
          const AssistantConversationId('b'),
        );

        expect(await listedIds(), ['a']);
        expect(
          await store.assistantConversations.getConversation(
            const AssistantConversationId('b'),
          ),
          isNull,
        );
        expect(
          await store.assistantConversations.getConversation(kept.summary.id),
          kept,
        );
      });

      test('supprimer une conversation inconnue ne change rien', () async {
        await store.assistantConversations.saveConversation(conversation('a'));

        await store.assistantConversations.deleteConversation(
          const AssistantConversationId('inconnue'),
        );

        expect(await listedIds(), ['a']);
      });

      test('watchConversations émet après une suppression', () async {
        await store.assistantConversations.saveConversation(
          conversation('a', lastMessageAt: DateTime(2026, 12, 1)),
        );
        await store.assistantConversations.saveConversation(
          conversation('b', lastMessageAt: DateTime(2026, 12, 2)),
        );

        final ids = store.assistantConversations.watchConversations().map(
          (summaries) => [for (final summary in summaries) summary.id.value],
        );
        final seen = expectLater(ids, emitsThrough(equals(['a'])));
        await store.assistantConversations.deleteConversation(
          const AssistantConversationId('b'),
        );
        await seen;
      });

      test('annuler ne fait pas revenir une conversation supprimée', () async {
        await store.sheets.createSheet(name: 'Feuille');
        await store.assistantConversations.saveConversation(conversation('a'));
        final history = UndoHistory(store);
        final recording = history.recordingStore;

        await history.change('Ajout', () async {
          await recording.sheets.createSheet(name: 'Ajoutée ensuite');
          await recording.assistantConversations.deleteConversation(
            const AssistantConversationId('a'),
          );
        });
        await history.undo();

        expect(await listedIds(), isEmpty);
      });

      test('annuler laisse les conversations telles qu\'elles sont', () async {
        await store.sheets.createSheet(name: 'Feuille');
        await store.assistantConversations.saveConversation(
          conversation('a', title: 'Avant la modification'),
        );
        final history = UndoHistory(store);
        final recording = history.recordingStore;
        final changed = conversation(
          'a',
          title: 'Continuée ensuite',
          lastMessageAt: DateTime(2026, 12, 4),
        );
        final added = conversation('b', lastMessageAt: DateTime(2026, 12, 3));

        await history.change('Ajout', () async {
          await recording.sheets.createSheet(name: 'Ajoutée ensuite');
          await recording.assistantConversations.saveConversation(changed);
          await recording.assistantConversations.saveConversation(added);
        });
        await history.undo();

        expect((await store.sheets.getSheets()).map((sheet) => sheet.name), [
          'Feuille',
        ]);
        expect(await store.assistantConversations.getConversations(), [
          changed.summary,
          added.summary,
        ]);
      });
    });

    group('choix de l\'assistant', () {
      test('aucun au départ', () async {
        expect(await store.assistantChoice.getChoice(), isNull);
      });

      test('un choix enregistré se relit, avec ou sans effort', () async {
        const withEffort = AssistantChoice(
          modelId: 'claude-sonnet-5-5',
          effort: 'veryHigh',
        );
        await store.assistantChoice.saveChoice(withEffort);
        expect(await store.assistantChoice.getChoice(), withEffort);

        const withoutEffort = AssistantChoice(modelId: 'modele-simple');
        await store.assistantChoice.saveChoice(withoutEffort);
        expect(await store.assistantChoice.getChoice(), withoutEffort);
      });

      test('annuler laisse le choix tel qu\'il est', () async {
        await store.assistantChoice.saveChoice(
          const AssistantChoice(modelId: 'avant', effort: 'low'),
        );
        final history = UndoHistory(store);
        final recording = history.recordingStore;
        const after = AssistantChoice(modelId: 'apres', effort: 'high');

        await history.change('Choix', () async {
          await recording.sheets.createSheet(name: 'Feuille');
          await recording.assistantChoice.saveChoice(after);
        });
        await history.undo();

        expect(await store.assistantChoice.getChoice(), after);
      });
    });
  });
}

/// Keeps the rows a stream emitted last.
final class _LastRowsEmitted {
  _LastRowsEmitted(Stream<List<SheetRow>> rows) {
    _subscription = rows.listen((emitted) => _last = emitted);
  }

  late final StreamSubscription<List<SheetRow>> _subscription;
  List<SheetRow>? _last;

  /// Fails when the stream has not emitted [expected] within a few seconds.
  Future<void> waitFor(List<SheetRow> expected, {required String after}) async {
    final matchesExpected = equals(expected);
    for (var attempt = 0; attempt < 500; attempt++) {
      if (matchesExpected.matches(_last, {})) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(_last, matchesExpected, reason: 'Les lignes suivies après $after.');
  }

  Future<void> cancel() => _subscription.cancel();
}
