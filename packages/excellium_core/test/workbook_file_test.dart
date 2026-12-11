import 'dart:convert';
// Only for its gzip, a reader independent of the one the format uses.
import 'dart:io' show gzip;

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

  /// Uses everything the format can write: each type of value, styles,
  /// categories, formula, calc cells, reference between sheets, unit of a
  /// quantity, row height and saved view.
  Future<void> seed() async {
    final team = await service.createSheet(
      name: 'Équipe',
      columnCount: 2,
      rowCount: 2,
    );
    final teamColumns = await store.columns.getColumns(team.id);
    await service.renameColumn(teamColumns[0], 'Nom');
    final people = await store.rows.getRows(team.id);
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

    final tasks = await service.createSheet(
      name: 'Tâches',
      columnCount: 12,
      rowCount: 3,
    );
    const types = [
      ColumnType.text,
      ColumnType.number,
      ColumnType.percent,
      ColumnType.date,
      ColumnType.duration,
      ColumnType.singleCategory,
      ColumnType.multiCategory,
      ColumnType.boolean,
      ColumnType.reference,
      ColumnType.formula,
      ColumnType.quantity,
      ColumnType.event,
    ];
    const names = [
      'Tâche',
      'Budget',
      'Avancement',
      'Échéance',
      'Durée',
      'Statut',
      'Étiquettes',
      'Validé',
      'Responsable',
      'Double',
      'Distance',
      'Atelier',
    ];
    for (final (index, type) in types.indexed) {
      var column = (await store.columns.getColumns(tasks.id))[index];
      await service.renameColumn(column, names[index]);
      column = (await store.columns.getColumns(tasks.id))[index];
      await service.changeColumnType(column, type);
    }
    Future<List<ColumnDef>> columns() => store.columns.getColumns(tasks.id);
    await service.configureReference(
      (await columns())[8],
      ReferenceConfig(
        targetSheetId: team.id,
        cardinality: Cardinality.many,
        searchColumnIds: [teamColumns[0].id],
      ),
    );
    await service.reorderCategories((await columns())[5], [
      'À faire',
      'Terminé',
    ]);
    await service.reorderCategories((await columns())[6], ['Design', 'Urgent']);
    await service.setPillColor((await columns())[5], 'À faire', 0xFFFFD4CF);
    await service.setPillColor(
      (await columns())[8],
      people[1].id.value,
      0xFFC9EACF,
    );
    await service.setFormula((await columns())[9], '[Budget] × 2');
    await service.setQuantityUnit(
      (await columns())[10],
      QuantityUnit.kilometer,
    );
    await service.setCalcCell((await columns())[1], 0, '=SOMME([Budget])');
    await service.setCalcCell((await columns())[1], 3, 'Total');
    await service.setGroupCalc((await columns())[1], '=MOYENNE([Budget])');
    await service.resizeColumn((await columns())[0], 155.33203125);
    await service.styleColumn(
      (await columns())[1],
      const CellStyle(
        bold: true,
        align: TextAlignment.right,
        numberFormat: NumberDisplay.currency,
        decimals: 2,
        textColor: 0xFF1C2026,
      ),
    );

    var cols = await columns();
    await store.columns.updateColumn(
      cols[5].copyWith(
        categories: const [Category.identifiedByItsName('À faire')],
      ),
    );
    await store.columns.updateColumn(
      cols[6].copyWith(
        categories: const [
          Category(id: 'design', name: 'Design'),
          Category(id: 'urgent', name: 'Urgent'),
        ],
      ),
    );
    cols = await columns();
    final rows = await store.rows.getRows(tasks.id);
    final values = <CellValue>[
      const TextValue('Maquette « v2 »\nà revoir'),
      const NumberValue(1200.5),
      const NumberValue(60),
      DateValue(2026, 12, 4),
      const DurationValue(Duration(hours: 6, minutes: 30)),
      CategoryValue.single('À faire'),
      CategoryValue(['design', 'urgent']),
      const BoolValue(true),
      ReferenceValue([people[1].id, people[0].id]),
    ];
    for (final (index, value) in values.indexed) {
      await store.rows.setCell(rows[0].id, cols[index].id, value);
    }
    await store.rows.setCell(rows[2].id, cols[1].id, const NumberValue(-3));
    await store.rows.setCell(rows[0].id, cols[10].id, const NumberValue(3.5));
    await store.rows.setCell(
      rows[0].id,
      cols[11].id,
      EventValue.timed(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 11, 30)),
    );
    await store.rows.setCell(
      rows[1].id,
      cols[11].id,
      EventValue.allDay(DateValue(2026, 12, 7), DateValue(2026, 12, 9)),
    );
    await service.styleCell(
      rows[0],
      cols[0],
      const CellStyle(
        italic: true,
        font: CellFont.serif,
        fontSize: 14,
        fillColor: 0xFFFFF4C2,
        border: CellBorder.box,
        wrap: true,
      ),
    );
    await service.resizeRow(rows[0], 31.5);

    await service.saveView(
      tasks.id,
      ViewSpec(
        layout: ViewLayout.kanban(cols[5].id),
        query: RowQuery(
          sort: SortSpec(cols[1].id, ascending: false),
          filters: {
            cols[0].id: const TextContains('maq'),
            cols[1].id: const NumberRange(min: 100),
            cols[3].id: DateRange(from: DateValue(2026, 1, 1)),
            cols[4].id: const DurationRange(max: Duration(hours: 8)),
            cols[5].id: CategoryAnyOf(['À faire']),
            cols[7].id: const BoolIs(true),
            cols[8].id: ReferenceAnyOf([people[1].id]),
            cols[10].id: const NumberRange(max: 5),
            cols[11].id: DateRange(to: DateValue(2026, 12, 31)),
          },
        ),
        hiddenColumnIds: [cols[2].id],
        groupBy: cols[5].id,
      ),
      name: 'Suivi',
    );
    await service.saveView(
      tasks.id,
      ViewSpec(layout: ViewLayout.calendar(cols[3].id)),
      name: 'Agenda',
    );
    final suivi = (await store.views.getViews(tasks.id)).first;
    await service.setDefaultView(tasks.id, suivi.id);
  }

  /// Replaces each identifier with its rank of appearance: two workbooks with
  /// the same content give the same text, even if their identifiers differ.
  String shape(String file) {
    final seen = <String, String>{};
    return file.replaceAllMapped(
      RegExp(r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'),
      (match) => seen.putIfAbsent(match[0]!, () => '#${seen.length}'),
    );
  }

  group('format', () {
    test('un classeur relu est identique à celui écrit', () async {
      await seed();
      final content = await service.exportWorkbook();

      final read = decodeWorkbookFile(encodeWorkbookFile(content));

      expect(read, content);
      expect(read.sheets.map((s) => s.sheet.name), ['Équipe', 'Tâches']);
      expect(read.sheets[1].views.map((view) => view.name), [
        'Suivi',
        'Agenda',
      ]);
      expect(read.sheets[1].views.map((view) => view.isDefault), [true, false]);
    });

    test('le fichier d\'un petit classeur', () async {
      // Pins the format: a file written today must remain readable.
      const sheetId = SheetId('s1');
      final content = WorkbookContent([
        SheetContent(
          sheet: const Sheet(id: sheetId, name: 'Dépenses', position: 0),
          columns: const [
            ColumnDef(
              id: ColumnId('c1'),
              sheetId: sheetId,
              position: 0,
              name: 'Montant',
              type: ColumnType.number,
              width: 150,
              style: CellStyle(bold: true),
              calcCells: {0: '=SOMME([Montant])'},
            ),
          ],
          rows: [
            SheetRow(
              id: const RowId('r1'),
              sheetId: sheetId,
              position: 0,
              height: 40,
              cells: const {ColumnId('c1'): NumberValue(12.5)},
              styles: const {ColumnId('c1'): CellStyle(italic: true)},
            ),
            SheetRow(id: const RowId('r2'), sheetId: sheetId, position: 1),
          ],
        ),
      ]);

      expect(jsonDecode(encodeWorkbookJson(content)), {
        'format': 'excellium',
        'version': 2,
        'sheets': [
          {
            'id': 's1',
            'name': 'Dépenses',
            'columns': [
              {
                'id': 'c1',
                'name': 'Montant',
                'type': 'number',
                'width': 150.0,
                'style': {'bold': true},
                'calcCells': {'0': '=SOMME([Montant])'},
              },
            ],
            'rows': [
              {
                'id': 'r1',
                'height': 40.0,
                'cells': {
                  'c1': {'type': 'number', 'value': 12.5},
                },
                'styles': {
                  'c1': {'italic': true},
                },
              },
              {'id': 'r2'},
            ],
          },
        ],
      });
      expect(decodeWorkbookJson(encodeWorkbookJson(content)), content);
    });

    test('cellules, styles et filtres sont écrits dans l\'ordre des '
        'colonnes', () {
      // Whatever the order in which the storage returns them, the same workbook
      // must always give the same file.
      const sheetId = SheetId('s1');
      const a = ColumnId('zz-première');
      const b = ColumnId('aa-seconde');
      WorkbookContent content({required bool reversed}) {
        Map<ColumnId, V> inOrder<V>(V first, V second) =>
            reversed ? {b: second, a: first} : {a: first, b: second};
        return WorkbookContent([
          SheetContent(
            sheet: const Sheet(id: sheetId, name: 'A', position: 0),
            columns: const [
              ColumnDef(id: a, sheetId: sheetId, position: 0),
              ColumnDef(id: b, sheetId: sheetId, position: 1),
            ],
            rows: [
              SheetRow(
                id: const RowId('r1'),
                sheetId: sheetId,
                position: 0,
                cells: inOrder<CellValue>(
                  const TextValue('un'),
                  const TextValue('deux'),
                ),
                styles: inOrder(
                  const CellStyle(bold: true),
                  const CellStyle(italic: true),
                ),
              ),
            ],
            views: [
              SavedView(
                id: const ViewId('v1'),
                sheetId: sheetId,
                name: 'Vue',
                position: 0,
                spec: ViewSpec(
                  query: RowQuery(
                    filters: inOrder<FilterSpec>(
                      const TextContains('u'),
                      const TextContains('d'),
                    ),
                  ),
                  hiddenColumnIds: reversed ? const [b, a] : const [a, b],
                ),
              ),
            ],
          ),
        ]);
      }

      final file = encodeWorkbookJson(content(reversed: true));

      expect(file, encodeWorkbookJson(content(reversed: false)));
      expect(file.indexOf('"un"'), lessThan(file.indexOf('"deux"')));
    });

    test('l\'unité d\'une colonne Quantité, par son nom', () {
      const sheetId = SheetId('s1');
      final content = WorkbookContent([
        SheetContent(
          sheet: const Sheet(id: sheetId, name: 'Trajets', position: 0),
          columns: const [
            ColumnDef(
              id: ColumnId('c1'),
              sheetId: sheetId,
              position: 0,
              name: 'Distance',
              type: ColumnType.quantity,
              quantityUnit: QuantityUnit.kilometer,
            ),
          ],
          rows: [
            SheetRow(
              id: const RowId('r1'),
              sheetId: sheetId,
              position: 0,
              cells: const {ColumnId('c1'): NumberValue(3.5)},
            ),
          ],
        ),
      ]);

      final file = jsonDecode(encodeWorkbookJson(content)) as Map;
      final sheet = (file['sheets'] as List).single as Map;
      final column = (sheet['columns'] as List).single as Map;

      expect(column['type'], 'quantity');
      expect(column['unit'], 'kilometer');
      expect(decodeWorkbookJson(encodeWorkbookJson(content)), content);
    });

    test('les couleurs des puces, par catégorie ou par ligne référencée', () {
      const sheetId = SheetId('s1');
      final content = WorkbookContent([
        SheetContent(
          sheet: const Sheet(id: sheetId, name: 'Tâches', position: 0),
          columns: const [
            ColumnDef(
              id: ColumnId('c1'),
              sheetId: sheetId,
              position: 0,
              name: 'Statut',
              type: ColumnType.singleCategory,
              categories: [
                Category.identifiedByItsName('À faire'),
                Category.identifiedByItsName('Terminé'),
              ],
              pillColors: {'À faire': 0xFFFFD4CF},
            ),
            ColumnDef(
              id: ColumnId('c2'),
              sheetId: sheetId,
              position: 1,
              name: 'Suite',
              type: ColumnType.reference,
              reference: ReferenceConfig(targetSheetId: sheetId),
              pillColors: {'r1': 0xFFC9EACF},
            ),
          ],
          rows: [
            SheetRow(id: const RowId('r1'), sheetId: sheetId, position: 0),
          ],
        ),
      ]);

      final file = jsonDecode(encodeWorkbookJson(content)) as Map;
      final sheet = (file['sheets'] as List).single as Map;
      final columns = sheet['columns'] as List;

      expect((columns[0] as Map)['pillColors'], {'À faire': 0xFFFFD4CF});
      expect((columns[1] as Map)['pillColors'], {'r1': 0xFFC9EACF});
      expect(decodeWorkbookJson(encodeWorkbookJson(content)), content);
    });

    test('les catégories, avec leur identifiant ; une cellule ne porte pas '
        'celles que sa colonne n\'a plus', () {
      const sheetId = SheetId('s1');
      const status = ColumnId('c1');
      final content = WorkbookContent([
        SheetContent(
          sheet: const Sheet(id: sheetId, name: 'Tâches', position: 0),
          columns: const [
            ColumnDef(
              id: status,
              sheetId: sheetId,
              position: 0,
              name: 'Statut',
              type: ColumnType.multiCategory,
              categories: [Category(id: 'a1', name: 'À faire')],
            ),
          ],
          rows: [
            SheetRow(
              id: const RowId('r1'),
              sheetId: sheetId,
              position: 0,
              cells: {
                status: CategoryValue(['supprimée', 'a1']),
              },
            ),
            SheetRow(
              id: const RowId('r2'),
              sheetId: sheetId,
              position: 1,
              cells: {status: CategoryValue.single('supprimée')},
            ),
          ],
        ),
      ]);

      final file = jsonDecode(encodeWorkbookJson(content)) as Map;
      final sheet = (file['sheets'] as List).single as Map;

      expect(((sheet['columns'] as List).single as Map)['categories'], [
        {'id': 'a1', 'name': 'À faire'},
      ]);
      expect(sheet['rows'], [
        {
          'id': 'r1',
          'cells': {
            'c1': {
              'type': 'category',
              'value': ['a1'],
            },
          },
        },
        {'id': 'r2'},
      ]);
    });

    test('l\'affichage d\'une vue, par son nom', () {
      const sheetId = SheetId('s1');
      const due = ColumnId('c1');
      final content = WorkbookContent([
        SheetContent(
          sheet: const Sheet(id: sheetId, name: 'Agenda', position: 0),
          columns: const [
            ColumnDef(
              id: due,
              sheetId: sheetId,
              position: 0,
              type: ColumnType.event,
            ),
          ],
          rows: const [],
          views: [
            for (final (index, layout) in const [
              ViewLayout.calendar(due),
              ViewLayout.timeline(due),
            ].indexed)
              SavedView(
                id: ViewId('v$index'),
                sheetId: sheetId,
                name: 'Vue $index',
                position: index,
                spec: ViewSpec(layout: layout),
              ),
          ],
        ),
      ]);

      final file = encodeWorkbookJson(content);

      expect(file, contains('"timeline"'));
      expect(
        decodeWorkbookJson(file).sheets.single.views
            .map((view) => view.spec.layout),
        const [ViewLayout.calendar(due), ViewLayout.timeline(due)],
      );
    });

    test('seule la vue par défaut est marquée', () async {
      await seed();

      final file = jsonDecode(
        encodeWorkbookJson(await service.exportWorkbook()),
      ) as Map<String, Object?>;

      final views = ((file['sheets'] as List)[1] as Map)['views'] as List;
      expect(
        [for (final view in views) (view as Map)['default']],
        [true, null],
      );
    });

    test('une marque en tête de fichier est ignorée', () async {
      await seed();
      final content = await service.exportWorkbook();

      expect(
        decodeWorkbookJson('\uFEFF${encodeWorkbookJson(content)}'),
        content,
      );
    });

    test('un nombre que JSON ne sait pas écrire est laissé de côté', () {
      const sheetId = SheetId('s1');
      final file = encodeWorkbookJson(
        WorkbookContent([
          SheetContent(
            sheet: const Sheet(id: sheetId, name: 'A', position: 0),
            columns: const [
              ColumnDef(
                id: ColumnId('c1'),
                sheetId: sheetId,
                position: 0,
                type: ColumnType.number,
              ),
            ],
            rows: [
              SheetRow(
                id: const RowId('r1'),
                sheetId: sheetId,
                position: 0,
                cells: const {ColumnId('c1'): NumberValue(double.infinity)},
              ),
            ],
          ),
        ]),
      );

      expect(decodeWorkbookJson(file).sheets.single.rows.single.cells, isEmpty);
    });
  });

  group('compression', () {
    test('le fichier est le JSON compressé en gzip', () async {
      await seed();
      final content = await service.exportWorkbook();
      final json = encodeWorkbookJson(content);

      final file = encodeWorkbookFile(content);

      expect(file.take(2), [0x1f, 0x8b]);
      expect(utf8.decode(gzip.decode(file)), json);
      expect(file.length, lessThan(utf8.encode(json).length ~/ 2));
    });

    test('un fichier non compressé des premières versions se lit', () async {
      await seed();
      final content = await service.exportWorkbook();
      final json = encodeWorkbookJson(content);

      expect(decodeWorkbookFile(utf8.encode(json)), content);
      expect(decodeWorkbookFile(utf8.encode('﻿$json')), content);
    });
  });

  group('fichier refusé', () {
    Matcher refused(WorkbookFileProblem problem) => throwsA(
      isA<WorkbookFileException>().having((e) => e.problem, 'problem', problem),
    );

    String file(Map<String, Object?> content) => jsonEncode(content);

    const validSheet = {
      'id': 's1',
      'name': 'A',
      'columns': [
        {'id': 'c1', 'type': 'text'},
      ],
      'rows': <Object?>[],
    };

    test('ce qui n\'est pas un classeur Excellium', () {
      const problem = WorkbookFileProblem.notAWorkbook;
      expect(() => decodeWorkbookJson('Nom;Budget\nA;12'), refused(problem));
      expect(() => decodeWorkbookJson(''), refused(problem));
      expect(() => decodeWorkbookJson('[1, 2]'), refused(problem));
      expect(
        () => decodeWorkbookJson(file({'sheets': <Object?>[]})),
        refused(problem),
      );
      expect(
        () => decodeWorkbookJson(file({'format': 'autre', 'version': 1})),
        refused(problem),
      );
    });

    test('un fichier qui n\'est pas un classeur, compressé ou non', () {
      const problem = WorkbookFileProblem.notAWorkbook;
      expect(() => decodeWorkbookFile(const []), refused(problem));
      // Only the first byte of the gzip magic number.
      expect(() => decodeWorkbookFile(const [0x1f]), refused(problem));
      // Start of a PNG image: not text.
      expect(
        () => decodeWorkbookFile(const [0x89, 0x50, 0x4E, 0x47, 0xFF, 0xFE]),
        refused(problem),
      );
      expect(
        () => decodeWorkbookFile(gzip.encode(utf8.encode('Nom;Budget\nA;12'))),
        refused(problem),
      );
    });

    test('des données compressées coupées ou abîmées', () {
      const problem = WorkbookFileProblem.damaged;
      final compressed = gzip.encode(
        utf8.encode(
          file({
            'format': 'excellium',
            'version': 1,
            'sheets': [validSheet],
          }),
        ),
      );
      List<int> withByteFlipped(int index) => [
        for (final (position, byte) in compressed.indexed)
          position == index ? byte ^ 0xff : byte,
      ];

      expect(decodeWorkbookFile(compressed).sheets, hasLength(1));
      expect(() => decodeWorkbookFile(const [0x1f, 0x8b]), refused(problem));
      expect(
        () => decodeWorkbookFile(compressed.sublist(0, compressed.length ~/ 2)),
        refused(problem),
      );
      // The CRC-32 of the content, in the last 8 bytes, no longer matches.
      expect(
        () => decodeWorkbookFile(withByteFlipped(compressed.length - 6)),
        refused(problem),
      );
      expect(
        () => decodeWorkbookFile(withByteFlipped(compressed.length ~/ 2)),
        refused(problem),
      );
    });

    test('un fichier d\'une version plus récente', () {
      expect(
        () => decodeWorkbookJson(
          file({
            'format': 'excellium',
            'version': workbookFileVersion + 1,
            'sheets': [validSheet],
          }),
        ),
        refused(WorkbookFileProblem.newerVersion),
      );
    });

    test('un classeur sans feuille utilisable', () {
      const problem = WorkbookFileProblem.damaged;
      Map<String, Object?> book(Object? sheets) => {
        'format': 'excellium',
        'version': 1,
        'sheets': sheets,
      };
      expect(() => decodeWorkbookJson(file(book(null))), refused(problem));
      expect(
        () => decodeWorkbookJson(file(book(<Object?>[]))),
        refused(problem),
      );
      // A sheet without columns cannot be displayed.
      expect(
        () => decodeWorkbookJson(
          file(
            book([
              {'id': 's1', 'name': 'A', 'columns': <Object?>[]},
            ]),
          ),
        ),
        refused(problem),
      );
      expect(
        () => decodeWorkbookJson(
          file({
            'format': 'excellium',
            'sheets': [validSheet],
          }),
        ),
        refused(problem),
      );
    });
  });

  group('lecture tolérante', () {
    WorkbookContent read(Map<String, Object?> sheet) => decodeWorkbookJson(
      jsonEncode({
        'format': 'excellium',
        'version': 1,
        'ajouté plus tard': true,
        'sheets': [sheet],
      }),
    );

    test('un détail illisible ne fait pas échouer la lecture', () {
      final content = read({
        'id': 's1',
        'name': 'A',
        'inconnu': 12,
        'columns': [
          {'id': 'c1', 'type': 'un type futur', 'width': 'large'},
          {
            'id': 'c2',
            'type': 'number',
            'style': {'bold': 'oui', 'align': 'en biais', 'fontSize': 12},
          },
          'pas une colonne',
        ],
        'rows': [
          {
            'id': 'r1',
            'cells': {
              'c1': {'type': 'text', 'value': 'gardée'},
              'c2': {'type': 'number', 'value': 'douze'},
            },
          },
          {'sans identifiant': true},
        ],
        'views': [
          {'id': 'v1', 'name': 'Vue', 'spec': 'illisible'},
        ],
      });

      final sheet = content.sheets.single;
      expect(sheet.columns, hasLength(2));
      expect(sheet.columns[0].type, ColumnType.text);
      expect(sheet.columns[0].width, ColumnDef.defaultWidth);
      expect(sheet.columns[1].style, const CellStyle(fontSize: 12));
      expect(sheet.rows, hasLength(1));
      expect(sheet.rows.single.cells, {
        const ColumnId('c1'): const TextValue('gardée'),
      });
      expect(sheet.views.single.spec, ViewSpec.full);
    });

    test('une couleur de puce illisible est laissée de côté, pas les '
        'autres', () {
      final content = read({
        'id': 's1',
        'name': 'A',
        'columns': [
          {
            'id': 'c1',
            'type': 'singleCategory',
            'options': ['Rouge', 'Vert'],
            'pillColors': {'Rouge': 'rouge', 'Vert': 0xFFC9EACF},
          },
          {'id': 'c2', 'type': 'singleCategory', 'pillColors': 'illisible'},
        ],
      });

      final columns = content.sheets.single.columns;
      expect(columns[0].pillColors, {'Vert': 0xFFC9EACF});
      expect(columns[1].pillColors, isEmpty);
    });

    test('en version 1, chaque catégorie a son nom pour identifiant : les '
        'cellules et les filtres qui la citent la retrouvent', () {
      final content = read({
        'id': 's1',
        'name': 'A',
        'columns': [
          {
            'id': 'c1',
            'type': 'singleCategory',
            'options': ['À faire', 'Terminé'],
          },
        ],
        'rows': [
          {
            'id': 'r1',
            'cells': {
              'c1': {
                'type': 'category',
                'value': ['Terminé'],
              },
            },
          },
        ],
        'views': [
          {
            'id': 'v1',
            'name': 'Terminées',
            'spec': {
              'filters': {
                'c1': {
                  'type': 'category',
                  'values': ['Terminé'],
                },
              },
            },
          },
        ],
      });

      final sheet = content.sheets.single;
      final column = sheet.columns.single;
      expect(column.categories, const [
        Category.identifiedByItsName('À faire'),
        Category.identifiedByItsName('Terminé'),
      ]);
      expect(column.categoryNamesOf(sheet.rows.single[column.id]), ['Terminé']);
      expect(sheet.views.single.spec.query.filters, {
        column.id: CategoryAnyOf(const ['Terminé']),
      });
    });

    test('une unité inconnue est laissée de côté, pas ses nombres', () {
      final content = read({
        'id': 's1',
        'name': 'A',
        'columns': [
          {'id': 'c1', 'type': 'quantity', 'unit': 'lightYear'},
        ],
        'rows': [
          {
            'id': 'r1',
            'cells': {
              'c1': {'type': 'number', 'value': 4.2},
            },
          },
        ],
      });

      final sheet = content.sheets.single;
      expect(sheet.columns.single.type, ColumnType.quantity);
      expect(sheet.columns.single.quantityUnit, isNull);
      expect(sheet.rows.single.cells, {
        const ColumnId('c1'): const NumberValue(4.2),
      });
    });

    test('les rangs suivent l\'ordre du fichier', () {
      final content = read({
        'id': 's1',
        'name': 'A',
        'columns': [
          {'id': 'c1', 'type': 'text'},
          {'pas d\'identifiant': true},
          {'id': 'c3', 'type': 'text'},
        ],
        'rows': [
          {'id': 'r1'},
          {'id': 'r2'},
        ],
      });

      final sheet = content.sheets.single;
      expect(sheet.columns.map((c) => c.position), [0, 1]);
      expect(sheet.columns.map((c) => c.letter), ['A', 'B']);
      expect(sheet.rows.map((r) => r.position), [0, 1]);
    });
  });

  group('remplacer le classeur', () {
    Future<(InMemoryStore, WorkbookService)> reopen() async {
      final file = encodeWorkbookFile(await service.exportWorkbook());
      final other = InMemoryStore();
      addTearDown(other.close);
      final otherService = WorkbookService(other);
      await otherService.createSheet(name: 'À remplacer');
      await otherService.replaceWorkbook(decodeWorkbookFile(file));
      return (other, otherService);
    }

    test('le classeur ouvert a le même contenu', () async {
      await seed();
      final original = encodeWorkbookJson(await service.exportWorkbook());

      final (_, otherService) = await reopen();
      final reopened = encodeWorkbookJson(await otherService.exportWorkbook());

      expect(shape(reopened), shape(original));
      expect(reopened, isNot(original));
    });

    test('ce que le classeur contenait est remplacé', () async {
      await seed();

      final (other, _) = await reopen();

      expect((await other.sheets.getSheets()).map((s) => s.name), [
        'Équipe',
        'Tâches',
      ]);
    });

    test('les références suivent les nouvelles lignes', () async {
      await seed();

      final (other, _) = await reopen();

      final sheets = await other.sheets.getSheets();
      final teamColumns = await other.columns.getColumns(sheets[0].id);
      final people = await other.rows.getRows(sheets[0].id);
      final columns = await other.columns.getColumns(sheets[1].id);
      final rows = await other.rows.getRows(sheets[1].id);
      final reference = columns[8].reference!;
      expect(reference.targetSheetId, sheets[0].id);
      expect(reference.cardinality, Cardinality.many);
      expect(reference.searchColumnIds, [teamColumns[0].id]);
      // Hugo then Camille, as in the original workbook.
      expect(
        rows[0][columns[8].id],
        ReferenceValue([people[1].id, people[0].id]),
      );
    });

    test('les couleurs des références suivent les nouvelles lignes ; celle '
        'd\'une ligne absente du fichier est laissée de côté', () async {
      await seed();
      await service.setPillColor(
        (await store.columns.getColumns(
          (await store.sheets.getSheets())[1].id,
        ))[8],
        'ligne disparue',
        0xFFFFD4CF,
      );

      final (other, _) = await reopen();

      final sheets = await other.sheets.getSheets();
      final people = await other.rows.getRows(sheets[0].id);
      final columns = await other.columns.getColumns(sheets[1].id);
      expect(columns[8].pillColors, {people[1].id.value: 0xFFC9EACF});
      expect(columns[5].pillColors, {'À faire': 0xFFFFD4CF});
    });

    test('les vues suivent les nouvelles colonnes', () async {
      await seed();

      final (other, _) = await reopen();

      final sheets = await other.sheets.getSheets();
      final people = await other.rows.getRows(sheets[0].id);
      final columns = await other.columns.getColumns(sheets[1].id);
      final views = await other.views.getViews(sheets[1].id);
      expect(views.map((view) => view.name), ['Suivi', 'Agenda']);
      expect(views.map((view) => view.isDefault), [true, false]);
      final view = views.first;
      expect(view.spec.layout, ViewLayout.kanban(columns[5].id));
      expect(view.spec.query.sort, SortSpec(columns[1].id, ascending: false));
      expect(view.spec.hiddenColumnIds, {columns[2].id});
      expect(view.spec.groupBy, columns[5].id);
      expect(view.spec.query.filters.keys, {
        columns[0].id,
        columns[1].id,
        columns[3].id,
        columns[4].id,
        columns[5].id,
        columns[7].id,
        columns[8].id,
        columns[10].id,
        columns[11].id,
      });
      expect(
        view.spec.query.filters[columns[8].id],
        ReferenceAnyOf([people[1].id]),
      );
      expect(columns[10].quantityUnit, QuantityUnit.kilometer);
    });

    test('d\'un fichier qui marque plusieurs vues par défaut, seule la '
        'première l\'est', () async {
      await seed();
      final content = await service.exportWorkbook();
      final tasks = content.sheets[1];
      final file = encodeWorkbookFile(
        WorkbookContent([
          content.sheets[0],
          SheetContent(
            sheet: tasks.sheet,
            columns: tasks.columns,
            rows: tasks.rows,
            views: [
              for (final view in tasks.views) view.copyWith(isDefault: true),
            ],
          ),
        ]),
      );
      final other = InMemoryStore();
      addTearDown(other.close);

      await WorkbookService(other).replaceWorkbook(decodeWorkbookFile(file));

      final sheets = await other.sheets.getSheets();
      final views = await other.views.getViews(sheets[1].id);
      expect(views.map((view) => view.isDefault), [true, false]);
    });

    test('s\'annule d\'un coup', () async {
      await seed();
      final file = encodeWorkbookFile(await service.exportWorkbook());
      final other = InMemoryStore();
      addTearDown(other.close);
      final otherService = WorkbookService(other);
      await otherService.createSheet(name: 'Mes notes');
      final before = await otherService.exportWorkbook();

      await otherService.replaceWorkbook(decodeWorkbookFile(file));
      expect(await otherService.undo(), isTrue);

      expect(await otherService.exportWorkbook(), before);
      expect(await otherService.redo(), isTrue);
      expect((await other.sheets.getSheets()).map((s) => s.name), [
        'Équipe',
        'Tâches',
      ]);
    });

    test('ce qui est incohérent dans le fichier n\'est pas repris', () async {
      const s1 = SheetId('s1');
      await service.createSheet();
      await service.replaceWorkbook(
        WorkbookContent([
          SheetContent(
            sheet: const Sheet(id: s1, name: '  ', position: 0),
            columns: const [
              ColumnDef(
                id: ColumnId('nombre'),
                sheetId: s1,
                position: 0,
                type: ColumnType.number,
                width: 9000,
              ),
              ColumnDef(
                id: ColumnId('lien'),
                sheetId: s1,
                position: 1,
                type: ColumnType.reference,
                reference: ReferenceConfig(
                  targetSheetId: SheetId('absente'),
                  searchColumnIds: [ColumnId('absente')],
                ),
              ),
              ColumnDef(
                id: ColumnId('unique'),
                sheetId: s1,
                position: 2,
                type: ColumnType.singleCategory,
              ),
            ],
            rows: [
              SheetRow(
                id: const RowId('r1'),
                sheetId: s1,
                position: 0,
                height: 2,
                cells: {
                  // A text in a Number column.
                  const ColumnId('nombre'): const TextValue('douze'),
                  // A row that does not exist.
                  const ColumnId('lien'): ReferenceValue([const RowId('x')]),
                  // Two categories in a single-category column.
                  const ColumnId('unique'): CategoryValue(['A', 'B']),
                  // A column that does not exist.
                  const ColumnId('absente'): const TextValue('perdu'),
                },
              ),
            ],
            views: [
              SavedView(
                id: const ViewId('v1'),
                sheetId: s1,
                name: 'Vue',
                position: 0,
                spec: ViewSpec(
                  query: RowQuery(
                    sort: const SortSpec(ColumnId('absente')),
                    filters: {
                      const ColumnId('absente'): const TextContains('x'),
                    },
                  ),
                  hiddenColumnIds: const [ColumnId('absente')],
                  groupBy: const ColumnId('absente'),
                ),
              ),
            ],
          ),
        ]),
      );

      final sheet = (await store.sheets.getSheets()).single;
      expect(sheet.name, 'Feuille 1');
      final columns = await store.columns.getColumns(sheet.id);
      expect(columns[0].width, ColumnDef.maxWidth);
      expect(columns[1].reference, const ReferenceConfig());
      final row = (await store.rows.getRows(sheet.id)).single;
      expect(row.cells, isEmpty);
      expect(row.height, SheetRow.minHeight);
      expect((await store.views.getViews(sheet.id)).single.spec, ViewSpec.full);
      // A value that is not carried over brings no category either.
      expect(columns[2].categoryNames, isEmpty);
    });

    test('les catégories que seules des cellules citent deviennent des '
        'catégories de leur colonne, après celles qu\'elle avait', () async {
      const s1 = SheetId('s1');
      await service.createSheet();
      await service.replaceWorkbook(
        WorkbookContent([
          SheetContent(
            sheet: const Sheet(id: s1, name: 'Tâches', position: 0),
            columns: const [
              ColumnDef(
                id: ColumnId('statut'),
                sheetId: s1,
                position: 0,
                type: ColumnType.singleCategory,
                categories: [Category.identifiedByItsName('Terminé')],
              ),
              ColumnDef(
                id: ColumnId('tags'),
                sheetId: s1,
                position: 1,
                type: ColumnType.multiCategory,
              ),
            ],
            rows: [
              SheetRow(
                id: const RowId('r1'),
                sheetId: s1,
                position: 0,
                cells: {
                  const ColumnId('statut'): CategoryValue.single('Bloqué'),
                  const ColumnId('tags'): CategoryValue(['Design', 'Urgent']),
                },
              ),
              SheetRow(
                id: const RowId('r2'),
                sheetId: s1,
                position: 1,
                cells: {
                  const ColumnId('statut'): CategoryValue.single('Terminé'),
                  const ColumnId('tags'): CategoryValue(['Urgent', 'Client']),
                },
              ),
            ],
            views: const [],
          ),
        ]),
      );

      final sheet = (await store.sheets.getSheets()).single;
      final columns = await store.columns.getColumns(sheet.id);
      expect(columns[0].categoryNames, ['Terminé', 'Bloqué']);
      expect(columns[1].categoryNames, ['Design', 'Urgent', 'Client']);
    });

    test('un classeur sans feuille est refusé, rien ne change', () async {
      await service.createSheet(name: 'Gardée');

      expect(
        () => service.replaceWorkbook(WorkbookContent(const [])),
        throwsArgumentError,
      );

      expect((await store.sheets.getSheets()).single.name, 'Gardée');
      expect(service.history.canUndo, isTrue);
      await service.undo();
      expect(await store.sheets.getSheets(), isEmpty);
    });
  });
}
