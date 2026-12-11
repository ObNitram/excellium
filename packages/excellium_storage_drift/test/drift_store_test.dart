import 'dart:async';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_storage_drift/excellium_storage_drift.dart';
import 'package:excellium_store_contract/excellium_store_contract.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  runStoreContractTests(
    'Drift (SQLite en mémoire)',
    () => DriftStore(NativeDatabase.memory()),
  );

  group('contraintes enregistrées par une version précédente', () {
    late Database raw;
    late DriftStore store;
    late Sheet sheet;

    setUp(() async {
      raw = sqlite3.openInMemory();
      store = DriftStore(NativeDatabase.opened(raw));
      sheet = await store.sheets.createSheet(name: 'Tâches');
      await store.columns.addColumn(sheet.id, name: 'Prix');
    });

    tearDown(() => store.close());

    Future<ColumnConstraints> storedAs(String json) async {
      raw.execute('UPDATE columns SET constraints = ?', [json]);
      return (await store.columns.getColumns(sheet.id)).single.constraints;
    }

    test('le minimum et le maximum sont laissés de côté, pas les autres '
        'contraintes', () async {
      expect(
        await storedAs(
          '{"notEmpty":"warning",'
          '"minimum":{"value":"{\\"t\\":\\"number\\",\\"v\\":0}",'
          '"severity":"error"},'
          '"maximum":{"formula":"Budget","severity":"error"},'
          '"conditions":[{"formula":"Prix > 0","severity":"error"}]}',
        ),
        const ColumnConstraints(
          notEmpty: ConstraintSeverity.warning,
          conditions: [
            ConstraintCondition('Prix > 0', ConstraintSeverity.error),
          ],
        ),
      );
    });

    test('une condition illisible est laissée de côté', () async {
      expect(
        await storedAs(
          '{"conditions":[{"formula":"Prix > 0"},'
          '{"severity":"error"},'
          '{"formula":"Prix < 10","severity":"warning","message":"m"}]}',
        ),
        const ColumnConstraints(
          conditions: [
            ConstraintCondition(
              'Prix < 10',
              ConstraintSeverity.warning,
              message: 'm',
            ),
          ],
        ),
      );
      expect(await storedAs('pas du JSON'), ColumnConstraints.none);
    });
  });

  test('une couleur de puce illisible est laissée de côté, pas les '
      'autres', () async {
    final raw = sqlite3.openInMemory();
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);
    final sheet = await store.sheets.createSheet(name: 'Tâches');
    await store.columns.addColumn(sheet.id, name: 'Statut');

    Future<Map<String, int>> storedAs(String json) async {
      raw.execute('UPDATE columns SET pill_colors = ?', [json]);
      return (await store.columns.getColumns(sheet.id)).single.pillColors;
    }

    expect(await storedAs('{"Rouge":"rouge","Vert":4291422927}'), {
      'Vert': 0xFFC9EACF,
    });
    expect(await storedAs('["Vert"]'), isEmpty);
    expect(await storedAs('pas du JSON'), isEmpty);
  });

  test('une valeur ou un style illisible est laissé de côté, pas le reste '
      'de la ligne', () async {
    final raw = sqlite3.openInMemory();
    final store = DriftStore(NativeDatabase.opened(raw));
    addTearDown(store.close);
    final sheet = await store.sheets.createSheet(name: 'Tâches');
    final title = await store.columns.addColumn(sheet.id, name: 'Titre');
    final note = await store.columns.addColumn(sheet.id, name: 'Note');
    final row = await store.rows.addRow(sheet.id);
    await store.rows.setCell(row.id, title.id, const TextValue('Maquette'));
    await store.rows.setCell(row.id, note.id, const TextValue('illisible'));
    await store.rows.setCellStyle(
      row.id,
      title.id,
      const CellStyle(bold: true),
    );
    await store.rows.setCellStyle(
      row.id,
      note.id,
      const CellStyle(italic: true),
    );
    // A number in a Text column, a style that is not one, and stray cells
    // that are not JSON.
    raw.execute(
      'UPDATE "sheet_${sheet.id.value}" SET "c_${note.id.value}" = 42, '
      "styles = json_set(styles, ?, 'pas du JSON'), "
      "stray_cells = 'pas du JSON'",
      ['\$."${note.id.value}"'],
    );

    final expected = SheetRow(
      id: row.id,
      sheetId: sheet.id,
      position: 0,
      cells: {title.id: const TextValue('Maquette')},
      styles: {title.id: const CellStyle(bold: true)},
    );
    expect(await store.rows.getRows(sheet.id), [expected]);
    expect(await store.rows.getRow(row.id), expected);
    expect(await store.rows.getRowsById([row.id]), [expected]);
    expect(await store.rows.getCellsOfColumn(note.id), isEmpty);
    expect(await store.rows.getCellStylesOfColumn(note.id), isEmpty);
  });

  group('chaque valeur est rangée dans la forme de sa colonne', () {
    late Database raw;
    late DriftStore store;
    late Sheet tasks;
    late Sheet clients;
    late List<RowId> clientIds;

    setUp(() async {
      raw = sqlite3.openInMemory();
      store = DriftStore(NativeDatabase.opened(raw));
      tasks = await store.sheets.createSheet(name: 'Tâches');
      clients = await store.sheets.createSheet(name: 'Clients');
      clientIds = [
        for (var index = 0; index < 3; index++)
          (await store.rows.addRow(clients.id)).id,
      ];
    });

    tearDown(() => store.close());

    Future<ColumnDef> addColumn(
      ColumnType type, {
      Cardinality? cardinality,
    }) async {
      final added = await store.columns.addColumn(tasks.id, type: type);
      if (cardinality == null) return added;
      final linked = added.copyWith(
        reference: ReferenceConfig(
          targetSheetId: clients.id,
          cardinality: cardinality,
        ),
      );
      await store.columns.updateColumn(linked);
      return linked;
    }

    String table(Sheet sheet) => '"sheet_${sheet.id.value}"';

    Map<String, Object?> stored(RowId rowId) => raw.select(
      'SELECT * FROM ${table(tasks)} WHERE id = ?',
      [rowId.value],
    ).single;

    String sqlColumn(ColumnDef column, [String suffix = '']) =>
        'c_${column.id.value}$suffix';

    List<String> sqlColumnsOf(Sheet sheet) => [
      for (final column in raw.select('PRAGMA table_info(${table(sheet)})'))
        column['name']! as String,
    ];

    List<String> linksOf(ColumnDef column) => [
      for (final link in raw.select(
        'SELECT row_id, target_id FROM "link_${column.id.value}"',
      ))
        '${link['row_id']} ${link['target_id']}',
    ];

    bool tableExists(String name) => raw.select(
      'SELECT 1 FROM sqlite_master WHERE name = ?',
      [name],
    ).isNotEmpty;

    test('chaque type, relu à l\'identique', () async {
      final text = await addColumn(ColumnType.text);
      final number = await addColumn(ColumnType.number);
      final percent = await addColumn(ColumnType.percent);
      final date = await addColumn(ColumnType.date);
      final event = await addColumn(ColumnType.event);
      final duration = await addColumn(ColumnType.duration);
      final boolean = await addColumn(ColumnType.boolean);
      final status = await addColumn(ColumnType.singleCategory);
      final tags = await addColumn(ColumnType.multiCategory);
      final client = await addColumn(
        ColumnType.reference,
        cardinality: Cardinality.one,
      );
      final contacts = await addColumn(
        ColumnType.reference,
        cardinality: Cardinality.many,
      );
      await addColumn(ColumnType.formula);
      final cells = <ColumnId, CellValue>{
        text.id: const TextValue('Maquette « accueil »'),
        number.id: const NumberValue(0.1 + 0.2),
        percent.id: const NumberValue(-12.5),
        date.id: DateValue(2026, 12, 11),
        event.id: EventValue.allDay(
          DateValue(2026, 12, 3),
          DateValue(2026, 12, 5),
        ),
        duration.id: const DurationValue(Duration(hours: 1, minutes: 30)),
        boolean.id: const BoolValue(false),
        status.id: CategoryValue.single('a2'),
        tags.id: CategoryValue(['t2', 't1']),
        client.id: ReferenceValue([clientIds[1]]),
        contacts.id: ReferenceValue([clientIds[2], clientIds[0]]),
      };
      final row = await store.rows.addRow(tasks.id);
      for (final MapEntry(key: columnId, :value) in cells.entries) {
        await store.rows.setCell(row.id, columnId, value);
      }

      expect((await store.rows.getRows(tasks.id)).single.cells, cells);
      expect(stored(row.id), {
        'id': row.id.value,
        'position': 0,
        'height': null,
        'styles': null,
        'stray_cells': null,
        sqlColumn(text): 'Maquette « accueil »',
        sqlColumn(number): 0.1 + 0.2,
        sqlColumn(percent): -12.5,
        sqlColumn(date): '2026-12-11',
        sqlColumn(event, '_start'): '2026-12-03',
        sqlColumn(event, '_end'): '2026-12-05',
        sqlColumn(duration): 5400000000,
        sqlColumn(boolean): 0,
        sqlColumn(status): 'a2',
        sqlColumn(tags): '["t1","t2"]',
        sqlColumn(client): clientIds[1].value,
      });
      expect(linksOf(contacts), [
        for (final target in [
          clientIds[0],
          clientIds[2],
        ]..sort((one, other) => one.value.compareTo(other.value)))
          '${row.id.value} ${target.value}',
      ]);
      expect(
        raw
            .select(
              'SELECT typeof("${sqlColumn(number)}") AS type '
              'FROM ${table(tasks)}',
            )
            .single['type'],
        'real',
      );
    });

    test('une valeur d\'un autre type est gardée à part, et prend la forme '
        'de sa colonne quand la colonne change de type', () async {
      final note = await addColumn(ColumnType.text);
      final a = await store.rows.addRow(tasks.id);
      final b = await store.rows.addRow(tasks.id);
      await store.rows.setCell(a.id, note.id, const TextValue('12'));
      await store.rows.setCell(b.id, note.id, const NumberValue(3));
      expect(stored(b.id)[sqlColumn(note)], isNull);
      expect(stored(b.id)['stray_cells'], isNotNull);
      final before = await store.rows.getRows(tasks.id);

      await store.columns.updateColumn(note.copyWith(type: ColumnType.number));

      expect(await store.rows.getRows(tasks.id), before);
      expect(stored(a.id)[sqlColumn(note)], isNull);
      expect(stored(a.id)['stray_cells'], isNotNull);
      expect(stored(b.id)[sqlColumn(note)], 3.0);
      expect(stored(b.id)['stray_cells'], isNull);

      await store.columns.updateColumn(note.copyWith(type: ColumnType.event));

      expect(await store.rows.getRows(tasks.id), before);
      expect(sqlColumnsOf(tasks), [
        'id',
        'position',
        'height',
        'styles',
        'stray_cells',
        sqlColumn(note, '_start'),
        sqlColumn(note, '_end'),
      ]);
    });

    test('changer la cardinalité fait passer les références de la colonne à '
        'la table de liaison, et inversement', () async {
      final client = await addColumn(
        ColumnType.reference,
        cardinality: Cardinality.one,
      );
      final a = await store.rows.addRow(tasks.id);
      final b = await store.rows.addRow(tasks.id);
      await store.rows.setCell(a.id, client.id, ReferenceValue([clientIds[0]]));
      final many = client.copyWith(
        reference: client.reference!.copyWith(cardinality: Cardinality.many),
      );

      await store.columns.updateColumn(many);
      expect(sqlColumnsOf(tasks), isNot(contains(sqlColumn(client))));
      expect(linksOf(client), ['${a.id.value} ${clientIds[0].value}']);

      await store.rows.setCell(
        b.id,
        client.id,
        ReferenceValue([clientIds[1], clientIds[2]]),
      );
      final before = await store.rows.getRows(tasks.id);
      await store.columns.updateColumn(client);

      expect(await store.rows.getRows(tasks.id), before);
      expect(tableExists('link_${client.id.value}'), isFalse);
      expect(stored(a.id)[sqlColumn(client)], clientIds[0].value);
      expect(stored(b.id)[sqlColumn(client)], isNull);
      expect(stored(b.id)['stray_cells'], isNotNull);
    });

    test('des lignes, une colonne et une feuille supprimées emportent leurs '
        'liens, et les retrouvent remises', () async {
      final contacts = await addColumn(
        ColumnType.reference,
        cardinality: Cardinality.many,
      );
      final event = await addColumn(ColumnType.event);
      final row = await store.rows.addRow(tasks.id);
      final value = ReferenceValue([clientIds[0], clientIds[1]]);
      await store.rows.setCell(row.id, contacts.id, value);
      await store.rows.setCellStyle(
        row.id,
        contacts.id,
        const CellStyle(bold: true),
      );
      final saved = (await store.rows.getRow(row.id))!;

      await store.rows.deleteRow(row.id);
      expect(linksOf(contacts), isEmpty);
      await store.rows.insertRows([saved]);
      expect(await store.rows.getRow(row.id), saved);
      expect(linksOf(contacts), hasLength(2));

      final cells = await store.rows.getCellsOfColumn(contacts.id);
      final styles = await store.rows.getCellStylesOfColumn(contacts.id);
      await store.columns.deleteColumn(contacts.id);
      expect(tableExists('link_${contacts.id.value}'), isFalse);
      expect(stored(row.id)['styles'], isNull);
      await store.columns.insertColumn(contacts, cells: cells, styles: styles);
      expect(await store.rows.getRow(row.id), saved);

      await store.columns.deleteColumn(event.id);
      expect(sqlColumnsOf(tasks), [
        'id',
        'position',
        'height',
        'styles',
        'stray_cells',
      ]);

      await store.sheets.deleteSheet(tasks.id);
      expect(tableExists('sheet_${tasks.id.value}'), isFalse);
      expect(tableExists('link_${contacts.id.value}'), isFalse);
      expect(await store.rows.getRows(tasks.id), isEmpty);
      expect(await store.rows.getRowIds(tasks.id), isEmpty);
    });
  });

  group('une feuille suivie ne relit que ce qu\'une écriture change', () {
    late _SelectsRecorder selects;
    late DriftStore store;
    late Sheet sheet;
    late ColumnDef title;
    late ColumnDef note;
    late _Emissions emissions;

    RowId rowAt(int position) => RowId('r$position');

    Iterable<String> rowReads() => selects.statements.where(
      (sql) => sql.contains('t.stray_cells AS stray_cells'),
    );

    Iterable<String> rowOrderReads() => selects.statements.where(
      RegExp(r'^SELECT id, position FROM "sheet_[^"]+" ORDER BY position$')
          .hasMatch,
    );

    /// Runs [write], then waits until the watched sheet emits its rows again.
    Future<void> emittedAfter(Future<void> Function() write) async {
      final emitted = emissions.next();
      await write();
      await emitted;
    }

    setUp(() async {
      selects = _SelectsRecorder();
      store = DriftStore(NativeDatabase.memory().interceptWith(selects));
      sheet = await store.sheets.createSheet(name: 'Tâches');
      title = await store.columns.addColumn(sheet.id, name: 'Titre');
      note = await store.columns.addColumn(sheet.id, name: 'Note');
      await store.rows.addRows(sheet.id, [
        for (var index = 0; index < 100; index++)
          SheetRow(
            id: rowAt(index),
            sheetId: sheet.id,
            position: index,
            cells: {title.id: TextValue('Tâche $index')},
            styles: {if (index.isEven) title.id: const CellStyle(bold: true)},
          ),
      ]);
      emissions = _Emissions(store.rows.watchRows(sheet.id));
      await emissions.next();
      selects.statements.clear();
    });

    tearDown(() async {
      await emissions.cancel();
      await store.close();
    });

    test('une case écrite : sa ligne seule', () async {
      await emittedAfter(
        () => store.rows.setCell(rowAt(50), note.id, const TextValue('x')),
      );

      expect(rowReads(), [contains('WHERE t.id IN')]);
      expect(rowOrderReads(), isEmpty);
      expect(emissions.last[50][note.id], const TextValue('x'));
    });

    test('une colonne supprimée, remise ou convertie : aucune ligne', () async {
      final column = (await store.columns.getColumn(title.id))!;
      final cells = await store.rows.getCellsOfColumn(title.id);
      final styles = await store.rows.getCellStylesOfColumn(title.id);
      selects.statements.clear();

      await emittedAfter(() => store.columns.deleteColumn(title.id));
      await emittedAfter(
        () => store.columns.insertColumn(column, cells: cells, styles: styles),
      );
      await emittedAfter(
        () => store.rows.setCellsOfColumn(title.id, {
          for (var index = 0; index < 100; index++)
            rowAt(index): NumberValue(index.toDouble()),
        }),
      );

      expect(rowReads(), isEmpty);
      expect(rowOrderReads(), isEmpty);
      expect(emissions.last, await store.rows.getRows(sheet.id));
    });

    test('des lignes déplacées : aucune ligne ; des lignes supprimées : leur '
        'ordre seul ; des lignes remises : elles seules', () async {
      final deleted = await store.rows.getRowsById([rowAt(10), rowAt(20)]);
      selects.statements.clear();

      await emittedAfter(
        () => store.rows.moveRowsTo(sheet.id, {rowAt(50): 0, rowAt(3): 98}),
      );
      expect(rowReads(), isEmpty);
      expect(rowOrderReads(), isEmpty);
      expect(emissions.last.map((row) => row.id).take(3), [
        rowAt(50),
        rowAt(0),
        rowAt(1),
      ]);
      expect(emissions.last, await store.rows.getRows(sheet.id));
      selects.statements.clear();

      await emittedAfter(() => store.rows.deleteRows([rowAt(10), rowAt(20)]));
      expect(rowReads(), isEmpty);
      expect(rowOrderReads(), hasLength(1));

      await emittedAfter(
        () => store.rows.insertRows(
          deleted..sort((one, other) => one.position.compareTo(other.position)),
        ),
      );
      expect(rowReads(), [contains('WHERE t.id IN')]);
      expect(emissions.last, await store.rows.getRows(sheet.id));
    });

    test('rien n\'est émis pour une autre feuille, ni pour une transaction '
        'qui échoue', () async {
      final other = await store.sheets.createSheet(name: 'Autre');
      final otherColumn = await store.columns.addColumn(other.id);
      final otherRow = await store.rows.addRow(other.id);
      await store.rows.setCell(
        otherRow.id,
        otherColumn.id,
        const TextValue('a'),
      );
      await expectLater(
        store.transaction(() async {
          await store.rows.setCell(rowAt(0), note.id, const TextValue('b'));
          throw StateError('échec volontaire');
        }),
        throwsStateError,
      );
      await pumpEventQueue();

      expect(emissions.count, 1);
    });
  });
}

/// Records the statements of the reads.
final class _SelectsRecorder extends QueryInterceptor {
  final List<String> statements = [];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    statements.add(statement);
    return super.runSelect(executor, statement, args);
  }
}

/// Counts the rows a stream emits, and keeps the last ones.
final class _Emissions {
  _Emissions(Stream<List<SheetRow>> rows) {
    _subscription = rows.listen((emitted) {
      count++;
      last = emitted;
      _next?.complete();
      _next = null;
    });
  }

  late final StreamSubscription<List<SheetRow>> _subscription;
  int count = 0;
  late List<SheetRow> last;
  Completer<void>? _next;

  Future<void> next() => (_next ??= Completer()).future;

  Future<void> cancel() => _subscription.cancel();
}
