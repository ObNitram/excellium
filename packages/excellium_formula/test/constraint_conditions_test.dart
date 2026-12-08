import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// The conditions of the constraints, computed by this engine over a sheet,
/// and enforced by the service.
void main() {
  const warning = ConstraintSeverity.warning;
  const error = ConstraintSeverity.error;
  final engine = ExcelliumFormulaEngine();
  final today = DateTime(2026, 12, 7, 10);

  late InMemoryStore store;
  late WorkbookService service;
  late Sheet sheet;

  Future<List<ColumnDef>> columns() => store.columns.getColumns(sheet.id);
  Future<List<SheetRow>> rows() => store.rows.getRows(sheet.id);
  Future<ColumnDef> column(String name) async =>
      (await columns()).firstWhere((column) => column.name == name);
  Future<SheetRow> row(int index) async => (await rows())[index];
  Future<CellValue?> cell(int index, String name) async =>
      (await row(index))[(await column(name)).id];

  /// As the grid computes them, with what they read of the other sheets.
  Future<SheetFormulas> formulas([Sheet? of]) async => SheetFormulas(
    engine: engine,
    columns: await store.columns.getColumns((of ?? sheet).id),
    rows: await store.rows.getRows((of ?? sheet).id),
    now: today,
    linkedSheets: await service.linkedSheetsOf((of ?? sheet).id),
  );

  /// As the grid shows them.
  Future<SheetConstraintViolations> violations() async =>
      sheetConstraintViolations(
        await columns(),
        await rows(),
        formulas: await formulas(),
      );

  /// The conditions broken in the cell of [name] on the row [index].
  Future<List<ConstraintCondition?>> broken(int index, String name) async => [
    for (final violation in (await violations()).of(
      (await row(index)).id,
      (await column(name)).id,
    ))
      violation.condition,
  ];

  Future<void> constrain(String name, List<ConstraintCondition> conditions) =>
      column(name).then(
        (column) => service.setColumnConstraints(
          column,
          column.constraints.withConditions(conditions),
        ),
      );

  Future<void> write(int index, String name, CellValue? value) async =>
      store.rows.setCell((await row(index)).id, (await column(name)).id, value);

  /// - Maquette: 01/12 → 04/12, 1 200, terminée.
  /// - Import: 09/12 → 05/12, 850, pas terminée.
  /// - Atelier: 20/11 → (vide), 600, terminée.
  /// - a fourth row, empty.
  ///
  /// Écart is the Formula column `Fin - Début`.
  setUp(() async {
    store = InMemoryStore();
    service = WorkbookService(store, formulaEngine: engine, clock: () => today);
    sheet = await service.createSheet(
      name: 'Tâches',
      columnCount: 6,
      rowCount: 4,
    );
    const definitions = [
      ('Tâche', ColumnType.text, ''),
      ('Début', ColumnType.date, ''),
      ('Fin', ColumnType.date, ''),
      ('Budget', ColumnType.number, ''),
      ('Terminé', ColumnType.boolean, ''),
      ('Écart', ColumnType.formula, 'Fin - Début'),
    ];
    for (final (index, (name, type, formula)) in definitions.indexed) {
      await store.columns.updateColumn(
        (await columns())[index].copyWith(
          name: name,
          type: type,
          formula: formula,
        ),
      );
    }
    final data = [
      [
        const TextValue('Maquette'),
        DateValue(2026, 12, 1),
        DateValue(2026, 12, 4),
        const NumberValue(1200),
        const BoolValue(true),
      ],
      [
        const TextValue('Import'),
        DateValue(2026, 12, 9),
        DateValue(2026, 12, 5),
        const NumberValue(850),
        const BoolValue(false),
      ],
      [
        const TextValue('Atelier'),
        DateValue(2026, 11, 20),
        null,
        const NumberValue(600),
        const BoolValue(true),
      ],
    ];
    for (final (index, values) in data.indexed) {
      for (final (position, value) in values.indexed) {
        await write(index, definitions[position].$1, value);
      }
    }
    service.history.clear();
  });

  tearDown(() => store.close());

  group('cellules en défaut', () {
    const endAfterStart = ConstraintCondition(
      'Fin >= Début',
      error,
      message: 'La fin suit le début.',
    );

    test('une cellule dont la condition est fausse est signalée, avec son '
        'niveau et son message', () async {
      await constrain('Fin', [endAfterStart]);

      final flagged = await violations();
      expect(flagged.cells, hasLength(1));
      final violation = flagged
          .of((await row(1)).id, (await column('Fin')).id)
          .single;
      expect(violation.kind, ConstraintKind.condition);
      expect(violation.severity, error);
      expect(violation.condition, endAfterStart);
      expect(violation.column.name, 'Fin');
    });

    test('la cellule de la condition n\'est pas vérifiée quand elle est '
        'vide', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Début', error),
      ]);

      // Atelier has no end.
      expect(await broken(2, 'Fin'), isEmpty);
      expect(await broken(1, 'Fin'), hasLength(1));
    });

    test('une case citée vide se lit comme dans une formule : la comparaison '
        'est fausse, et Estvide l\'accepte', () async {
      await constrain('Tâche', [
        const ConstraintCondition('Fin >= Début', warning),
        const ConstraintCondition('Ou(Estvide(Fin); Fin >= Début)', error),
      ]);

      // Atelier has no end: only the strict condition is false.
      expect(await broken(2, 'Tâche'), [
        const ConstraintCondition('Fin >= Début', warning),
      ]);
      // Import ends before it starts: both are false.
      expect(await broken(1, 'Tâche'), hasLength(2));
      expect(await broken(0, 'Tâche'), isEmpty);
      // The empty row has no task to check.
      expect(await broken(3, 'Tâche'), isEmpty);
    });

    test('une ligne pour laquelle la formule ne donne rien n\'est pas '
        'vérifiée', () async {
      // Without a third value, Si gives nothing when its condition is false.
      await constrain('Fin', [
        const ConstraintCondition('Si(Budget > 1000; Fin >= Début)', error),
      ]);
      await write(1, 'Budget', const NumberValue(900));

      expect(await broken(1, 'Fin'), isEmpty);
      await write(1, 'Budget', const NumberValue(1100));
      expect(await broken(1, 'Fin'), hasLength(1));
    });

    test('une formule qui ne se calcule pas, ou qui ne donne pas vrai ou faux, '
        'ne signale rien', () async {
      await constrain('Budget', [
        const ConstraintCondition('Budget <= Plafond', error),
        const ConstraintCondition('Budget × 2', error),
        const ConstraintCondition('Budget > ', error),
        const ConstraintCondition('Fin > 3', error),
      ]);

      expect((await violations()).isEmpty, isTrue);
    });

    test('plusieurs conditions sur une colonne : chacune fausse est '
        'signalée, dans leur ordre', () async {
      const notTooLate = ConstraintCondition(
        'Fin <= Date(2026; 12; 4)',
        warning,
      );
      await constrain('Fin', [endAfterStart, notTooLate]);

      expect(await broken(1, 'Fin'), [endAfterStart, notTooLate]);
      expect(await broken(0, 'Fin'), isEmpty);
      expect(
        worstSeverity(
          (await violations()).of((await row(1)).id, (await column('Fin')).id),
        ),
        error,
      );
    });

    test('Aujourdhui() est le jour du calcul', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Aujourdhui()', warning),
      ]);

      expect(await broken(0, 'Fin'), hasLength(1));
      expect(await broken(1, 'Fin'), hasLength(1));
      await write(1, 'Fin', DateValue(2026, 12, 7));
      expect(await broken(1, 'Fin'), isEmpty);
    });

    test('une condition sur une colonne Booléen, ou qui en lit une', () async {
      await constrain('Terminé', [
        const ConstraintCondition('Ou(Non(Terminé); Budget <= 1000)', warning),
      ]);
      await constrain('Budget', [
        const ConstraintCondition('Ou(Terminé; Budget < 1000)', warning),
      ]);

      expect(await broken(0, 'Terminé'), hasLength(1));
      expect(await broken(1, 'Terminé'), isEmpty);
      expect(await broken(0, 'Budget'), isEmpty);
      await write(1, 'Budget', const NumberValue(1500));
      expect(await broken(1, 'Budget'), hasLength(1));
    });

    test('une condition peut lire une colonne Formule', () async {
      await constrain('Fin', [
        const ConstraintCondition('Écart <= 3 j', warning),
      ]);

      expect(await broken(0, 'Fin'), isEmpty);
      await write(0, 'Fin', DateValue(2026, 12, 10));
      expect(await broken(0, 'Fin'), hasLength(1));
    });

    test('la colonne Formule elle-même n\'a pas de contrainte', () async {
      await store.columns.updateColumn(
        (await column('Écart')).copyWith(
          constraints: const ColumnConstraints(
            notEmpty: error,
            conditions: [ConstraintCondition('Écart > 100 j', error)],
          ),
        ),
      );

      expect((await violations()).isEmpty, isTrue);
    });
  });

  group('une condition suit les colonnes qu\'elle cite', () {
    test('changer une autre colonne de la ligne calcule à nouveau la '
        'condition', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Début', error),
      ]);
      expect(await broken(0, 'Fin'), isEmpty);
      expect(await broken(1, 'Fin'), hasLength(1));

      await write(0, 'Début', DateValue(2026, 12, 6));
      await write(1, 'Début', DateValue(2026, 12, 2));

      expect(await broken(0, 'Fin'), hasLength(1));
      expect(await broken(1, 'Fin'), isEmpty);
    });

    test('vider ou remplir la cellule citée calcule à nouveau la '
        'condition', () async {
      await constrain('Fin', [
        const ConstraintCondition('Ou(Estvide(Début); Fin >= Début)', error),
      ]);
      expect(await broken(1, 'Fin'), hasLength(1));

      await write(1, 'Début', null);
      expect(await broken(1, 'Fin'), isEmpty);
      await write(1, 'Début', DateValue(2026, 12, 1));
      expect(await broken(1, 'Fin'), isEmpty);
      await write(1, 'Début', DateValue(2026, 12, 31));
      expect(await broken(1, 'Fin'), hasLength(1));
    });

    test('une condition sur toute la colonne suit les autres lignes', () async {
      await constrain('Budget', [
        const ConstraintCondition('Budget <= Moyenne(Budget) × 1,2', warning),
      ]);
      // Average 883.33: 1 200 is over 1 060.
      expect(await broken(0, 'Budget'), hasLength(1));

      await write(2, 'Budget', const NumberValue(1500));

      expect(await broken(0, 'Budget'), isEmpty);
    });

    test('une condition qui lit une colonne Formule suit les colonnes de sa '
        'formule', () async {
      await constrain('Fin', [
        const ConstraintCondition('Écart <= 3 j', warning),
      ]);
      expect(await broken(0, 'Fin'), isEmpty);

      await write(0, 'Début', DateValue(2026, 11, 25));

      expect(await broken(0, 'Fin'), hasLength(1));
    });

    test('une condition dont la colonne citée est supprimée ne signale plus '
        'rien', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Début', error),
      ]);
      expect((await violations()).isEmpty, isFalse);

      await service.deleteColumn(await column('Début'));

      expect((await violations()).isEmpty, isTrue);
      expect(
        await service.enterText(
          await row(0),
          await column('Fin'),
          '01/01/2020',
        ),
        isNull,
      );
    });
  });

  group('refus par le service', () {
    const positive = ConstraintCondition(
      'Budget >= 0',
      error,
      message: 'Un budget n\'est pas négatif.',
    );

    test('une saisie qui rend la condition fausse est refusée, sans rien '
        'écrire ni rien à annuler', () async {
      await constrain('Budget', [positive]);
      service.history.clear();

      final refusal = await service.enterText(
        await row(0),
        await column('Budget'),
        '-5',
      );

      expect(refusal, isA<RefusedByConstraint>());
      final violation = (refusal! as RefusedByConstraint).violation;
      expect(violation.kind, ConstraintKind.condition);
      expect(violation.condition, positive);
      expect(await cell(0, 'Budget'), const NumberValue(1200));
      expect(service.history.canUndo, isFalse);
    });

    test('une saisie qui rend la condition vraie est écrite', () async {
      await constrain('Budget', [positive]);

      expect(
        await service.enterText(await row(0), await column('Budget'), '0'),
        isNull,
      );
      expect(await cell(0, 'Budget'), const NumberValue(0));
    });

    test('un avertissement laisse la valeur, signalée', () async {
      await constrain('Budget', [positive.withSeverity(warning)]);

      expect(
        await service.enterText(await row(0), await column('Budget'), '-5'),
        isNull,
      );
      expect(await cell(0, 'Budget'), const NumberValue(-5));
      expect(await broken(0, 'Budget'), [positive.withSeverity(warning)]);
    });

    test('vider la cellule n\'est pas refusé par une condition', () async {
      await constrain('Budget', [positive]);

      expect(
        await service.enterText(await row(0), await column('Budget'), ''),
        isNull,
      );
      expect(await cell(0, 'Budget'), isNull);
    });

    test('la condition voit la nouvelle valeur parmi celles des autres '
        'lignes', () async {
      await constrain('Budget', [
        const ConstraintCondition('Budget <= Moyenne(Budget) × 1,5', error),
      ]);

      // With 3 000, the average is 1 483: 3 000 is over 2 225.
      final refusal = await service.enterText(
        await row(1),
        await column('Budget'),
        '3000',
      );
      expect(refusal, isA<RefusedByConstraint>());
      expect(
        await service.enterText(await row(1), await column('Budget'), '1500'),
        isNull,
      );
    });

    test('écrire une colonne citée est accepté, même si la condition d\'une '
        'autre colonne devient fausse : celle-ci est signalée', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Début', error),
      ]);

      expect(
        await service.enterText(
          await row(0),
          await column('Début'),
          '10/12/2026',
        ),
        isNull,
      );
      expect(await cell(0, 'Début'), DateValue(2026, 12, 10));
      expect(await broken(0, 'Fin'), hasLength(1));
    });

    test(
      'plusieurs valeurs écrites ensemble sont vérifiées ensemble',
      () async {
        await constrain('Fin', [
          const ConstraintCondition('Fin >= Début', error),
        ]);
        final debut = await column('Début');
        final fin = await column('Fin');

        // The end alone, before the new start, would be refused.
        await service.setValues(await row(1), {
          debut: DateValue(2026, 12, 1),
          fin: DateValue(2026, 12, 3),
        });
        expect(await cell(1, 'Fin'), DateValue(2026, 12, 3));

        await expectLater(
          service.setValues(await row(0), {
            debut: DateValue(2026, 12, 5),
            fin: DateValue(2026, 12, 2),
          }),
          throwsA(
            isA<ConstraintRefusalException>().having(
              (refusal) => refusal.violation.column.name,
              'column',
              'Fin',
            ),
          ),
        );
        expect(await cell(0, 'Début'), DateValue(2026, 12, 1));
      },
    );

    test('une ligne créée qui rend la condition fausse n\'est pas '
        'ajoutée', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Début', error),
      ]);
      final debut = await column('Début');
      final fin = await column('Fin');

      await expectLater(
        service.addRowWith(sheet.id, {
          debut.id: DateValue(2026, 12, 5),
          fin.id: DateValue(2026, 12, 1),
        }),
        throwsA(isA<ConstraintRefusalException>()),
      );
      expect((await row(3)).isEmpty, isTrue);

      final added = await service.addRowWith(sheet.id, {
        debut.id: DateValue(2026, 12, 1),
        fin.id: DateValue(2026, 12, 5),
      });
      expect(added.id, (await row(3)).id);
    });

    test('Aujourdhui() lit l\'horloge du service', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Aujourdhui()', error),
      ]);

      expect(
        await service.enterText(
          await row(0),
          await column('Fin'),
          '06/12/2026',
        ),
        isA<RefusedByConstraint>(),
      );
      expect(
        await service.enterText(
          await row(0),
          await column('Fin'),
          '07/12/2026',
        ),
        isNull,
      );
    });

    test('sans moteur de formules, une condition ne refuse rien', () async {
      await constrain('Budget', [positive]);
      final withoutEngine = WorkbookService(store);

      expect(
        await withoutEngine.enterText(
          await row(0),
          await column('Budget'),
          '-5',
        ),
        isNull,
      );
    });
  });

  group('une condition qui lit une autre feuille', () {
    late Sheet team;

    Future<ColumnDef> teamColumn(String name) async =>
        (await store.columns.getColumns(team.id))
            .firstWhere((column) => column.name == name);

    Future<SheetRow> teamRow(int index) async =>
        (await store.rows.getRows(team.id))[index];

    /// Équipe: Camille (Design), Hugo (Développement). Responsable, in
    /// Tâches, points to Camille on row 1 and to Hugo on row 2.
    setUp(() async {
      team = await service.createSheet(
        name: 'Équipe',
        columnCount: 2,
        rowCount: 2,
      );
      final [name, pole] = await store.columns.getColumns(team.id);
      await store.columns.updateColumn(name.copyWith(name: 'Nom'));
      await store.columns.updateColumn(pole.copyWith(name: 'Pôle'));
      final people = await store.rows.getRows(team.id);
      for (final (index, (personName, poleName)) in const [
        ('Camille', 'Design'),
        ('Hugo', 'Développement'),
      ].indexed) {
        await store.rows.setCell(
          people[index].id,
          name.id,
          TextValue(personName),
        );
        await store.rows.setCell(
          people[index].id,
          pole.id,
          TextValue(poleName),
        );
      }
      final manager = await service.addColumn(sheet.id);
      await store.columns.updateColumn(
        manager.copyWith(
          name: 'Responsable',
          type: ColumnType.reference,
          reference: ReferenceConfig(targetSheetId: team.id),
        ),
      );
      await write(0, 'Responsable', ReferenceValue([people[0].id]));
      await write(1, 'Responsable', ReferenceValue([people[1].id]));
      service.history.clear();
    });

    test('la condition suit les changements de l\'autre feuille', () async {
      await constrain('Budget', [
        const ConstraintCondition(
          'Responsable.Pôle <> "Développement"',
          warning,
        ),
      ]);
      expect(await broken(0, 'Budget'), isEmpty);
      expect(await broken(1, 'Budget'), hasLength(1));

      await store.rows.setCell(
        (await teamRow(1)).id,
        (await teamColumn('Pôle')).id,
        const TextValue('Design'),
      );

      expect(await broken(1, 'Budget'), isEmpty);
    });

    test('une saisie est refusée d\'après l\'autre feuille', () async {
      await constrain('Budget', [
        const ConstraintCondition('Responsable.Pôle <> "Développement"', error),
      ]);

      expect(
        await service.enterText(await row(1), await column('Budget'), '100'),
        isA<RefusedByConstraint>(),
      );
      expect(
        await service.enterText(await row(0), await column('Budget'), '100'),
        isNull,
      );
    });

    test('dans l\'autre sens : une condition de l\'équipe compte les tâches '
        'qui la désignent', () async {
      await store.columns.updateColumn(
        (await teamColumn('Nom')).copyWith(
          constraints: const ColumnConstraints(
            conditions: [ConstraintCondition('Nombre(Tâches) <= 1', warning)],
          ),
        ),
      );
      Future<SheetConstraintViolations> teamViolations() async =>
          sheetConstraintViolations(
            await store.columns.getColumns(team.id),
            await store.rows.getRows(team.id),
            formulas: await formulas(team),
          );
      expect((await teamViolations()).isEmpty, isTrue);

      await write(2, 'Responsable', ReferenceValue([(await teamRow(1)).id]));

      final flagged = await teamViolations();
      expect(flagged.cells.single.$1, (
        (await teamRow(1)).id,
        (await teamColumn('Nom')).id,
      ));
    });

    test(
      'renommer la colonne ou la feuille citée réécrit la condition',
      () async {
        await constrain('Budget', [
          const ConstraintCondition(
            'Responsable.Pôle <> "Développement"',
            error,
          ),
        ]);
        await store.columns.updateColumn(
          (await teamColumn('Nom')).copyWith(
            constraints: const ColumnConstraints(
              conditions: [ConstraintCondition('Nombre(Tâches) <= 1', warning)],
            ),
          ),
        );

        await service.renameColumn(await teamColumn('Pôle'), 'Service');
        await service.renameSheet(sheet, 'Projets');

        expect(
          (await column('Budget')).constraints.conditions.single.formula,
          'Responsable.Service <> "Développement"',
        );
        expect(
          (await teamColumn('Nom')).constraints.conditions.single.formula,
          'Nombre(Projets) <= 1',
        );
        expect(await broken(1, 'Budget'), hasLength(1));
      },
    );
  });

  group('renommer une colonne', () {
    test('les conditions qui la citent prennent son nouveau nom, et '
        'calculent toujours', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Début', error, message: 'm'),
      ]);
      await constrain('Début', [
        const ConstraintCondition('Début >= Date(2026; 1; 1)', warning),
      ]);

      await service.renameColumn(await column('Début'), 'Date de début');

      expect((await column('Fin')).constraints.conditions, const [
        ConstraintCondition('Fin >= [Date de début]', error, message: 'm'),
      ]);
      expect((await column('Date de début')).constraints.conditions, const [
        ConstraintCondition('[Date de début] >= Date(2026; 1; 1)', warning),
      ]);
      expect(await broken(1, 'Fin'), hasLength(1));
    });

    test('le renommage et les conditions s\'annulent d\'un coup', () async {
      await constrain('Fin', [
        const ConstraintCondition('Fin >= Début', error),
      ]);
      await service.renameColumn(await column('Début'), 'Départ');

      await service.undo();

      expect(
        (await column('Fin')).constraints.conditions.single.formula,
        'Fin >= Début',
      );
    });
  });

  group('problème d\'une condition', () {
    test('une condition qui donne vrai ou faux n\'a pas de problème', () async {
      final sheetFormulas = await formulas();
      expect(conditionProblem('Fin >= Début', sheetFormulas), isNull);
      expect(conditionProblem('Terminé', sheetFormulas), isNull);
      expect(
        conditionProblem('Et(Terminé; Budget > 0)', sheetFormulas),
        isNull,
      );
    });

    test('une formule vide, illisible ou en erreur', () async {
      final sheetFormulas = await formulas();
      expect(
        conditionProblem('  ', sheetFormulas)?.error?.code,
        FormulaErrorCode.incomplete,
      );
      expect(
        conditionProblem('Fin >', sheetFormulas)?.error?.code,
        FormulaErrorCode.incomplete,
      );
      expect(
        conditionProblem('Plafond > 0', sheetFormulas)?.error,
        const FormulaError(FormulaErrorCode.unknownColumn, 'Plafond'),
      );
    });

    test('une formule qui donne autre chose que vrai ou faux', () async {
      final sheetFormulas = await formulas();
      expect(
        conditionProblem('Budget', sheetFormulas)?.unitGiven,
        FormulaUnit.number,
      );
      expect(
        conditionProblem('Fin', sheetFormulas)?.unitGiven,
        FormulaUnit.date,
      );
      expect(
        conditionProblem('Écart', sheetFormulas)?.unitGiven,
        FormulaUnit.duration,
      );
    });
  });
}
