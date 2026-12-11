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
    raw
      ..execute('UPDATE cells SET value = ? WHERE column_id = ?', [
        'pas du JSON',
        note.id.value,
      ])
      ..execute('UPDATE cell_styles SET style = ? WHERE column_id = ?', [
        'pas du JSON',
        note.id.value,
      ]);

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
  });

  group('une feuille suivie ne relit que ce qu\'une écriture change', () {
    late _SelectsRecorder selects;
    late DriftStore store;
    late Sheet sheet;
    late ColumnDef title;
    late ColumnDef note;
    late _Emissions emissions;

    RowId rowAt(int position) => RowId('r$position');

    Iterable<String> rowReads() =>
        selects.statements.where((sql) => sql.contains('json_group_object'));

    Iterable<String> rowOrderReads() => selects.statements.where(
      (sql) => sql.startsWith(
        'SELECT id, position FROM "rows" WHERE sheet_id = ?1 ORDER BY',
      ),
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

      expect(rowReads(), [contains('"rows".id IN (?2)')]);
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
      expect(rowReads(), [contains('"rows".id IN (?2, ?3)')]);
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
