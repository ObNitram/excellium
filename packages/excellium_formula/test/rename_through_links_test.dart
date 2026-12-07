import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// Renaming a column or a sheet through the service: the formulas of the
/// other sheets that cite it through a link follow.
void main() {
  late InMemoryStore store;
  late WorkbookService service;
  late Sheet people;
  late Sheet tasks;
  final engine = ExcelliumFormulaEngine();

  Future<List<ColumnDef>> columnsOf(Sheet sheet) =>
      store.columns.getColumns(sheet.id);

  /// Personnes: Nom, Salaire, Charge "Nombre(Tâches.Responsable)".
  /// Tâches: Tâche, Responsable (a reference to Personnes), Coût
  /// "Responsable.Salaire × 2 + Salaire", with the group calc
  /// "=Somme(Responsable.Salaire)", and its own Salaire.
  setUp(() async {
    store = InMemoryStore();
    service = WorkbookService(store, formulaEngine: engine);
    people = await service.createSheet(
      name: 'Personnes',
      columnCount: 3,
      rowCount: 1,
    );
    tasks = await service.createSheet(
      name: 'Tâches',
      columnCount: 4,
      rowCount: 1,
    );
    final [name, salary, load] = await columnsOf(people);
    await store.columns.updateColumn(name.copyWith(name: 'Nom'));
    await store.columns.updateColumn(
      salary.copyWith(name: 'Salaire', type: ColumnType.number),
    );
    await store.columns.updateColumn(
      load.copyWith(
        name: 'Charge',
        type: ColumnType.formula,
        formula: 'Nombre(Tâches.Responsable)',
      ),
    );
    final [task, manager, cost, ownSalary] = await columnsOf(tasks);
    await store.columns.updateColumn(task.copyWith(name: 'Tâche'));
    await store.columns.updateColumn(
      manager.copyWith(
        name: 'Responsable',
        type: ColumnType.reference,
        reference: ReferenceConfig(targetSheetId: people.id),
      ),
    );
    await store.columns.updateColumn(
      cost.copyWith(
        name: 'Coût',
        type: ColumnType.formula,
        formula: 'Responsable.Salaire × 2 + Salaire',
        groupCalc: '=Somme(Responsable.Salaire)',
      ),
    );
    await store.columns.updateColumn(
      ownSalary.copyWith(name: 'Salaire', type: ColumnType.number),
    );
    service.history.clear();
  });

  tearDown(() => store.close());

  Future<ColumnDef> columnOf(Sheet sheet, String name) async =>
      (await columnsOf(sheet)).firstWhere((column) => column.name == name);

  test('une colonne d\'une feuille liée renommée l\'est dans les chemins qui '
      'la citent, pas dans les colonnes de même nom', () async {
    await service.renameColumn(
      await columnOf(people, 'Salaire'),
      'Salaire brut',
    );

    final cost = await columnOf(tasks, 'Coût');
    expect(cost.formula, 'Responsable.[Salaire brut] × 2 + Salaire');
    expect(cost.groupCalc, '=Somme(Responsable.[Salaire brut])');
  });

  test('une référence renommée l\'est dans sa feuille et dans les feuilles '
      'qui la suivent en sens inverse', () async {
    await service.renameColumn(await columnOf(tasks, 'Responsable'), 'Pilote');

    expect(
      (await columnOf(tasks, 'Coût')).formula,
      'Pilote.Salaire × 2 + Salaire',
    );
    expect((await columnOf(people, 'Charge')).formula, 'Nombre(Tâches.Pilote)');
  });

  test('une feuille renommée l\'est dans les chemins qui la citent, et '
      's\'annule d\'un coup', () async {
    expect(await service.renameSheet(tasks, 'Missions'), isTrue);
    expect(
      (await columnOf(people, 'Charge')).formula,
      'Nombre(Missions.Responsable)',
    );

    await service.undo();
    expect(
      (await columnOf(people, 'Charge')).formula,
      'Nombre(Tâches.Responsable)',
    );
    expect(service.history.canUndo, isFalse);
  });

  test('une colonne qui perd son nom est citée par sa lettre', () async {
    await service.renameColumn(await columnOf(people, 'Salaire'), '');

    expect(
      (await columnOf(tasks, 'Coût')).formula,
      'Responsable.B × 2 + Salaire',
    );
  });
}
