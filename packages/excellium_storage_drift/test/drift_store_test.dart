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
}
