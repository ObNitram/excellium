import 'package:excellium_core/excellium_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// "Échéance" becomes an Event column: its dates (4 December, 11 December, 27
/// November) become events of a whole day.
void main() {
  late TestWorkbook book;

  setUp(() async => book = await TestWorkbook.create());
  tearDown(() => book.store.close());

  Future<String> dueAsEvents() async {
    final dueId = await book.columnId('Échéance');
    await book.run('change_column_type', {'column_id': dueId, 'type': 'event'});
    return dueId;
  }

  Future<Map<String, Object?>> setDue(int row, Object? value) async =>
      book.run('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': row,
            'column_id': await book.columnId('Échéance'),
            'value': value,
          },
        ],
      });

  test('le type « event » est l\'un de ceux que le modèle peut donner', () {
    final properties =
        book.tool('add_column').inputSchema['properties']! as Map;
    final type = properties['type']! as Map;

    expect(type['enum'], contains('event'));
  });

  test('une colonne de dates devient une colonne d\'événements d\'un '
      'jour', () async {
    final output = await book.run('change_column_type', {
      'column_id': await book.columnId('Échéance'),
      'type': 'event',
    });

    expect(output['type'], 'event');
    expect(output['erased_cell_count'], 0);
    expect(
      await book.cell(1, 'Échéance'),
      EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
    );
  });

  test('get_workbook_structure donne le type « event »', () async {
    final dueId = await dueAsEvents();

    final output = await book.run('get_workbook_structure');
    final sheets = (output['sheets']! as List).cast<Map<String, Object?>>();
    final due = (sheets[1]['columns']! as List)
        .cast<Map<String, Object?>>()
        .firstWhere((column) => column['id'] == dueId);

    expect(due['type'], 'event');
  });

  test('read_rows rend un événement en intervalle ISO 8601', () async {
    await dueAsEvents();
    await book.store.rows.setCell(
      (await book.rows())[1].id,
      (await book.column('Échéance')).id,
      EventValue.timed(DateTime(2026, 12, 11, 9), DateTime(2026, 12, 11, 10)),
    );

    final output = await book.run('read_rows', {
      'sheet_id': book.tasks.id.value,
    });
    final rows = (output['rows']! as List).cast<Map<String, Object?>>();

    expect((rows[0]['values']! as List)[5], '2026-12-04/2026-12-04');
    expect(
      (rows[1]['values']! as List)[5],
      '2026-12-11T09:00/2026-12-11T10:00',
    );
  });

  group('set_cells', () {
    test('accepte l\'intervalle ISO 8601, avec ou sans heures', () async {
      await dueAsEvents();

      await setDue(1, '2026-12-04/2026-12-06');
      await setDue(2, '2026-12-11T09:00/2026-12-11T11:30');

      expect(
        await book.cell(1, 'Échéance'),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
      );
      expect(
        await book.cell(2, 'Échéance'),
        EventValue.timed(
          DateTime(2026, 12, 11, 9),
          DateTime(2026, 12, 11, 11, 30),
        ),
      );
    });

    test('accepte aussi ce qu\'un utilisateur saisirait', () async {
      await dueAsEvents();

      await setDue(1, 'du 04/12/2026 au 06/12/2026');

      expect(
        await book.cell(1, 'Échéance'),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
      );
    });

    test('refuse une fin avant le début en disant ce qu\'il attend', () async {
      await dueAsEvents();

      final message = await book.rejection('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {
            'row': 1,
            'column_id': await book.columnId('Échéance'),
            'value': '2026-12-06/2026-12-04',
          },
        ],
      });

      expect(message, contains('is an event column'));
      expect(message, contains('"YYYY-MM-DD/YYYY-MM-DD"'));
      expect(message, contains('ending after it starts'));
      expect(
        await book.cell(1, 'Échéance'),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
      );
    });

    test('refuse un nombre', () async {
      await dueAsEvents();

      final message = await book.rejection('set_cells', {
        'sheet_id': book.tasks.id.value,
        'cells': [
          {'row': 1, 'column_id': await book.columnId('Échéance'), 'value': 4},
        ],
      });

      expect(message, contains('an event written'));
    });
  });

  group('filter_rows', () {
    test('garde les événements qui chevauchent la période', () async {
      final dueId = await dueAsEvents();
      await setDue(3, '2026-11-27/2026-12-05');

      final output = await book.run('filter_rows', {
        'sheet_id': book.tasks.id.value,
        'column_id': dueId,
        'min': '2026-12-05',
        'max': '2026-12-31',
      });

      expect(
        book.view(book.tasks.id).query.filters.values.single,
        DateRange(from: DateValue(2026, 12, 5), to: DateValue(2026, 12, 31)),
      );
      // "Import CSV" on the 11th, and "Atelier client" up to the 5th.
      expect(output['shown_row_count'], 2);
      final filters = (output['view']! as Map)['filters']! as List;
      expect(filters.single, {
        'column_id': dueId,
        'min': '2026-12-05',
        'max': '2026-12-31',
      });
    });

    test('refuse une autre forme de filtre', () async {
      final dueId = await dueAsEvents();

      expect(
        await book.rejection('filter_rows', {
          'sheet_id': book.tasks.id.value,
          'column_id': dueId,
          'contains': 'déc',
        }),
        'Column "Échéance" is an event column: filter it with "min" and "max".',
      );
    });
  });
}
