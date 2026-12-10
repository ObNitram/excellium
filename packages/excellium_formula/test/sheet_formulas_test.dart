import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:test/test.dart';

/// The engine plugged into the sheet model, through `SheetFormulas`.
void main() {
  const sheetId = SheetId('s');
  final engine = ExcelliumFormulaEngine();

  var nextColumn = 0;
  ColumnDef col(String name, ColumnType type, {String formula = ''}) =>
      ColumnDef(
        id: ColumnId(name),
        sheetId: sheetId,
        position: nextColumn++,
        name: name,
        type: type,
        formula: formula,
      );

  SheetRow row(int position, Map<String, CellValue> cells) => SheetRow(
    id: RowId('r$position'),
    sheetId: sheetId,
    position: position,
    cells: {
      for (final entry in cells.entries) ColumnId(entry.key): entry.value,
    },
  );

  late List<ColumnDef> columns;
  late List<SheetRow> rows;

  SheetFormulas formulas([List<ColumnDef> extra = const []]) => SheetFormulas(
    engine: engine,
    now: DateTime(2026, 12, 7),
    columns: [...columns, ...extra],
    rows: rows,
  );

  setUp(() {
    nextColumn = 0;
    columns = [
      col('Tâche', ColumnType.text),
      col('Budget', ColumnType.number),
      col('Statut', ColumnType.singleCategory).copyWith(
        categories: const [
          Category.identifiedByItsName('À faire'),
          Category.identifiedByItsName('En cours'),
        ],
      ),
      col('Validé', ColumnType.boolean),
      col('Échéance', ColumnType.date),
      col('Durée', ColumnType.duration),
      col('Avancement', ColumnType.percent),
    ];
    rows = [
      row(0, {
        'Tâche': const TextValue('Maquette'),
        'Budget': const NumberValue(1200),
        'Statut': CategoryValue.single('En cours'),
        'Validé': const BoolValue(true),
        'Échéance': DateValue(2026, 12, 4),
        'Durée': const DurationValue(Duration(hours: 6, minutes: 30)),
        'Avancement': const NumberValue(60),
      }),
      row(1, {
        'Tâche': const TextValue('Import'),
        'Budget': const NumberValue(850),
        'Statut': CategoryValue.single('À faire'),
        'Échéance': DateValue(2026, 11, 20),
        'Durée': const DurationValue(Duration(hours: 4)),
        'Avancement': const NumberValue(0),
      }),
      row(2, {
        'Tâche': const TextValue('Atelier'),
        'Budget': const NumberValue(600),
        'Statut': CategoryValue.single('En cours'),
        'Validé': const BoolValue(true),
        'Avancement': const NumberValue(100),
      }),
      // Entirely empty row: it takes part in no calculation.
      row(3, const {}),
    ];
  });

  group('colonne Formule', () {
    test('une valeur par ligne renseignée', () {
      final reste = col(
        'Reste',
        ColumnType.formula,
        formula: 'Budget × (1 - Avancement)',
      );
      final values = formulas([reste]).column(reste.id);

      expect(values.error, isNull);
      expect(values.values, {
        const RowId('r0'): 480,
        const RowId('r1'): 850,
        const RowId('r2'): 0,
      });
    });

    test('une fonction de colonne vaut pour chaque ligne', () {
      final part = col(
        'Part',
        ColumnType.formula,
        formula: 'Arrondi(Budget / Somme(Budget) * 100; 1)',
      );
      final values = formulas([part]).column(part.id);

      expect(values.values[const RowId('r0')], 45.3);
      expect(values.values.containsKey(const RowId('r3')), isFalse);
    });

    test('une formule peut citer une autre colonne Formule', () {
      final reste = col(
        'Reste',
        ColumnType.formula,
        formula: 'Budget * (1 - Avancement)',
      );
      final double_ = col('Double', ColumnType.formula, formula: 'Reste * 2');
      final sheet = formulas([reste, double_]);

      expect(sheet.column(double_.id).values[const RowId('r0')], 960);
      expect(sheet.valueAt(double_, rows[1]), 1700);
    });

    test('une formule qui dépend d\'elle-même est une erreur', () {
      final a = col('A1', ColumnType.formula, formula: 'B1 + 1');
      final b = col('B1', ColumnType.formula, formula: 'A1 + 1');
      final self = col('Boucle', ColumnType.formula, formula: 'Boucle + 1');
      final sheet = formulas([a, b, self]);

      expect(sheet.column(self.id).error?.code, FormulaErrorCode.cyclic);
      expect(sheet.column(a.id).error, isNotNull);
      expect(sheet.column(b.id).error, isNotNull);
    });

    test('une formule en erreur casse celles qui la citent', () {
      final broken = col('Cassée', ColumnType.formula, formula: 'Budget +');
      final next = col('Suite', ColumnType.formula, formula: 'Cassée * 2');
      final sheet = formulas([broken, next]);

      expect(sheet.column(broken.id).error?.code, FormulaErrorCode.incomplete);
      expect(
        sheet.column(next.id).error,
        const FormulaError(FormulaErrorCode.brokenColumn, 'Cassée'),
      );
    });

    test('une formule vide ne donne ni valeur ni erreur', () {
      final empty = col('Vide', ColumnType.formula);
      final values = formulas([empty]).column(empty.id);

      expect(values.error, isNull);
      expect(values.values, isEmpty);
    });

    test('des colonnes de natures différentes sont refusées ensemble', () {
      final mixed = col(
        'Mélange',
        ColumnType.formula,
        formula: 'Somme(Budget; Durée)',
      );

      expect(
        formulas([mixed]).column(mixed.id).error?.code,
        FormulaErrorCode.mixedNatures,
      );
    });

    test('l\'unité suit le calcul', () {
      final total = col('Temps', ColumnType.formula, formula: 'Durée + Durée');

      expect(formulas([total]).column(total.id).unit, FormulaUnit.duration);
    });

    test('une formule peut donner du texte, ligne à ligne ou pour toute la '
        'colonne', () {
      final label = col(
        'Libellé',
        ColumnType.formula,
        formula: 'Tâche & " (" & Statut & ")"',
      );
      final all = col(
        'Toutes',
        ColumnType.formula,
        formula: 'Joindre.Texte(", "; Vrai; Tâche)',
      );
      final sheet = formulas([label, all]);

      final values = sheet.column(label.id);
      expect(values.unit, FormulaUnit.text);
      expect(values.values, isEmpty);
      expect(values.texts, {
        const RowId('r0'): 'Maquette (En cours)',
        const RowId('r1'): 'Import (À faire)',
        const RowId('r2'): 'Atelier (En cours)',
      });
      expect(
        sheet.column(all.id).texts[const RowId('r1')],
        'Maquette, Import, Atelier',
      );
      expect(
        sheet.cellAt(label, rows[0]),
        const TextValue('Maquette (En cours)'),
      );
      expect(sheet.cellAt(label, rows[3]), isNull);
      expect(sheet.cellAt(columns[1], rows[0]), const NumberValue(1200));
      expect(columnTypeOfFormulaResult(values.unit), ColumnType.text);
    });

    test('une formule peut citer une colonne Formule qui donne du texte', () {
      final code = col(
        'Code',
        ColumnType.formula,
        formula: 'Majuscule(Gauche(Tâche; 3))',
      );
      final tag = col(
        'Étiquette',
        ColumnType.formula,
        formula: 'Code & "-" & Budget',
      );
      final checked = col(
        'Vérifié',
        ColumnType.formula,
        formula: 'Code = "maq"',
      );
      final broken = col('Calcul', ColumnType.formula, formula: 'Code + 1');
      final sheet = formulas([code, tag, checked, broken]);

      expect(sheet.cellAt(tag, rows[0]), const TextValue('MAQ-1200'));
      expect(sheet.cellAt(checked, rows[0]), const BoolValue(true));
      expect(sheet.cellAt(checked, rows[1]), const BoolValue(false));
      expect(
        sheet.column(broken.id).error,
        const FormulaError(FormulaErrorCode.notNumeric, 'Code'),
      );
    });
  });

  group('types de colonne', () {
    test('durées en heures, dates comparables, booléens comptés', () {
      final sheet = formulas();

      expect((sheet.evaluate('Somme(Durée)') as FormulaScalar).value, 10.5);
      final min = sheet.evaluate('Min(Échéance)') as FormulaScalar;
      expect(
        formulaAsCell(min.value, min.unit)?.value,
        DateValue(2026, 11, 20),
      );
      expect((sheet.evaluate('Nombre(Validé)') as FormulaScalar).value, 2);
      expect((sheet.evaluate('Nombre(Statut)') as FormulaScalar).value, 3);
      expect((sheet.evaluate('Nombre(Tâche)') as FormulaScalar).value, 3);
    });

    test('une quantité se calcule comme un nombre, dans l\'unité de sa '
        'colonne', () {
      final sheet = SheetFormulas(
        engine: engine,
        now: DateTime(2026, 12, 7),
        columns: [
          const ColumnDef(
            id: ColumnId('Distance'),
            sheetId: sheetId,
            position: 0,
            name: 'Distance',
            type: ColumnType.quantity,
            quantityUnit: QuantityUnit.kilometer,
          ),
        ],
        rows: [
          row(0, {'Distance': const NumberValue(3)}),
          row(1, {'Distance': const NumberValue(0.5)}),
        ],
      );

      final sum = sheet.evaluate('Somme(Distance)') as FormulaScalar;
      expect(sum.value, 3.5);
      expect(sum.unit, FormulaUnit.number);
    });

    test('un événement se compte, comme un texte, sans se calculer', () {
      final sheet = SheetFormulas(
        engine: engine,
        now: DateTime(2026, 12, 7),
        columns: [
          const ColumnDef(
            id: ColumnId('Atelier'),
            sheetId: sheetId,
            position: 0,
            name: 'Atelier',
            type: ColumnType.event,
          ),
        ],
        rows: [
          row(0, {
            'Atelier': EventValue.allDay(
              DateValue(2026, 12, 4),
              DateValue(2026, 12, 6),
            ),
          }),
          row(1, {
            'Atelier': EventValue.timed(
              DateTime(2026, 12, 8, 9),
              DateTime(2026, 12, 8, 11),
            ),
          }),
          row(2, const {}),
        ],
      );

      expect((sheet.evaluate('Nombre(Atelier)') as FormulaScalar).value, 2);
      expect(sheet.evaluate('Somme(Atelier)'), isA<FormulaFailure>());
    });

    test('une colonne sans nom se cite par sa lettre', () {
      final sheet = SheetFormulas(
        engine: engine,
        now: DateTime(2026, 12, 7),
        columns: [
          const ColumnDef(
            id: ColumnId('x'),
            sheetId: sheetId,
            position: 0,
            type: ColumnType.number,
          ),
        ],
        rows: [
          row(0, {'x': const NumberValue(4)}),
          row(1, {'x': const NumberValue(6)}),
        ],
      );

      expect((sheet.evaluate('Somme(A)') as FormulaScalar).value, 10);
    });
  });

  group('case de calcul', () {
    test('vide, texte ou calcul', () {
      final sheet = formulas();

      expect(sheet.calcCell('  '), isA<CalcBlank>());
      expect((sheet.calcCell('Total') as CalcText).text, 'Total');
      final result = sheet.calcCell('=Somme(Budget)') as CalcResult;
      expect((result.outcome as FormulaScalar).value, 2650);
    });

    test('un calcul peut donner du texte', () {
      final result = formulas().calcCell(
        '=Joindre.Texte(" / "; Vrai; Statut)',
      ) as CalcResult;

      expect(
        (result.outcome as FormulaTextScalar).text,
        'En cours / À faire / En cours',
      );
      final distinct =
          formulas().calcCell('=Nombre.Distinct(Statut)') as CalcResult;
      expect((distinct.outcome as FormulaScalar).value, 2);
    });

    test('« = » seul est un calcul incomplet', () {
      final result = formulas().calcCell('=') as CalcResult;

      expect(
        (result.outcome as FormulaFailure).error.code,
        FormulaErrorCode.incomplete,
      );
    });

    test('un calcul limité à certaines lignes ne voit qu\'elles', () {
      final reste = col(
        'Reste',
        ColumnType.formula,
        formula: 'Budget * (1 - Avancement)',
      );
      final sheet = formulas([reste]);
      final enCours = [rows[0], rows[2]];

      final sum = sheet.calcCell('=Somme(Budget)', rows: enCours) as CalcResult;
      expect((sum.outcome as FormulaScalar).value, 1800);
      final rest = sheet.calcCell('=Somme(Reste)', rows: enCours) as CalcResult;
      expect((rest.outcome as FormulaScalar).value, 480);
      final count =
          sheet.calcCell('=Nombre(Tâche)', rows: const []) as CalcResult;
      expect((count.outcome as FormulaScalar).value, 0);
    });
  });

  group('affichage d\'un résultat', () {
    test('nombre arrondi à deux décimales, durée à la minute', () {
      expect(
        formulaAsCell(184.6153, FormulaUnit.number)?.value,
        const NumberValue(184.62),
      );
      expect(
        formulaAsCell(50.833, FormulaUnit.percent)?.type,
        ColumnType.percent,
      );
      expect(
        formulaAsCell(1.75, FormulaUnit.duration)?.value,
        const DurationValue(Duration(hours: 1, minutes: 45)),
      );
      expect(formulaAsCell(null, FormulaUnit.number), isNull);
      expect(formulaAsCell(double.nan, FormulaUnit.number), isNull);
    });

    test('une valeur qui entre dans un texte s\'écrit comme sa case', () {
      expect(formulaValueAsText(1200.5, FormulaUnit.number), '1200,5');
      expect(formulaValueAsText(60, FormulaUnit.percent), '60 %');
      expect(formulaValueAsText(1.5, FormulaUnit.duration), '1 h 30 min');
      expect(formulaValueAsText(1, FormulaUnit.boolean), 'Vrai');
      expect(formulaValueAsText(0, FormulaUnit.boolean), 'Faux');
      final day =
          DateTime.utc(2026, 12, 4).millisecondsSinceEpoch /
          Duration.millisecondsPerDay;
      expect(formulaValueAsText(day, FormulaUnit.date), '04/12/2026');
      expect(formulaValueAsText(null, FormulaUnit.number), isNull);
    });
  });
}
