import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// Renaming a column through the service, with this engine: the formulas that
/// cite it follow.
void main() {
  late InMemoryStore store;
  late WorkbookService service;
  late Sheet sheet;
  final engine = ExcelliumFormulaEngine();

  Future<List<ColumnDef>> columns() => store.columns.getColumns(sheet.id);

  /// "Montant" (10, group calc "=Somme(Montant)") and "Total" ("Montant × 2",
  /// calc cells "=Somme(Montant)" and a text that cites it).
  setUp(() async {
    store = InMemoryStore();
    service = WorkbookService(store, formulaEngine: engine);
    sheet = await service.createSheet(
      name: 'Tâches',
      columnCount: 2,
      rowCount: 1,
    );
    final [first, second] = await columns();
    await store.columns.updateColumn(
      first.copyWith(
        name: 'Montant',
        type: ColumnType.number,
        groupCalc: '=Somme(Montant)',
      ),
    );
    await store.columns.updateColumn(
      second.copyWith(
        name: 'Total',
        type: ColumnType.formula,
        formula: 'Montant × 2',
        calcCells: const {0: '=Somme(Montant)', 1: 'Montant à revoir'},
      ),
    );
    final row = (await store.rows.getRows(sheet.id)).single;
    await store.rows.setCell(row.id, first.id, const NumberValue(10));
    service.history.clear();
  });

  tearDown(() => store.close());

  test('les formules, calculs de groupe et cases de calcul qui la citent '
      'prennent son nouveau nom, et calculent toujours', () async {
    await service.renameColumn((await columns()).first, 'Prix');

    final [prix, total] = await columns();
    expect(prix.groupCalc, '=Somme(Prix)');
    expect(total.formula, 'Prix × 2');
    expect(total.calcCells, const {0: '=Somme(Prix)', 1: 'Montant à revoir'});
    final rows = await store.rows.getRows(sheet.id);
    final formulas = SheetFormulas(
      engine: engine,
      now: DateTime(2026, 12, 7),
      columns: [prix, total],
      rows: rows,
    );
    expect(formulas.valueAt(total, rows.single), 20);
  });

  test('le renommage et les formules s\'annulent d\'un coup', () async {
    await service.renameColumn((await columns()).first, 'Prix');
    await service.undo();

    final [montant, total] = await columns();
    expect(montant.name, 'Montant');
    expect(total.formula, 'Montant × 2');
    expect(service.history.canUndo, isFalse);
  });
}
