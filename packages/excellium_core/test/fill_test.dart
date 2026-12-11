import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

/// What the fill handle writes: the series it goes on with, and how the values
/// land in other rows or other columns.
void main() {
  const sheetId = SheetId('s1');
  const people = SheetId('people');
  const projects = SheetId('projects');

  ColumnDef column(
    String id, {
    ColumnType type = ColumnType.text,
    QuantityUnit? quantityUnit,
    ReferenceConfig? reference,
  }) => ColumnDef(
    id: ColumnId(id),
    sheetId: sheetId,
    position: 0,
    name: id,
    type: type,
    quantityUnit: quantityUnit,
    reference: reference,
  );

  SheetRow row(int position, [Map<String, CellValue> cells = const {}]) =>
      SheetRow(
        id: RowId('r$position'),
        sheetId: sheetId,
        position: position,
        cells: {
          for (final MapEntry(:key, :value) in cells.entries)
            ColumnId(key): value,
        },
      );

  Map<String, CellValue?> byColumnId(Map<ColumnDef, CellValue?> values) => {
    for (final MapEntry(key: column, :value) in values.entries)
      '${column.id}': value,
  };

  group('filledValue', () {
    test('des textes sont répétés', () {
      const source = [TextValue('a'), TextValue('b')];

      expect(
        [
          for (var offset = 2; offset < 5; offset++)
            filledValue(source, offset),
        ],
        [const TextValue('a'), const TextValue('b'), const TextValue('a')],
      );
    });

    test('un nombre seul est recopié', () {
      expect(filledValue(const [NumberValue(5)], 3), const NumberValue(5));
    });

    test('des nombres à pas constant continuent leur suite, dans les deux '
        'sens', () {
      const source = [NumberValue(1), NumberValue(2)];

      expect(filledValue(source, 2), const NumberValue(3));
      expect(filledValue(source, 3), const NumberValue(4));
      expect(filledValue(source, -1), const NumberValue(0));
      expect(filledValue(source, -3), const NumberValue(-2));
    });

    test('un pas décimal ne laisse pas d\'erreur d\'arrondi', () {
      const source = [NumberValue(0.1), NumberValue(0.2)];

      expect(filledValue(source, 2), const NumberValue(0.3));
      expect(filledValue(source, 9), const NumberValue(1));
    });

    test('un pas qui change fait répéter les valeurs', () {
      const source = [NumberValue(1), NumberValue(2), NumberValue(4)];

      expect(filledValue(source, 3), const NumberValue(1));
      expect(filledValue(source, 5), const NumberValue(4));
    });

    test('une cellule vide ou un autre type fait répéter les valeurs', () {
      expect(
        filledValue(const [NumberValue(1), null], 2),
        const NumberValue(1),
      );
      expect(filledValue(const [NumberValue(1), null], 3), isNull);
      expect(
        filledValue(const [NumberValue(1), TextValue('2')], 2),
        const NumberValue(1),
      );
    });

    test('une date seule avance d\'un jour par cellule', () {
      final source = [DateValue(2026, 12, 30)];

      expect(filledValue(source, 1), DateValue(2026, 12, 31));
      expect(filledValue(source, 2), DateValue(2027, 1, 1));
      expect(filledValue(source, -1), DateValue(2026, 12, 29));
    });

    test('des dates à pas constant continuent leur suite', () {
      final source = [DateValue(2026, 12, 1), DateValue(2026, 12, 8)];

      expect(filledValue(source, 2), DateValue(2026, 12, 15));
      expect(filledValue(source, 5), DateValue(2027, 1, 5));
      expect(filledValue(source, -1), DateValue(2026, 11, 24));
    });

    test('des durées à pas constant continuent leur suite', () {
      const source = [
        DurationValue(Duration(minutes: 30)),
        DurationValue(Duration(minutes: 60)),
      ];

      expect(
        filledValue(source, 2),
        const DurationValue(Duration(minutes: 90)),
      );
      expect(filledValue(source, -1), const DurationValue(Duration.zero));
    });
  });

  group('filledCells vers le bas ou le haut', () {
    final number = column('n', type: ColumnType.number);
    final text = column('t');
    final source = [
      row(0, {'n': const NumberValue(1), 't': const TextValue('x')}),
      row(1, {'n': const NumberValue(2), 't': const TextValue('y')}),
    ];

    test('chaque colonne continue ses valeurs dans les nouvelles lignes', () {
      final writes = filledCells(
        rows: source,
        columns: [number, text],
        newRows: [row(2), row(3)],
      );

      expect(
        [for (final write in writes) write.row.id],
        [const RowId('r2'), const RowId('r3')],
      );
      expect(
        [for (final write in writes) byColumnId(write.values)],
        [
          {'n': const NumberValue(3), 't': const TextValue('x')},
          {'n': const NumberValue(4), 't': const TextValue('y')},
        ],
      );
    });

    test('vers le haut, la suite remonte et les valeurs gardent leur '
        'rythme', () {
      final writes = filledCells(
        rows: source,
        columns: [number, text],
        newRows: [row(-2), row(-1)],
        before: true,
      );

      expect(
        [for (final write in writes) byColumnId(write.values)],
        [
          {'n': const NumberValue(-1), 't': const TextValue('x')},
          {'n': const NumberValue(0), 't': const TextValue('y')},
        ],
      );
    });

    test('une cellule qui a déjà sa nouvelle valeur est laissée de côté', () {
      final writes = filledCells(
        rows: source,
        columns: [number, text],
        newRows: [
          row(2, {'n': const NumberValue(3), 't': const TextValue('x')}),
          row(3, {'n': const NumberValue(4)}),
        ],
      );

      expect(writes.single.row.id, const RowId('r3'));
      expect(byColumnId(writes.single.values), {'t': const TextValue('y')});
    });

    test('une cellule vide de la sélection vide la cellule recopiée', () {
      final writes = filledCells(
        rows: [row(0)],
        columns: [text],
        newRows: [
          row(1, {'t': const TextValue('z')}),
        ],
      );

      expect(byColumnId(writes.single.values), {'t': null});
    });

    test('les colonnes Formule ne sont pas écrites', () {
      final formula = column('f', type: ColumnType.formula);

      final writes = filledCells(
        rows: source,
        columns: [formula, number],
        newRows: [row(2)],
      );

      expect(byColumnId(writes.single.values), {'n': const NumberValue(3)});
    });
  });

  group('filledCells vers la droite ou la gauche', () {
    test('des colonnes du même type continuent la suite de chaque ligne', () {
      final columns = [
        for (final id in ['a', 'b', 'c', 'd'])
          column(id, type: ColumnType.number),
      ];

      final writes = filledCells(
        rows: [
          row(0, {'a': const NumberValue(10), 'b': const NumberValue(20)}),
        ],
        columns: columns.take(2).toList(),
        newColumns: columns.skip(2).toList(),
      );

      expect(byColumnId(writes.single.values), {
        'c': const NumberValue(30),
        'd': const NumberValue(40),
      });
    });

    test('vers la gauche, la suite remonte', () {
      final columns = [
        for (final id in ['a', 'b', 'c']) column(id, type: ColumnType.number),
      ];

      final writes = filledCells(
        rows: [
          row(0, {'b': const NumberValue(10), 'c': const NumberValue(20)}),
        ],
        columns: columns.skip(1).toList(),
        newColumns: columns.take(1).toList(),
        before: true,
      );

      expect(byColumnId(writes.single.values), {'a': const NumberValue(0)});
    });

    test('une valeur prend le type de sa colonne, et est laissée de côté '
        'quand elle n\'y a pas de sens', () {
      final title = column('title');
      final budget = column('budget', type: ColumnType.number);
      final amount = column('amount', type: ColumnType.number);
      final note = column('note');

      final writes = filledCells(
        rows: [
          row(0, {
            'title': const TextValue('Maquette'),
            'budget': const NumberValue(1200),
          }),
        ],
        columns: [title, budget],
        newColumns: [amount, note],
      );

      expect(byColumnId(writes.single.values), {
        'note': const TextValue('1200'),
      });
    });

    test('des colonnes de types différents ne font pas de suite', () {
      final count = column('count', type: ColumnType.number);
      final percent = column('percent', type: ColumnType.percent);
      final next = column('next', type: ColumnType.number);

      final writes = filledCells(
        rows: [
          row(0, {
            'count': const NumberValue(1),
            'percent': const NumberValue(2),
          }),
        ],
        columns: [count, percent],
        newColumns: [next],
      );

      expect(byColumnId(writes.single.values), {'next': const NumberValue(1)});
    });

    test('une quantité est convertie dans l\'unité de sa colonne', () {
      final kilometers = column(
        'km',
        type: ColumnType.quantity,
        quantityUnit: QuantityUnit.kilometer,
      );
      final meters = column(
        'm',
        type: ColumnType.quantity,
        quantityUnit: QuantityUnit.meter,
      );

      final writes = filledCells(
        rows: [
          row(0, {'km': const NumberValue(3)}),
        ],
        columns: [kilometers],
        newColumns: [meters],
      );

      expect(byColumnId(writes.single.values), {'m': const NumberValue(3000)});
    });

    test('une référence ne passe que vers les lignes de la même feuille, '
        'et une seule quand la colonne n\'en prend qu\'une', () {
      final team = column(
        'team',
        type: ColumnType.reference,
        reference: const ReferenceConfig(
          targetSheetId: people,
          cardinality: Cardinality.many,
        ),
      );
      final owner = column(
        'owner',
        type: ColumnType.reference,
        reference: const ReferenceConfig(targetSheetId: people),
      );
      final project = column(
        'project',
        type: ColumnType.reference,
        reference: const ReferenceConfig(targetSheetId: projects),
      );
      final label = column('label');

      final writes = filledCells(
        rows: [
          row(0, {
            'team': ReferenceValue(const [RowId('p1'), RowId('p2')]),
          }),
        ],
        columns: [team],
        newColumns: [owner, project, label],
      );

      expect(byColumnId(writes.single.values), {
        'owner': ReferenceValue(const [RowId('p1')]),
      });
    });

    test('vers une colonne qui n\'en prend qu\'une, une référence garde la '
        'ligne que la cellule montre en premier, dans l\'ordre de sa feuille, '
        'en recopiant comme en collant', () {
      final team = column(
        'team',
        type: ColumnType.reference,
        reference: const ReferenceConfig(
          targetSheetId: people,
          cardinality: Cardinality.many,
        ),
      );
      final owner = column(
        'owner',
        type: ColumnType.reference,
        reference: const ReferenceConfig(targetSheetId: people),
      );
      final both = ReferenceValue(const [RowId('p1'), RowId('p2')]);
      Map<RowId, int> rowPositionsOf(SheetId sheetId) =>
          sheetId == people ? const {RowId('p2'): 0, RowId('p1'): 1} : const {};

      final writes = filledCells(
        rows: [
          row(0, {'team': both}),
        ],
        columns: [team],
        newColumns: [owner],
        rowPositionsOf: rowPositionsOf,
      );
      final pasted = pastedValueIn(
        PastedValue(both, from: team, shownText: 'P2, P1'),
        owner,
        rowPositionsOf: rowPositionsOf,
      );

      expect(byColumnId(writes.single.values), {
        'owner': ReferenceValue(const [RowId('p2')]),
      });
      expect(pasted?.value, ReferenceValue(const [RowId('p2')]));
    });

    test('les colonnes Formule ne sont ni recopiées ni écrites', () {
      final first = column('a');
      final computed = column('f', type: ColumnType.formula);
      final second = column('b');
      final third = column('c');
      final alsoComputed = column('g', type: ColumnType.formula);

      final writes = filledCells(
        rows: [
          row(0, {'a': const TextValue('x'), 'f': const TextValue('calculé')}),
        ],
        columns: [first, computed],
        newColumns: [second, third, alsoComputed],
      );

      expect(byColumnId(writes.single.values), {'b': const TextValue('x')});
    });
  });
}
