import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// "Budget" becomes the Quantity column: its numbers (1200, 850.5, 600) are
/// kept when it changes type.
void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  Future<String> budgetInUnit(String? symbol) async {
    final budgetId = await book.columnId('Budget');
    await book.run('change_column_type', {
      'column_id': budgetId,
      'type': 'quantity',
    });
    if (symbol != null) {
      await book.run('set_column_unit', {
        'column_id': budgetId,
        'unit': symbol,
      });
    }
    return budgetId;
  }

  group('change_column_type', () {
    test('une colonne de nombres devient une quantité sans unité', () async {
      final output = await book.run('change_column_type', {
        'column_id': await book.columnId('Budget'),
        'type': 'quantity',
      });

      expect(output['type'], 'quantity');
      expect(output.containsKey('unit'), isTrue);
      expect(output['unit'], isNull);
      expect(output['erased_cell_count'], 0);
      expect(await book.columnTexts('Budget'), [
        '1200',
        '850,5',
        '600',
        '',
        '',
      ]);
    });

    test('une colonne de textes prend l\'unité de ses valeurs', () async {
      final taskId = await book.columnId('Tâche');
      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {'row': 1, 'column_id': taskId, 'value': '3 km'},
          {'row': 2, 'column_id': taskId, 'value': '500 m'},
        ],
      });

      final output = await book.run('change_column_type', {
        'column_id': taskId,
        'type': 'quantity',
      });

      expect(output['unit'], 'km');
      expect(output['erased_cell_count'], 1);
      expect(await book.columnTexts('Tâche'), ['3', '0,5', '', '', '']);
    });
  });

  group('set_column_unit', () {
    test('convertit les valeurs et le filtre de la vue montrée', () async {
      final budgetId = await budgetInUnit('km');
      book.views[book.tasks.id] = ViewSpec(
        query: RowQuery(
          filters: {ColumnId(budgetId): const NumberRange(min: 700)},
        ),
      );

      final output = await book.run('set_column_unit', {
        'column_id': budgetId,
        'unit': 'm',
      });

      expect(output, {
        'column_id': budgetId,
        'name': 'Budget',
        'unit': 'm',
        'dimension': 'length',
        'converted': true,
      });
      expect(await book.columnTexts('Budget'), [
        '1200000',
        '850500',
        '600000',
        '',
        '',
      ]);
      expect(
        book.view(book.tasks.id).query.filters[ColumnId(budgetId)],
        const NumberRange(min: 700000),
      );
    });

    test(
      'la première unité, ou une autre grandeur, garde les nombres',
      () async {
        final budgetId = await budgetInUnit(null);

        final chosen = await book.run('set_column_unit', {
          'column_id': budgetId,
          'unit': 'kg',
        });
        expect(chosen['converted'], isFalse);

        final changed = await book.run('set_column_unit', {
          'column_id': budgetId,
          'unit': 'L',
        });
        expect(changed['dimension'], 'volume');
        expect(changed['converted'], isFalse);
        expect(await book.columnTexts('Budget'), [
          '1200',
          '850,5',
          '600',
          '',
          '',
        ]);
      },
    );

    test('refuse un symbole qui n\'est pas une unité', () async {
      final budgetId = await budgetInUnit(null);
      book.service.history.clear();

      expect(
        await book.rejection('set_column_unit', {
          'column_id': budgetId,
          'unit': '€',
        }),
        contains('"€"'),
      );
      expect((await book.column('Budget')).quantityUnit, isNull);
      expect(book.service.history.canUndo, isFalse);
    });

    test('refuse une colonne qui n\'est pas une quantité', () async {
      expect(
        await book.rejection('set_column_unit', {
          'column_id': await book.columnId('Budget'),
          'unit': 'kg',
        }),
        'Column "Budget" is a number column. Make it a quantity column first '
        'with change_column_type, or add a quantity column with add_column.',
      );
      expect(book.service.history.canUndo, isFalse);
    });

    test('s\'annule d\'un coup', () async {
      final budgetId = await budgetInUnit('km');

      await book.run('set_column_unit', {'column_id': budgetId, 'unit': 'm'});
      await book.service.undo();

      expect(
        (await book.column('Budget')).quantityUnit,
        QuantityUnit.kilometer,
      );
      expect(await book.cell(1, 'Budget'), const NumberValue(1200));
    });
  });

  group('lecture', () {
    test(
      'la structure donne l\'unité et la grandeur d\'une quantité',
      () async {
        await budgetInUnit('kg');

        final output = await book.run('get_workbook_structure');
        final tasks = (output['sheets']! as List)
            .cast<Map<String, Object?>>()[1];
        final budget = (tasks['columns'] as List)
            .cast<Map<String, Object?>>()
            .firstWhere((column) => column['name'] == 'Budget');

        expect(budget['type'], 'quantity');
        expect(budget['unit'], 'kg');
        expect(budget['dimension'], 'mass');
      },
    );

    test(
      'la structure dit qu\'une quantité n\'a pas encore d\'unité',
      () async {
        await budgetInUnit(null);

        final output = await book.run('get_workbook_structure');
        final tasks = (output['sheets']! as List)
            .cast<Map<String, Object?>>()[1];
        final budget = (tasks['columns'] as List)
            .cast<Map<String, Object?>>()
            .firstWhere((column) => column['name'] == 'Budget');

        expect(budget.containsKey('unit'), isTrue);
        expect(budget['unit'], isNull);
        expect(budget['dimension'], isNull);
      },
    );

    test('les lignes lues sont dans l\'unité de la colonne', () async {
      await budgetInUnit('km');

      final output = await book.run('read_rows', {
        'sheet_id': book.tasks.id.value,
      });
      final budget = (output['columns']! as List)
          .cast<Map<String, Object?>>()
          .firstWhere((column) => column['name'] == 'Budget');

      expect(budget['unit'], 'km');
      final values = (output['rows']! as List)
          .cast<Map<String, Object?>>()
          .first['values'];
      expect((values as List)[1], 1200);
    });
  });

  group('set_cells', () {
    test('un nombre est dans l\'unité de la colonne, une autre unité est '
        'convertie', () async {
      final budgetId = await budgetInUnit('m');

      await book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {'row': 1, 'column_id': budgetId, 'value': 12.5},
          {'row': 2, 'column_id': budgetId, 'value': '3 km'},
          {'row': 3, 'column_id': budgetId, 'value': '40 cm'},
        ],
      });

      expect(await book.cell(1, 'Budget'), const NumberValue(12.5));
      expect(await book.cell(2, 'Budget'), const NumberValue(3000));
      expect(await book.cell(3, 'Budget'), const NumberValue(0.4));
    });

    test('refuse une unité d\'une autre grandeur, en disant laquelle '
        'convient', () async {
      final budgetId = await budgetInUnit('m');

      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {'row': 1, 'column_id': budgetId, 'value': '5 kg'},
          ],
        }),
        allOf(
          contains('Column "Budget" is a quantity column'),
          contains('"5 kg"'),
          contains('length'),
        ),
      );
      expect(await book.cell(1, 'Budget'), const NumberValue(1200));
    });

    test('refuse une autre unité de comptage', () async {
      final budgetId = await budgetInUnit('pce');

      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {'row': 1, 'column_id': budgetId, 'value': '3 sacs'},
          ],
        }),
        allOf(contains('a number of pce'), contains('do not convert')),
      );
    });

    test('refuse une unité tant que la colonne n\'a pas la sienne', () async {
      final budgetId = await budgetInUnit(null);

      expect(
        await book.rejection('set_cells', {
          'sheet_id': book.tasks.id.value,
          'cells': [
            {'row': 1, 'column_id': budgetId, 'value': '3 km'},
          ],
        }),
        contains('set_column_unit'),
      );
    });
  });
}
