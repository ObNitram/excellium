import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// A sample workbook on the in-memory store, with what the tools need of the
/// application around it: a shown sheet, a selection, a view per sheet.
///
/// - "Équipe": Nom and Pôle, three people.
/// - "Tâches": one column of each type, the last one a formula
///   (`Budget × 2`), three filled rows and two empty ones. Responsable points
///   to "Équipe".
class TestWorkbook {
  TestWorkbook._(this.store, this.service);

  final InMemoryStore store;
  final WorkbookService service;

  late final Sheet team;
  late final Sheet tasks;

  SheetId? shownSheetId;
  UserSelection? selection;
  final Map<SheetId, ViewSpec> views = {};
  bool calcCellsAreShown = false;

  /// Whether the user agrees when a tool asks, and what they were asked.
  bool userAgrees = true;
  final List<ToolConfirmation> askedConfirmations = [];

  static final DateTime now = DateTime(2026, 12, 7, 10);
  static final FormulaEngine engine = ExcelliumFormulaEngine();

  late final WorkbookToolContext context = WorkbookToolContext(
    service: service,
    store: store,
    formulaEngine: engine,
    clock: () => now,
    activeSheetId: () => shownSheetId,
    showSheet: (sheetId) => shownSheetId = sheetId,
    selection: () => selection,
    currentView: view,
    showView: (sheetId, view) => views[sheetId] = view,
    showCalcCells: () => calcCellsAreShown = true,
  );

  late final List<AssistantTool> tools = workbookTools(context);

  static const taskColumnNames = [
    'Tâche',
    'Budget',
    'Statut',
    'Étiquettes',
    'Validé',
    'Échéance',
    'Durée',
    'Avancement',
    'Responsable',
    'Double',
  ];

  static Future<TestWorkbook> create() async {
    final store = InMemoryStore();
    // As in the application: renaming a column rewrites the formulas that
    // cite it, and the conditions of the constraints refuse values.
    final book = TestWorkbook._(
      store,
      WorkbookService(store, formulaEngine: engine, clock: () => now),
    );
    await book._seed();
    // Tests start from a workbook with nothing to undo.
    book.service.history.clear();
    return book;
  }

  ViewSpec view(SheetId sheetId) => views[sheetId] ?? ViewSpec.full;

  Future<List<Sheet>> sheets() => store.sheets.getSheets();

  Future<List<ColumnDef>> columns([Sheet? sheet]) =>
      store.columns.getColumns((sheet ?? tasks).id);

  Future<List<SheetRow>> rows([Sheet? sheet]) =>
      store.rows.getRows((sheet ?? tasks).id);

  Future<ColumnDef> column(String name, [Sheet? sheet]) async =>
      (await columns(sheet)).firstWhere((column) => column.label == name);

  Future<String> columnId(String name, [Sheet? sheet]) async =>
      (await column(name, sheet)).id.value;

  /// [rowNumber] as displayed in the grid.
  Future<CellValue?> cell(
    int rowNumber,
    String columnName, [
    Sheet? sheet,
  ]) async =>
      (await rows(sheet))[rowNumber - 1][(await column(columnName, sheet)).id];

  /// The values of [columnName], from the first row down, as the user would
  /// type them.
  Future<List<String>> columnTexts(String columnName, [Sheet? sheet]) async {
    final shown = await column(columnName, sheet);
    return [
      for (final row in await rows(sheet))
        cellInputText(row[shown.id], categories: shown.categories),
    ];
  }

  AssistantTool tool(String name) =>
      tools.firstWhere((tool) => tool.name == name);

  /// As an engine would: the user is asked when the tool wants it.
  Future<ToolCallResult> call(
    String toolName, [
    Map<String, Object?> input = const {},
  ]) => callAssistantTool(
    tool(toolName),
    input,
    confirm: (tool, confirmation) async {
      askedConfirmations.add(confirmation);
      return userAgrees;
    },
  );

  /// The output of a call that must succeed.
  Future<Map<String, Object?>> run(
    String toolName, [
    Map<String, Object?> input = const {},
  ]) async {
    final (:outcome, :output) = await call(toolName, input);
    expect(outcome, ToolCallOutcome.succeeded, reason: '$output');
    return output;
  }

  /// What the model is told by a call that must be rejected.
  Future<String> rejection(
    String toolName, [
    Map<String, Object?> input = const {},
  ]) async {
    final (:outcome, :output) = await call(toolName, input);
    expect(outcome, ToolCallOutcome.rejected, reason: '$output');
    return output['error']! as String;
  }

  Future<void> _seed() async {
    team = await service.createSheet(
      name: 'Équipe',
      columnCount: 2,
      rowCount: 3,
    );
    final teamColumns = await columns(team);
    await service.renameColumn(teamColumns[0], 'Nom');
    await service.renameColumn(teamColumns[1], 'Pôle');
    final people = await rows(team);
    const names = [
      ('Camille Martin', 'Design'),
      ('Hugo Petit', 'Développement'),
      ('Inès Moreau', 'Design'),
    ];
    for (final (index, (name, pole)) in names.indexed) {
      await store.rows.setCell(
        people[index].id,
        teamColumns[0].id,
        TextValue(name),
      );
      await store.rows.setCell(
        people[index].id,
        teamColumns[1].id,
        TextValue(pole),
      );
    }

    tasks = await service.createSheet(
      name: 'Tâches',
      columnCount: taskColumnNames.length,
      rowCount: 5,
    );
    const types = [
      ColumnType.text,
      ColumnType.number,
      ColumnType.singleCategory,
      ColumnType.multiCategory,
      ColumnType.boolean,
      ColumnType.date,
      ColumnType.duration,
      ColumnType.percent,
      ColumnType.reference,
      ColumnType.formula,
    ];
    for (final (index, type) in types.indexed) {
      final created = (await columns())[index];
      await service.renameColumn(created, taskColumnNames[index]);
      await service.changeColumnType(created, type);
    }
    await service.configureReference(
      await column('Responsable'),
      ReferenceConfig(targetSheetId: team.id),
    );
    // Known by their name, as the categories of a workbook made before they
    // had an identifier: the tests cite them by it.
    await store.columns.updateColumn(
      (await column('Statut')).copyWith(
        categories: const [
          Category.identifiedByItsName('À faire'),
          Category.identifiedByItsName('En cours'),
          Category.identifiedByItsName('Terminé'),
        ],
      ),
    );
    await store.columns.updateColumn(
      (await column('Étiquettes')).copyWith(
        categories: const [
          Category.identifiedByItsName('Design'),
          Category.identifiedByItsName('Urgent'),
          Category.identifiedByItsName('Technique'),
          Category.identifiedByItsName('Client'),
        ],
      ),
    );
    await service.setFormula(await column('Double'), 'Budget × 2');

    final taskColumns = await columns();
    final taskRows = await rows();
    final values = <List<CellValue?>>[
      [
        const TextValue('Maquette'),
        const NumberValue(1200),
        CategoryValue.single('En cours'),
        CategoryValue(['Design', 'Urgent']),
        const BoolValue(true),
        DateValue(2026, 12, 4),
        const DurationValue(Duration(hours: 6, minutes: 30)),
        const NumberValue(60),
        ReferenceValue([people[0].id]),
      ],
      [
        const TextValue('Import CSV'),
        const NumberValue(850.5),
        CategoryValue.single('À faire'),
        CategoryValue(['Technique']),
        null,
        DateValue(2026, 12, 11),
        const DurationValue(Duration(hours: 4)),
        const NumberValue(0),
        ReferenceValue([people[1].id]),
      ],
      [
        const TextValue('Atelier client'),
        const NumberValue(600),
        CategoryValue.single('Terminé'),
        CategoryValue(['Client']),
        const BoolValue(true),
        DateValue(2026, 11, 27),
        const DurationValue(Duration(hours: 3)),
        const NumberValue(100),
        null,
      ],
    ];
    for (final (rowIndex, rowValues) in values.indexed) {
      for (final (columnIndex, value) in rowValues.indexed) {
        if (value == null) continue;
        await store.rows.setCell(
          taskRows[rowIndex].id,
          taskColumns[columnIndex].id,
          value,
        );
      }
    }
    shownSheetId = tasks.id;
  }
}
