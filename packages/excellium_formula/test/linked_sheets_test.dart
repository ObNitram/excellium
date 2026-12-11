import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// Formulas that follow Reference columns from sheet to sheet, through
/// `SheetFormulas`.
///
/// - Équipes: Design, Dev.
/// - Personnes: Alice (3000, Design), Bob (2500, Dev), Chloé (2800, Dev).
/// - Projets: Site (100), Appli (200), Logo (50).
/// - Tâches, with a manager and a reviewer among the people, and several
///   projects: Maquette (Alice, reviewed by Bob, 1200, Site and Appli), API
///   (Bob, reviewed by Alice, 800, Logo), Tests (Bob, 400).
void main() {
  final engine = ExcelliumFormulaEngine();
  const teams = SheetId('équipes');
  const people = SheetId('personnes');
  const projects = SheetId('projets');
  const tasks = SheetId('tâches');
  final sheets = [
    const Sheet(id: teams, name: 'Équipes', position: 0),
    const Sheet(id: people, name: 'Personnes', position: 1),
    const Sheet(id: projects, name: 'Projets', position: 2),
    const Sheet(id: tasks, name: 'Tâches', position: 3),
  ];

  late Map<SheetId, List<ColumnDef>> columns;
  late Map<SheetId, List<SheetRow>> rows;

  ColumnDef col(
    SheetId sheetId,
    String name,
    ColumnType type, {
    SheetId? target,
    Cardinality cardinality = Cardinality.one,
    String formula = '',
  }) => ColumnDef(
    id: ColumnId('${sheetId.value}.$name'),
    sheetId: sheetId,
    position: columns[sheetId]?.length ?? 0,
    name: name,
    type: type,
    reference: target == null
        ? null
        : ReferenceConfig(targetSheetId: target, cardinality: cardinality),
    formula: formula,
  );

  void addColumn(ColumnDef column) =>
      (columns[column.sheetId] ??= []).add(column);

  RowId rowId(SheetId sheetId, int position) =>
      RowId('${sheetId.value}$position');

  void addRow(SheetId sheetId, Map<String, CellValue> cells) {
    final sheetRows = rows[sheetId] ??= [];
    sheetRows.add(
      SheetRow(
        id: rowId(sheetId, sheetRows.length),
        sheetId: sheetId,
        position: sheetRows.length,
        cells: {
          for (final MapEntry(:key, :value) in cells.entries)
            ColumnId('${sheetId.value}.$key'): value,
        },
      ),
    );
  }

  ReferenceValue to(SheetId sheetId, List<int> positions) => ReferenceValue([
    for (final position in positions) rowId(sheetId, position),
  ]);

  setUp(() {
    columns = {};
    rows = {};
    addColumn(col(teams, 'Nom', ColumnType.text));
    addColumn(col(people, 'Nom', ColumnType.text));
    addColumn(col(people, 'Salaire', ColumnType.number));
    addColumn(col(people, 'Équipe', ColumnType.reference, target: teams));
    addColumn(col(projects, 'Nom', ColumnType.text));
    addColumn(col(projects, 'Budget', ColumnType.number));
    addColumn(col(tasks, 'Tâche', ColumnType.text));
    addColumn(col(tasks, 'Responsable', ColumnType.reference, target: people));
    addColumn(col(tasks, 'Relecteur', ColumnType.reference, target: people));
    addColumn(col(tasks, 'Budget', ColumnType.number));
    addColumn(
      col(
        tasks,
        'Projets',
        ColumnType.reference,
        target: projects,
        cardinality: Cardinality.many,
      ),
    );
    addRow(teams, {'Nom': const TextValue('Design')});
    addRow(teams, {'Nom': const TextValue('Dev')});
    for (final (name, salary, team) in [
      ('Alice', 3000, 0),
      ('Bob', 2500, 1),
      ('Chloé', 2800, 1),
    ]) {
      addRow(people, {
        'Nom': TextValue(name),
        'Salaire': NumberValue(salary.toDouble()),
        'Équipe': to(teams, [team]),
      });
    }
    for (final (name, budget) in [
      ('Site', 100),
      ('Appli', 200),
      ('Logo', 50),
    ]) {
      addRow(projects, {
        'Nom': TextValue(name),
        'Budget': NumberValue(budget.toDouble()),
      });
    }
    addRow(tasks, {
      'Tâche': const TextValue('Maquette'),
      'Responsable': to(people, [0]),
      'Relecteur': to(people, [1]),
      'Budget': const NumberValue(1200),
      'Projets': to(projects, [0, 1]),
    });
    addRow(tasks, {
      'Tâche': const TextValue('API'),
      'Responsable': to(people, [1]),
      'Relecteur': to(people, [0]),
      'Budget': const NumberValue(800),
      'Projets': to(projects, [2]),
    });
    addRow(tasks, {
      'Tâche': const TextValue('Tests'),
      'Responsable': to(people, [1]),
      'Budget': const NumberValue(400),
    });
  });

  SheetFormulas formulasOf(SheetId sheetId) => SheetFormulas(
    engine: engine,
    now: DateTime(2026, 12, 7),
    columns: columns[sheetId]!,
    rows: rows[sheetId]!,
    linkedSheets: LinkedSheets(sheets: sheets, columns: columns, rows: rows),
  );

  FormulaOutcome evaluate(SheetId sheetId, String source) =>
      formulasOf(sheetId).evaluate(source);

  List<double?> numbers(SheetId sheetId, String source) {
    final outcome = evaluate(sheetId, source);
    expect(outcome, isA<FormulaColumn>(), reason: '$source → $outcome');
    return (outcome as FormulaColumn).values;
  }

  List<String?> texts(SheetId sheetId, String source) {
    final outcome = evaluate(sheetId, source);
    expect(outcome, isA<FormulaTextColumn>(), reason: '$source → $outcome');
    return (outcome as FormulaTextColumn).texts;
  }

  FormulaError error(SheetId sheetId, String source) {
    final outcome = evaluate(sheetId, source);
    expect(outcome, isA<FormulaFailure>(), reason: '$source → $outcome');
    return (outcome as FormulaFailure).error;
  }

  group('une référence vers une seule ligne', () {
    test('donne une valeur de la ligne liée', () {
      expect(numbers(tasks, 'Responsable.Salaire'), [3000, 2500, 2500]);
      expect(numbers(tasks, 'Budget / Responsable.Salaire'), [0.4, 0.32, 0.16]);
    });

    test('se suit de feuille en feuille', () {
      expect(texts(tasks, 'Responsable.Équipe.Nom'), ['Design', 'Dev', 'Dev']);
      expect(texts(tasks, 'Relecteur.Nom'), ['Bob', 'Alice', null]);
    });

    test('seule, s\'affiche comme le libellé de la ligne liée', () {
      expect(texts(tasks, 'Responsable'), ['Alice', 'Bob', 'Bob']);
      expect(texts(tasks, '"Par " & Responsable'), [
        'Par Alice',
        'Par Bob',
        'Par Bob',
      ]);
    });
  });

  group('une référence vers plusieurs lignes', () {
    test('se résume ligne par ligne', () {
      expect(numbers(tasks, 'Somme(Projets.Budget)'), [300, 50, null]);
      expect(numbers(tasks, 'Nombre.Éléments(Projets)'), [2, 1, 0]);
    });

    test('seule, s\'affiche comme ses libellés', () {
      expect(texts(tasks, 'Projets'), ['Site, Appli', 'Logo', null]);
      expect(texts(tasks, 'Projets.Nom'), ['Site, Appli', 'Logo', null]);
    });

    test('se lit dans l\'ordre de la feuille liée, pas dans celui de la '
        'saisie', () {
      final maquette = rows[tasks]![0];
      rows[tasks]![0] = maquette.withCell(
        ColumnId('${tasks.value}.Projets'),
        to(projects, [1, 0]),
      );

      expect(texts(tasks, 'Projets'), ['Site, Appli', 'Logo', null]);
      expect(texts(tasks, 'Projets.Nom'), ['Site, Appli', 'Logo', null]);
    });

    test('ne se calcule pas sans être résumée', () {
      expect(
        error(tasks, 'Projets.Budget × 2'),
        const FormulaError(FormulaErrorCode.listNeedsSummary, 'Projets.Budget'),
      );
    });
  });

  group('les lignes d\'une autre feuille qui pointent vers celle-ci', () {
    test('se désignent par le nom de leur feuille', () {
      expect(numbers(teams, 'Nombre(Personnes)'), [1, 2]);
      expect(numbers(teams, 'Somme(Personnes.Salaire)'), [3000, 5300]);
      expect(texts(teams, 'Personnes'), ['Alice', 'Bob, Chloé']);
    });

    test('nomment la référence à suivre quand il y en a plusieurs', () {
      expect(numbers(people, 'Nombre(Tâches.Responsable)'), [1, 2, 0]);
      expect(numbers(people, 'Somme(Tâches.Relecteur.Budget)'), [
        800,
        1200,
        null,
      ]);
      expect(texts(people, 'Joindre.Texte(", "; Vrai; Tâches.Responsable)'), [
        'Maquette',
        'API, Tests',
        null,
      ]);
      expect(
        error(people, 'Somme(Tâches.Budget)'),
        const FormulaError(FormulaErrorCode.ambiguousLink, 'Tâches'),
      );
    });

    test('se suivent en chaîne', () {
      expect(numbers(teams, 'Somme(Personnes.Tâches.Responsable.Budget)'), [
        1200,
        1200,
      ]);
    });
  });

  test('une colonne Formule d\'une feuille liée est calculée avec elle', () {
    addColumn(
      col(
        people,
        'Charge',
        ColumnType.formula,
        formula: 'Nombre(Tâches.Responsable)',
      ),
    );
    expect(numbers(tasks, 'Responsable.Charge'), [1, 2, 2]);
  });

  test('une boucle d\'une feuille à l\'autre est une erreur', () {
    addColumn(
      col(
        people,
        'Boucle',
        ColumnType.formula,
        formula: 'Somme(Tâches.Responsable.Retour)',
      ),
    );
    final retour = col(
      tasks,
      'Retour',
      ColumnType.formula,
      formula: 'Responsable.Boucle',
    );
    addColumn(retour);
    expect(
      formulasOf(tasks).column(retour.id).error?.code,
      FormulaErrorCode.cyclic,
    );
  });

  group('les colonnes qui peuvent suivre un chemin et un point', () {
    List<String> namesAfter(SheetId sheetId, List<String> path) => [
      for (final column
          in formulasOf(sheetId).columnsAfterPath(path) ?? <ColumnDef>[])
        column.name,
    ];

    test('sont celles de la feuille atteinte', () {
      expect(namesAfter(tasks, ['Responsable']), ['Nom', 'Salaire', 'Équipe']);
      expect(namesAfter(tasks, ['responsable', 'EQUIPE']), ['Nom']);
      expect(namesAfter(teams, ['Personnes']), ['Nom', 'Salaire', 'Équipe']);
      expect(namesAfter(people, ['Tâches', 'Relecteur']), [
        'Tâche',
        'Responsable',
        'Relecteur',
        'Budget',
        'Projets',
      ]);
    });

    test('sont les références à suivre après une feuille qui pointe par '
        'plusieurs', () {
      expect(namesAfter(people, ['Tâches']), ['Responsable', 'Relecteur']);
    });

    test('manquent quand le chemin ne mène à aucune feuille', () {
      for (final path in [
        ['Tâche'],
        ['Arrondi'],
        ['Responsable', 'Salaire'],
        ['Inconnu'],
      ]) {
        expect(
          formulasOf(tasks).columnsAfterPath(path),
          isNull,
          reason: '$path',
        );
      }
    });
  });

  group('un chemin qui ne mène nulle part', () {
    test('passe par une colonne qui n\'est pas une référence', () {
      expect(
        error(tasks, 'Tâche.Nom'),
        const FormulaError(FormulaErrorCode.notAReference, 'Tâche'),
      );
    });

    test('cite une colonne que la feuille liée n\'a pas', () {
      expect(
        error(tasks, 'Responsable.Âge'),
        const FormulaError(FormulaErrorCode.unknownLinkedColumn, 'Âge'),
      );
    });

    test('part d\'une feuille qui ne pointe pas vers celle-ci', () {
      expect(
        error(tasks, 'Nombre(Équipes)'),
        const FormulaError(FormulaErrorCode.sheetNotLinked, 'Équipes'),
      );
    });

    test('commence par un nom inconnu', () {
      expect(
        error(tasks, 'Inconnu.Nom'),
        const FormulaError(FormulaErrorCode.unknownColumn, 'Inconnu'),
      );
    });
  });
}
