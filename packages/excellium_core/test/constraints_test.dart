import 'dart:convert';

import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

/// The constraints that need no formula engine: the model, Obligatoire,
/// Unique, and how they are written to a file. The conditions are tested with
/// the engine, in `excellium_formula`.
void main() {
  const sheetId = SheetId('s1');
  const warning = ConstraintSeverity.warning;
  const error = ConstraintSeverity.error;

  ColumnDef column(
    String id, {
    ColumnType type = ColumnType.text,
    ColumnConstraints constraints = ColumnConstraints.none,
  }) => ColumnDef(
    id: ColumnId(id),
    sheetId: sheetId,
    position: 0,
    name: id,
    type: type,
    constraints: constraints,
  );

  SheetRow row(int position, Map<String, CellValue> cells) => SheetRow(
    id: RowId('r$position'),
    sheetId: sheetId,
    position: position,
    cells: {
      for (final MapEntry(:key, :value) in cells.entries) ColumnId(key): value,
    },
  );

  group('modèle', () {
    const condition = ConstraintCondition(
      'Fin >= Début',
      error,
      message: 'La fin suit le début.',
    );

    test('sans contrainte, rien n\'est compté', () {
      expect(ColumnConstraints.none.isEmpty, isTrue);
      expect(ColumnConstraints.none.count, 0);
    });

    test('chaque contrainte et chaque condition comptent pour une', () {
      final constraints =
          const ColumnConstraints(
            notEmpty: warning,
            unique: error,
          ).withConditions([
            condition,
            const ConstraintCondition('Fin > 0', error),
          ]);

      expect(constraints.isEmpty, isFalse);
      expect(constraints.count, 4);
      expect(const ColumnConstraints(conditions: [condition]).isEmpty, isFalse);
    });

    test('changer une contrainte garde les autres', () {
      final constraints = const ColumnConstraints(
        notEmpty: warning,
        unique: error,
        conditions: [condition],
      );

      expect(
        constraints.withNotEmpty(null),
        const ColumnConstraints(unique: error, conditions: [condition]),
      );
      expect(
        constraints.withUnique(warning),
        const ColumnConstraints(
          notEmpty: warning,
          unique: warning,
          conditions: [condition],
        ),
      );
      expect(
        constraints.withConditions(const []),
        const ColumnConstraints(notEmpty: warning, unique: error),
      );
    });

    test('deux contraintes sont égales si leurs conditions le sont, dans le '
        'même ordre', () {
      const other = ConstraintCondition('Fin > 0', warning);
      expect(
        const ColumnConstraints(conditions: [condition, other]),
        const ColumnConstraints(conditions: [condition, other]),
      );
      expect(
        const ColumnConstraints(conditions: [condition, other]),
        isNot(const ColumnConstraints(conditions: [other, condition])),
      );
      expect(
        const ColumnConstraints(conditions: [condition, other]).hashCode,
        const ColumnConstraints(conditions: [condition, other]).hashCode,
      );
    });

    test('une condition se distingue par sa formule, son niveau et son '
        'message', () {
      expect(
        condition,
        const ConstraintCondition(
          'Fin >= Début',
          error,
          message: 'La fin suit le début.',
        ),
      );
      expect(
        condition,
        isNot(const ConstraintCondition('Fin >= Début', error)),
      );
      expect(condition.withSeverity(warning).severity, warning);
      expect(condition.withSeverity(warning).message, condition.message);
      expect(condition.withSeverity(warning).formula, condition.formula);
    });

    test('la liste des conditions ne se modifie pas en place', () {
      final constraints = ColumnConstraints.none.withConditions([condition]);
      expect(
        () => constraints.conditions.add(condition),
        throwsUnsupportedError,
      );
    });

    test('réécrire les formules touche chaque condition, et garde leur niveau '
        'et leur message', () {
      final rewritten =
          const ColumnConstraints(
            notEmpty: error,
            conditions: [condition, ConstraintCondition('Début > 0', warning)],
          ).withFormulasRewritten(
            (formula) => formula.replaceAll('Début', 'Départ'),
          );

      expect(rewritten.notEmpty, error);
      expect(rewritten.conditions, const [
        ConstraintCondition(
          'Fin >= Départ',
          error,
          message: 'La fin suit le début.',
        ),
        ConstraintCondition('Départ > 0', warning),
      ]);
    });

    test('une colonne Formule n\'a pas de contrainte, une colonne Booléen pas '
        'd\'unicité', () {
      expect(ColumnType.formula.acceptsConstraints, isFalse);
      expect(ColumnType.formula.acceptsUniqueConstraint, isFalse);
      expect(ColumnType.boolean.acceptsConstraints, isTrue);
      expect(ColumnType.boolean.acceptsUniqueConstraint, isFalse);
      for (final type in ColumnType.values) {
        if (type == ColumnType.formula || type == ColumnType.boolean) continue;
        expect(type.acceptsUniqueConstraint, isTrue, reason: type.name);
      }
    });

    test('ce qui peut refuser une valeur', () {
      expect(ColumnConstraints.none.refusesAnything, isFalse);
      expect(
        const ColumnConstraints(
          notEmpty: warning,
          unique: warning,
          conditions: [ConstraintCondition('A > 0', warning)],
        ).refusesAnything,
        isFalse,
      );
      expect(const ColumnConstraints(notEmpty: error).refusesAnything, isTrue);
      expect(
        const ColumnConstraints(unique: error).needsSheetRowsToRefuse,
        isTrue,
      );
      const byCondition = ColumnConstraints(
        conditions: [ConstraintCondition('A > 0', error)],
      );
      expect(byCondition.refusesAnything, isTrue);
      expect(byCondition.refusesByCondition, isTrue);
      expect(byCondition.needsSheetRowsToRefuse, isTrue);
      expect(
        const ColumnConstraints(notEmpty: error).needsSheetRowsToRefuse,
        isFalse,
      );
    });
  });

  group('cellules en défaut', () {
    test('une cellule obligatoire vide est signalée dans une ligne remplie, '
        'pas dans une ligne entièrement vide', () {
      final tache = column(
        'Tâche',
        constraints: const ColumnConstraints(notEmpty: warning),
      );
      final budget = column('Budget', type: ColumnType.number);
      final rows = [
        row(0, {'Tâche': const TextValue('Maquette')}),
        row(1, {'Budget': const NumberValue(850)}),
        row(2, {}),
      ];

      final violations = sheetConstraintViolations([tache, budget], rows);

      expect(violations.cells.map((cell) => cell.$1), [
        (const RowId('r1'), const ColumnId('Tâche')),
      ]);
      expect(violations.of(const RowId('r1'), const ColumnId('Tâche')), [
        ConstraintViolation(
          column: tache,
          kind: ConstraintKind.notEmpty,
          severity: warning,
        ),
      ]);
      expect(
        violations.of(const RowId('r2'), const ColumnId('Tâche')),
        isEmpty,
      );
    });

    test('deux textes qui ne diffèrent que par leurs majuscules ou leurs '
        'espaces sont des doublons, chacun pointant l\'autre', () {
      final nom = column(
        'Nom',
        constraints: const ColumnConstraints(unique: error),
      );
      final rows = [
        row(0, {'Nom': const TextValue('Camille')}),
        row(1, {'Nom': const TextValue('Hugo')}),
        row(2, {'Nom': const TextValue('  camille ')}),
      ];

      final violations = sheetConstraintViolations([nom], rows);

      expect(violations.cells, hasLength(2));
      final first = violations.of(const RowId('r0'), const ColumnId('Nom'));
      final third = violations.of(const RowId('r2'), const ColumnId('Nom'));
      expect(first.single.kind, ConstraintKind.unique);
      expect(first.single.rowWithSameValue?.id, const RowId('r2'));
      expect(third.single.rowWithSameValue?.id, const RowId('r0'));
      expect(violations.of(const RowId('r1'), const ColumnId('Nom')), isEmpty);
    });

    test('des nombres égaux sont des doublons ; des cellules vides non', () {
      final budget = column(
        'Budget',
        type: ColumnType.number,
        constraints: const ColumnConstraints(unique: warning),
      );
      final autre = column('Autre');
      final rows = [
        row(0, {'Budget': const NumberValue(10)}),
        row(1, {'Budget': const NumberValue(10)}),
        row(2, {'Autre': const TextValue('x')}),
        row(3, {'Autre': const TextValue('y')}),
      ];

      final violations = sheetConstraintViolations([budget, autre], rows);

      expect(violations.cells.map((cell) => cell.$1.$1), [
        const RowId('r0'),
        const RowId('r1'),
      ]);
    });

    test('l\'unicité ne s\'applique pas à une colonne Booléen, ni rien à une '
        'colonne Formule', () {
      final valide = column(
        'Validé',
        type: ColumnType.boolean,
        constraints: const ColumnConstraints(unique: error),
      );
      final total = column(
        'Total',
        type: ColumnType.formula,
        constraints: const ColumnConstraints(notEmpty: error),
      );
      final rows = [
        row(0, {'Validé': const BoolValue(true)}),
        row(1, {'Validé': const BoolValue(true)}),
      ];

      expect(sheetConstraintViolations([valide, total], rows).isEmpty, isTrue);
    });

    test('sans moteur de formules, une condition ne signale rien', () {
      final budget = column(
        'Budget',
        type: ColumnType.number,
        constraints: const ColumnConstraints(
          conditions: [ConstraintCondition('Budget > 0', error)],
        ),
      );

      expect(
        sheetConstraintViolations(
          [budget],
          [
            row(0, {'Budget': const NumberValue(-1)}),
          ],
        ).isEmpty,
        isTrue,
      );
    });

    test('le niveau le plus grave d\'une cellule, et le compte par niveau', () {
      final tache = column(
        'Tâche',
        constraints: const ColumnConstraints(notEmpty: warning),
      );
      final code = column(
        'Code',
        constraints: const ColumnConstraints(notEmpty: error, unique: warning),
      );
      final rows = [
        row(0, {'Tâche': const TextValue('a'), 'Code': const TextValue('X')}),
        row(1, {'Tâche': const TextValue('b'), 'Code': const TextValue('x')}),
        row(2, {'Tâche': const TextValue('c')}),
        row(3, {'Code': const TextValue('Y')}),
      ];

      final violations = sheetConstraintViolations([tache, code], rows);

      expect(violations.countOfCellsWhoseWorstIs(warning), 3);
      expect(violations.countOfCellsWhoseWorstIs(error), 1);
      expect(worstSeverity(const []), isNull);
      expect(
        worstSeverity(violations.of(const RowId('r2'), const ColumnId('Code'))),
        error,
      );
      expect(SheetConstraintViolations.none.isEmpty, isTrue);
    });
  });

  group('valeur refusée', () {
    test('un avertissement ne refuse rien', () {
      final tache = column(
        'Tâche',
        constraints: const ColumnConstraints(
          notEmpty: warning,
          unique: warning,
        ),
      );
      final filled = row(0, {
        'Tâche': const TextValue('a'),
        'B': const TextValue('b'),
      });

      expect(constraintRefusingValue(tache, filled, null), isNull);
      expect(
        constraintRefusingValue(
          tache,
          row(1, {}),
          const TextValue('a'),
          sheetRows: [filled],
        ),
        isNull,
      );
    });

    test('vider une cellule obligatoire est refusé, sauf si la ligne devient '
        'vide', () {
      final tache = column(
        'Tâche',
        constraints: const ColumnConstraints(notEmpty: error),
      );

      final refused = constraintRefusingValue(
        tache,
        row(0, {'Tâche': const TextValue('a'), 'B': const TextValue('b')}),
        null,
      );
      expect(refused?.kind, ConstraintKind.notEmpty);
      expect(refused?.severity, error);
      expect(
        constraintRefusingValue(
          tache,
          row(0, {'Tâche': const TextValue('a')}),
          null,
        ),
        isNull,
      );
    });

    test('un doublon est refusé ; la valeur que la ligne avait déjà ne compte '
        'pas', () {
      final nom = column(
        'Nom',
        constraints: const ColumnConstraints(unique: error),
      );
      final camille = row(0, {'Nom': const TextValue('Camille')});
      final hugo = row(1, {'Nom': const TextValue('Hugo')});

      final refused = constraintRefusingValue(
        nom,
        hugo,
        const TextValue('CAMILLE'),
        sheetRows: [camille, hugo],
      );
      expect(refused?.kind, ConstraintKind.unique);
      expect(refused?.rowWithSameValue?.id, camille.id);
      expect(
        constraintRefusingValue(
          nom,
          camille,
          const TextValue('camille'),
          sheetRows: [camille, hugo],
        ),
        isNull,
      );
    });

    test('une colonne Formule ne refuse rien', () {
      final total = column(
        'Total',
        type: ColumnType.formula,
        constraints: const ColumnConstraints(notEmpty: error),
      );
      expect(
        constraintRefusingValue(
          total,
          row(0, {'B': const TextValue('b')}),
          null,
        ),
        isNull,
      );
    });
  });

  group('écritures du service', () {
    late InMemoryStore store;
    late WorkbookService service;
    late Sheet sheet;
    late ColumnDef nom;
    late List<SheetRow> rows;

    setUp(() async {
      store = InMemoryStore();
      service = WorkbookService(store);
      sheet = await service.createSheet(
        name: 'Équipe',
        columnCount: 2,
        rowCount: 3,
      );
      final [first, second] = await store.columns.getColumns(sheet.id);
      await service.renameColumn(first, 'Nom');
      await service.renameColumn(second, 'Pôle');
      rows = await store.rows.getRows(sheet.id);
      nom = (await store.columns.getColumns(sheet.id)).first;
      await store.rows.setCell(rows[0].id, nom.id, const TextValue('Camille'));
      await store.rows.setCell(rows[1].id, nom.id, const TextValue('Hugo'));
      // Row 0 holds another value: clearing its name leaves it filled.
      await store.rows.setCell(
        rows[0].id,
        second.id,
        const TextValue('Design'),
      );
      await service.setColumnConstraints(
        nom,
        const ColumnConstraints(notEmpty: error, unique: error),
      );
      nom = (await store.columns.getColumns(sheet.id)).first;
      rows = await store.rows.getRows(sheet.id);
      service.history.clear();
    });

    tearDown(() => store.close());

    Future<CellValue?> nameIn(int index) async =>
        (await store.rows.getRows(sheet.id))[index][nom.id];

    test('une saisie refusée rend sa raison, et rien n\'est écrit', () async {
      final refusal = await service.enterText(rows[1], nom, 'camille');

      expect(refusal, isA<RefusedByConstraint>());
      final violation = (refusal! as RefusedByConstraint).violation;
      expect(violation.kind, ConstraintKind.unique);
      expect(violation.rowWithSameValue?.id, rows[0].id);
      expect(await nameIn(1), const TextValue('Hugo'));
      expect(service.history.canUndo, isFalse);
    });

    test('une saisie acceptée est écrite', () async {
      expect(await service.enterText(rows[1], nom, 'Inès'), isNull);
      expect(await nameIn(1), const TextValue('Inès'));
    });

    test('une saisie illisible n\'est pas confondue avec un refus', () async {
      final number = (await store.columns.getColumns(sheet.id))[1];
      await service.changeColumnType(number, ColumnType.number);
      final refusal = await service.enterText(
        rows[0],
        (await store.columns.getColumns(sheet.id))[1],
        'douze',
      );
      expect(refusal, isA<UnreadableCellInput>());
    });

    test(
      'setValues et setValue lèvent une exception, sans rien écrire',
      () async {
        await expectLater(
          service.setValues(rows[0], {nom: null}),
          throwsA(
            isA<ConstraintRefusalException>().having(
              (refusal) => refusal.violation.kind,
              'kind',
              ConstraintKind.notEmpty,
            ),
          ),
        );
        await expectLater(
          service.setValue(rows[1], nom, const TextValue('Camille')),
          throwsA(isA<ConstraintRefusalException>()),
        );
        expect(await nameIn(0), const TextValue('Camille'));
        expect(await nameIn(1), const TextValue('Hugo'));
      },
    );

    test(
      'une ligne créée avec une valeur refusée n\'est pas ajoutée',
      () async {
        final before = await store.rows.getRows(sheet.id);
        await expectLater(
          service.addRowWith(sheet.id, {nom.id: const TextValue('HUGO')}),
          throwsA(
            isA<ConstraintRefusalException>().having(
              (refusal) => refusal.row[nom.id],
              'row',
              const TextValue('HUGO'),
            ),
          ),
        );
        expect(await store.rows.getRows(sheet.id), before);
      },
    );

    test('remplir la première case d\'une ligne neuve n\'est pas refusé parce '
        'qu\'une autre case obligatoire est vide', () async {
      final pole = (await store.columns.getColumns(sheet.id))[1];
      await service.setColumnConstraints(
        pole,
        const ColumnConstraints(notEmpty: error),
      );
      expect(await service.enterText(rows[2], nom, 'Inès'), isNull);
      expect(await nameIn(2), const TextValue('Inès'));
    });

    test('les valeurs déjà là restent quand une contrainte est posée, '
        'signalées', () async {
      await service.setColumnConstraints(nom, ColumnConstraints.none);
      await store.rows.setCell(rows[2].id, nom.id, const TextValue('hugo'));
      await service.setColumnConstraints(
        nom,
        const ColumnConstraints(unique: error),
      );

      expect(await nameIn(2), const TextValue('hugo'));
      final violations = sheetConstraintViolations(
        await store.columns.getColumns(sheet.id),
        await store.rows.getRows(sheet.id),
      );
      expect(violations.cells, hasLength(2));
    });

    test('poser des contraintes s\'annule et se rétablit', () async {
      final next = const ColumnConstraints(
        notEmpty: warning,
        conditions: [ConstraintCondition('Nom <> 0', error, message: 'm')],
      );
      await service.setColumnConstraints(nom, next);
      Future<ColumnConstraints> stored() async =>
          (await store.columns.getColumns(sheet.id)).first.constraints;

      expect(await stored(), next);
      await service.undo();
      expect(
        await stored(),
        const ColumnConstraints(notEmpty: error, unique: error),
      );
      await service.redo();
      expect(await stored(), next);
    });

    test('des changements lancés l\'un après l\'autre, sans attendre, '
        's\'additionnent', () async {
      const condition = ConstraintCondition('Nom <> "x"', warning);
      await Future.wait([
        service.updateColumnConstraints(
          nom,
          (stored) => stored.withConditions(const [condition]),
        ),
        service.updateColumnConstraints(
          nom,
          (stored) => stored.withNotEmpty(warning),
        ),
      ]);

      expect(
        (await store.columns.getColumns(sheet.id)).first.constraints,
        const ColumnConstraints(
          notEmpty: warning,
          unique: error,
          conditions: [condition],
        ),
      );
    });

    test('changer le type d\'une colonne garde ses contraintes', () async {
      await service.setColumnConstraints(
        nom,
        const ColumnConstraints(
          unique: error,
          conditions: [ConstraintCondition('Nom > 0', warning)],
        ),
      );
      await service.changeColumnType(nom, ColumnType.boolean);

      final changed = (await store.columns.getColumns(sheet.id)).first;
      expect(changed.constraints.unique, error);
      expect(changed.constraints.conditions, hasLength(1));
      // Kept, though a Boolean column has no unique constraint: it comes back
      // with a type that has one.
      await service.changeColumnType(changed, ColumnType.text);
      expect(
        (await store.columns.getColumns(sheet.id)).first.constraints.unique,
        error,
      );
    });
  });

  group('fichier', () {
    const constraints = ColumnConstraints(
      notEmpty: error,
      unique: warning,
      conditions: [
        ConstraintCondition(
          'Fin >= Début',
          error,
          message: 'La fin suit le début.',
        ),
        ConstraintCondition('Fin <= Aujourdhui() + 30', warning),
      ],
    );

    WorkbookContent content(ColumnConstraints constraints) => WorkbookContent([
      SheetContent(
        sheet: const Sheet(id: sheetId, name: 'Tâches', position: 0),
        columns: [
          ColumnDef(
            id: const ColumnId('c1'),
            sheetId: sheetId,
            position: 0,
            name: 'Fin',
            type: ColumnType.date,
            constraints: constraints,
          ),
        ],
        rows: const [],
      ),
    ]);

    Map<String, Object?> writtenColumn(WorkbookContent content) {
      final file = jsonDecode(encodeWorkbookJson(content)) as Map;
      final sheet = (file['sheets'] as List).single as Map;
      return ((sheet['columns'] as List).single as Map).cast();
    }

    WorkbookContent read(Object? constraints) => decodeWorkbookJson(
      jsonEncode({
        'format': 'excellium',
        'version': 1,
        'sheets': [
          {
            'id': 's1',
            'name': 'Tâches',
            'columns': [
              {'id': 'c1', 'type': 'date', 'constraints': constraints},
            ],
          },
        ],
      }),
    );

    test('les contraintes sont écrites sur leur colonne, et relues à '
        'l\'identique', () {
      expect(writtenColumn(content(constraints))['constraints'], {
        'notEmpty': 'error',
        'unique': 'warning',
        'conditions': [
          {
            'formula': 'Fin >= Début',
            'severity': 'error',
            'message': 'La fin suit le début.',
          },
          {'formula': 'Fin <= Aujourdhui() + 30', 'severity': 'warning'},
        ],
      });
      expect(
        decodeWorkbookJson(encodeWorkbookJson(content(constraints))),
        content(constraints),
      );
    });

    test('une colonne sans contrainte n\'en écrit pas', () {
      expect(
        writtenColumn(content(ColumnConstraints.none)),
        isNot(contains('constraints')),
      );
    });

    test('le minimum et le maximum d\'un fichier plus ancien sont laissés de '
        'côté', () {
      final column = read({
        'notEmpty': 'warning',
        'minimum': {
          'value': {'type': 'number', 'value': 0},
          'severity': 'error',
        },
        'maximum': {'formula': 'Budget', 'severity': 'error'},
      }).sheets.single.columns.single;

      expect(
        column.constraints,
        const ColumnConstraints(notEmpty: ConstraintSeverity.warning),
      );
    });

    test('une condition illisible est laissée de côté, pas les autres', () {
      final column = read({
        'unique': 'jamais',
        'conditions': [
          {'formula': 'Fin > 0', 'severity': 'error', 'message': '  m  '},
          {'formula': 'Fin > 1'},
          {'formula': '   ', 'severity': 'warning'},
          {'severity': 'warning'},
          {'formula': 'Fin > 2', 'severity': 'warning', 'message': 3},
          'pas une condition',
        ],
      }).sheets.single.columns.single;

      expect(
        column.constraints,
        const ColumnConstraints(
          conditions: [
            ConstraintCondition('Fin > 0', error, message: 'm'),
            ConstraintCondition('Fin > 2', warning),
          ],
        ),
      );
    });

    test('des contraintes qui ne sont pas un objet sont ignorées', () {
      expect(
        read('obligatoire').sheets.single.columns.single.constraints,
        ColumnConstraints.none,
      );
      expect(
        read({'conditions': 'Fin > 0'})
            .sheets
            .single
            .columns
            .single
            .constraints,
        ColumnConstraints.none,
      );
    });
  });
}
