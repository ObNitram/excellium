import 'dart:convert';

import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:test/test.dart';

EventValue days(DateValue first, DateValue last) =>
    EventValue.allDay(first, last);

EventValue hours(DateTime start, DateTime end) => EventValue.timed(start, end);

EventValue accepted(String input) {
  final result = parseCellInput(ColumnType.event, input);
  expect(result, isA<CellInputOk>(), reason: '« $input » devrait être accepté');
  return (result as CellInputOk).value! as EventValue;
}

CellInputError rejected(String input) {
  final result = parseCellInput(ColumnType.event, input);
  expect(
    result,
    isA<CellInputRejected>(),
    reason: '« $input » devrait être refusé',
  );
  return (result as CellInputRejected).error;
}

void main() {
  group('valeur', () {
    test('sur des journées, du premier au dernier jour compris', () {
      final event = days(DateValue(2026, 12, 2), DateValue(2026, 12, 4));

      expect(event.hasTime, isFalse);
      expect(event.firstDay, DateValue(2026, 12, 2));
      expect(event.lastDay, DateValue(2026, 12, 4));
      expect(event.spansSeveralDays, isTrue);
      expect(event.occupies(DateValue(2026, 12, 1)), isFalse);
      expect(event.occupies(DateValue(2026, 12, 2)), isTrue);
      expect(event.occupies(DateValue(2026, 12, 4)), isTrue);
      expect(event.occupies(DateValue(2026, 12, 5)), isFalse);
    });

    test('avec les heures, gardées à la minute, sans fuseau horaire', () {
      final event = hours(
        DateTime(2026, 12, 3, 9, 0, 42),
        DateTime.utc(2026, 12, 3, 11, 30),
      );

      expect(event.hasTime, isTrue);
      expect(event.start, DateTime.utc(2026, 12, 3, 9));
      expect(event.end, DateTime.utc(2026, 12, 3, 11, 30));
      expect(event.spansSeveralDays, isFalse);
    });

    test('un événement qui finit à minuit n\'occupe pas le jour suivant', () {
      final event = hours(DateTime(2026, 12, 4, 22), DateTime(2026, 12, 5));

      expect(event.lastDay, DateValue(2026, 12, 4));
      expect(event.spansSeveralDays, isFalse);
      expect(event.occupies(DateValue(2026, 12, 5)), isFalse);
      // A moment alone at midnight stays on its day.
      final instant = hours(DateTime(2026, 12, 5), DateTime(2026, 12, 5));
      expect(instant.lastDay, DateValue(2026, 12, 5));
    });

    test('une fin avant le début est refusée', () {
      expect(
        () => days(DateValue(2026, 12, 4), DateValue(2026, 12, 3)),
        throwsArgumentError,
      );
      expect(
        () => hours(DateTime(2026, 12, 4, 10), DateTime(2026, 12, 4, 9)),
        throwsArgumentError,
      );
    });

    test('décalé, il garde sa durée et ses heures', () {
      expect(
        days(
          DateValue(2026, 12, 30),
          DateValue(2027, 1, 2),
        ).shiftedBy(const Duration(days: 3)),
        days(DateValue(2027, 1, 2), DateValue(2027, 1, 5)),
      );
      expect(
        hours(
          DateTime(2026, 12, 3, 9),
          DateTime(2026, 12, 3, 11, 30),
        ).shiftedBy(const Duration(days: 1, hours: 1)),
        hours(DateTime(2026, 12, 4, 10), DateTime(2026, 12, 4, 12, 30)),
      );
      // Through the change to winter time: UTC days have 24 hours.
      expect(
        hours(
          DateTime(2026, 10, 24, 9),
          DateTime(2026, 10, 24, 10),
        ).shiftedBy(const Duration(days: 2)),
        hours(DateTime(2026, 10, 26, 9), DateTime(2026, 10, 26, 10)),
      );
    });

    test('égalité : mêmes bornes et même présence des heures', () {
      expect(
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
      );
      expect(
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
        isNot(hours(DateTime(2026, 12, 4), DateTime(2026, 12, 4))),
      );
      expect(
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 5)).hashCode,
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 5)).hashCode,
      );
    });

    test('ne convient qu\'à une colonne Événement', () {
      final event = days(DateValue(2026, 12, 4), DateValue(2026, 12, 4));

      expect(event.fits(ColumnType.event), isTrue);
      expect(event.fits(ColumnType.date), isFalse);
      expect(event.fits(ColumnType.text), isFalse);
      expect(DateValue(2026, 12, 4).fits(ColumnType.event), isFalse);
    });
  });

  group('forme ISO 8601', () {
    test('un intervalle de jours, ou de moments à la minute', () {
      expect(
        days(DateValue(2026, 12, 2), DateValue(2026, 12, 4)).iso,
        '2026-12-02/2026-12-04',
      );
      expect(
        hours(DateTime(2026, 12, 3, 9, 5), DateTime(2026, 12, 3, 11, 30)).iso,
        '2026-12-03T09:05/2026-12-03T11:30',
      );
    });

    test('se relit à l\'identique', () {
      for (final event in [
        days(DateValue(2026, 12, 2), DateValue(2026, 12, 4)),
        days(DateValue(2026, 12, 2), DateValue(2026, 12, 2)),
        hours(DateTime(2026, 12, 3, 9), DateTime(2026, 12, 3, 11, 30)),
        hours(DateTime(2026, 12, 4, 22), DateTime(2026, 12, 5, 2)),
      ]) {
        expect(EventValue.tryParseIso(event.iso), event, reason: event.iso);
      }
    });

    test('refuse ce qui n\'est pas un intervalle bien formé', () {
      for (final input in [
        '2026-12-02',
        '2026-12-02/',
        '2026-12-04/2026-12-02',
        '2026-12-02T10:00/2026-12-02T09:00',
        '2026-12-02/2026-12-02T10:00',
        '2026-12-02T24:00/2026-12-03T01:00',
        '2026-12-02T09:60/2026-12-02T10:00',
        '2026-02-30/2026-03-01',
        '2026-12-02/2026-12-03/2026-12-04',
        'demain',
      ]) {
        expect(EventValue.tryParseIso(input), isNull, reason: input);
      }
    });
  });

  group('saisie', () {
    test('un jour, ou deux jours, en journées entières', () {
      expect(
        accepted('04/12/2026'),
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
      );
      final threeDays = days(DateValue(2026, 12, 4), DateValue(2026, 12, 6));
      for (final input in [
        '04/12/2026 – 06/12/2026',
        '04/12/2026 - 06/12/2026',
        '04/12/2026—06/12/2026',
        '04/12/2026 → 06/12/2026',
        '4/12/2026 au 6/12/2026',
        'du 04/12/2026 au 06/12/2026',
        'Du 04.12.2026 au 06-12-2026',
        '2026-12-04/2026-12-06',
      ]) {
        expect(accepted(input), threeDays, reason: input);
      }
    });

    test('avec les heures, la fin sans jour étant le même jour', () {
      final morning = hours(
        DateTime(2026, 12, 4, 9),
        DateTime(2026, 12, 4, 11, 30),
      );
      for (final input in [
        '04/12/2026 9:00 – 11:30',
        '04/12/2026 09:00 - 11:30',
        '04/12/2026 à 9h – 11h30',
        '04/12/2026 9 h – 11 h 30',
        '04/12/2026 9h00 au 04/12/2026 11h30',
        '2026-12-04T09:00/2026-12-04T11:30',
      ]) {
        expect(accepted(input), morning, reason: input);
      }
      expect(
        accepted('04/12/2026 22:00 – 05/12/2026 2:00'),
        hours(DateTime(2026, 12, 4, 22), DateTime(2026, 12, 5, 2)),
      );
    });

    test('un moment seul finit quand il commence', () {
      expect(
        accepted('04/12/2026 9:15'),
        hours(DateTime(2026, 12, 4, 9, 15), DateTime(2026, 12, 4, 9, 15)),
      );
    });

    test('une fin avant le début est refusée avec son propre motif', () {
      expect(
        rejected('06/12/2026 – 04/12/2026'),
        CellInputError.eventEndsBeforeStart,
      );
      expect(
        rejected('04/12/2026 11:00 – 9:00'),
        CellInputError.eventEndsBeforeStart,
      );
      expect(
        rejected('2026-12-06/2026-12-04'),
        CellInputError.eventEndsBeforeStart,
      );
      expect(
        rejected('2026-12-04T11:00/2026-12-04T09:00'),
        CellInputError.eventEndsBeforeStart,
      );
    });

    test('refuse ce qui n\'est pas un événement', () {
      for (final input in [
        'demain',
        '9:00 – 11:00',
        '04/12/2026 – 11:00',
        '04/12/2026 9:00 – 06/12/2026',
        '04/12/2026 25:00',
        '04/12/2026 9:75',
        '04/12/2026 9:',
        '04/12/2026 9',
        '31/02/2026',
        '04/12/2026 – 05/12/2026 – 06/12/2026',
      ]) {
        expect(rejected(input), CellInputError.notAnEvent, reason: input);
      }
    });

    test('une saisie vide vide la cellule', () {
      expect(parseCellInput(ColumnType.event, '  '), isA<CellInputOk>());
      expect(
        (parseCellInput(ColumnType.event, '') as CellInputOk).value,
        isNull,
      );
    });

    test('le texte d\'un événement se saisit de nouveau à l\'identique', () {
      final cases = {
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 4)): '04/12/2026',
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 6)):
            '04/12/2026 – 06/12/2026',
        hours(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 11, 30)):
            '04/12/2026 09:00 – 11:30',
        hours(DateTime(2026, 12, 4, 22), DateTime(2026, 12, 5, 2)):
            '04/12/2026 22:00 – 05/12/2026 02:00',
        hours(DateTime(2026, 12, 4, 22), DateTime(2026, 12, 5)):
            '04/12/2026 22:00 – 05/12/2026 00:00',
        hours(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 9)):
            '04/12/2026 09:00',
      };
      for (final MapEntry(key: event, value: text) in cases.entries) {
        expect(cellInputText(event), text);
        expect(accepted(text), event, reason: text);
      }
    });
  });

  group('changement de type', () {
    final threeDays = days(DateValue(2026, 12, 4), DateValue(2026, 12, 6));

    test('une date devient un événement d\'une journée', () {
      expect(
        convertCellValue(DateValue(2026, 12, 4), ColumnType.event),
        days(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
      );
    });

    test('un événement qui devient une date garde son premier jour', () {
      expect(
        convertCellValue(threeDays, ColumnType.date),
        DateValue(2026, 12, 4),
      );
      expect(
        convertCellValue(
          hours(DateTime(2026, 12, 4, 22), DateTime(2026, 12, 5, 2)),
          ColumnType.date,
        ),
        DateValue(2026, 12, 4),
      );
    });

    test('entre texte et événement, il s\'écrit comme il se saisit', () {
      expect(
        convertCellValue(threeDays, ColumnType.text),
        const TextValue('04/12/2026 – 06/12/2026'),
      );
      expect(
        convertCellValue(
          const TextValue('du 04/12/2026 au 06/12/2026'),
          ColumnType.event,
        ),
        threeDays,
      );
      expect(
        convertCellValue(const TextValue('bientôt'), ColumnType.event),
        isNull,
      );
    });

    test('un nombre ou une durée ne devient pas un événement', () {
      expect(convertCellValue(const NumberValue(4), ColumnType.event), isNull);
      expect(convertCellValue(threeDays, ColumnType.number), isNull);
      expect(
        convertCellValue(
          const DurationValue(Duration(hours: 1)),
          ColumnType.event,
        ),
        isNull,
      );
    });
  });

  group('tri et filtre', () {
    const sheetId = SheetId('s');
    const title = ColumnDef(id: ColumnId('t'), sheetId: sheetId, position: 0);
    const when = ColumnDef(
      id: ColumnId('w'),
      sheetId: sheetId,
      position: 1,
      type: ColumnType.event,
    );
    SheetRow row(int position, String name, EventValue? event) => SheetRow(
      id: RowId('r$position'),
      sheetId: sheetId,
      position: position,
      cells: {title.id: TextValue(name), when.id: ?event},
    );
    final rows = [
      row(0, 'Salon', days(DateValue(2026, 11, 26), DateValue(2026, 12, 8))),
      row(
        1,
        'Réunion',
        hours(DateTime(2026, 12, 3, 9), DateTime(2026, 12, 3, 10)),
      ),
      row(2, 'Congés', days(DateValue(2026, 12, 20), DateValue(2027, 1, 3))),
      row(3, 'Revue', days(DateValue(2026, 12, 3), DateValue(2026, 12, 3))),
      row(4, 'Sans date', null),
    ];
    List<String> names(List<SheetRow> result) => [
      for (final row in result) (row[title.id]! as TextValue).text,
    ];
    List<String> shown(DateRange range) => names(
      applyRowQuery(rows, const [
        title,
        when,
      ], RowQuery(filters: {when.id: range})),
    );

    test('le filtre garde les événements qui chevauchent la période', () {
      expect(
        shown(
          DateRange(from: DateValue(2026, 12, 3), to: DateValue(2026, 12, 3)),
        ),
        ['Salon', 'Réunion', 'Revue'],
      );
      expect(
        shown(
          DateRange(from: DateValue(2026, 12, 9), to: DateValue(2026, 12, 19)),
        ),
        isEmpty,
      );
      // An event that starts before the range or ends after it.
      expect(
        shown(
          DateRange(from: DateValue(2026, 12, 8), to: DateValue(2026, 12, 20)),
        ),
        ['Salon', 'Congés'],
      );
    });

    test('une borne seule laisse la période ouverte de l\'autre côté', () {
      expect(shown(DateRange(from: DateValue(2026, 12, 4))), [
        'Salon',
        'Congés',
      ]);
      expect(shown(DateRange(to: DateValue(2026, 12, 2))), ['Salon']);
    });

    test('le tri suit le début, les cellules vides à la fin', () {
      final sorted = applyRowQuery(rows, const [
        title,
        when,
      ], RowQuery(sort: SortSpec(when.id)));
      expect(names(sorted), [
        'Salon',
        'Revue',
        'Réunion',
        'Congés',
        'Sans date',
      ]);
      final descending = applyRowQuery(rows, const [
        title,
        when,
      ], RowQuery(sort: SortSpec(when.id, ascending: false)));
      expect(names(descending), [
        'Congés',
        'Réunion',
        'Revue',
        'Salon',
        'Sans date',
      ]);
    });

    test('le filtre d\'une colonne Date garde sa signification', () {
      const due = ColumnDef(
        id: ColumnId('d'),
        sheetId: sheetId,
        position: 1,
        type: ColumnType.date,
      );
      final dated = [
        for (final (index, day) in [3, 4, 5].indexed)
          SheetRow(
            id: RowId('d$index'),
            sheetId: sheetId,
            position: index,
            cells: {due.id: DateValue(2026, 12, day)},
          ),
      ];
      final kept = applyRowQuery(
        dated,
        const [due],
        RowQuery(
          filters: {
            due.id: DateRange(
              from: DateValue(2026, 12, 4),
              to: DateValue(2026, 12, 4),
            ),
          },
        ),
      );
      expect([for (final row in kept) row.id], [const RowId('d1')]);
    });
  });

  group('colonne Événement', () {
    late InMemoryStore store;
    late WorkbookService service;

    setUp(() {
      store = InMemoryStore();
      service = WorkbookService(store);
    });

    tearDown(() => store.close());

    test(
      'une colonne Date devient Événement, ses dates des journées',
      () async {
        final sheet = await service.createSheet(
          name: 'Agenda',
          columnCount: 1,
          rowCount: 2,
        );
        var column = (await store.columns.getColumns(sheet.id)).single;
        await service.changeColumnType(column, ColumnType.date);
        column = (await store.columns.getColumns(sheet.id)).single;
        final rows = await store.rows.getRows(sheet.id);
        await service.setValue(rows[0], column, DateValue(2026, 12, 4));

        await service.changeColumnType(column, ColumnType.event);

        expect(
          (await store.rows.getRows(sheet.id))[0][column.id],
          days(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
        );
      },
    );

    test('une saisie est enregistrée, et Ctrl+Z la défait', () async {
      final sheet = await service.createSheet(
        name: 'Agenda',
        columnCount: 1,
        rowCount: 1,
      );
      var column = (await store.columns.getColumns(sheet.id)).single;
      await service.changeColumnType(column, ColumnType.event);
      column = (await store.columns.getColumns(sheet.id)).single;
      final row = (await store.rows.getRows(sheet.id)).single;

      await service.enterText(row, column, '04/12/2026 9h – 11h');

      expect(
        (await store.rows.getRows(sheet.id)).single[column.id],
        hours(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 11)),
      );
      await service.undo();
      expect((await store.rows.getRows(sheet.id)).single[column.id], isNull);
    });

    test('le fichier écrit l\'intervalle ISO 8601, et le relit', () {
      const sheetId = SheetId('s1');
      final content = WorkbookContent([
        SheetContent(
          sheet: const Sheet(id: sheetId, name: 'Agenda', position: 0),
          columns: const [
            ColumnDef(
              id: ColumnId('c1'),
              sheetId: sheetId,
              position: 0,
              name: 'Quand',
              type: ColumnType.event,
            ),
          ],
          rows: [
            SheetRow(
              id: const RowId('r1'),
              sheetId: sheetId,
              position: 0,
              cells: {
                const ColumnId('c1'): hours(
                  DateTime(2026, 12, 4, 9),
                  DateTime(2026, 12, 4, 11, 30),
                ),
              },
            ),
            SheetRow(
              id: const RowId('r2'),
              sheetId: sheetId,
              position: 1,
              cells: {
                const ColumnId('c1'): days(
                  DateValue(2026, 12, 4),
                  DateValue(2026, 12, 6),
                ),
              },
            ),
          ],
        ),
      ]);

      final file = jsonDecode(encodeWorkbookFile(content)) as Map;
      final sheet = (file['sheets'] as List).single as Map;
      final column = (sheet['columns'] as List).single as Map;
      final cells = [
        for (final row in sheet['rows'] as List) (row as Map)['cells'],
      ];

      expect(column['type'], 'event');
      expect(cells, [
        {
          'c1': {'type': 'event', 'value': '2026-12-04T09:00/2026-12-04T11:30'},
        },
        {
          'c1': {'type': 'event', 'value': '2026-12-04/2026-12-06'},
        },
      ]);
      expect(decodeWorkbookFile(encodeWorkbookFile(content)), content);
    });

    test('un événement illisible du fichier est laissé de côté', () {
      final file = jsonEncode({
        'format': 'excellium',
        'version': 1,
        'sheets': [
          {
            'id': 's1',
            'name': 'Agenda',
            'columns': [
              {'id': 'c1', 'type': 'event'},
            ],
            'rows': [
              {
                'id': 'r1',
                'cells': {
                  'c1': {'type': 'event', 'value': '2026-12-06/2026-12-04'},
                },
              },
              {
                'id': 'r2',
                'cells': {
                  'c1': {'type': 'event', 'value': '2026-12-04/2026-12-06'},
                },
              },
            ],
          },
        ],
      });

      final rows = decodeWorkbookFile(file).sheets.single.rows;

      expect(rows[0].cells, isEmpty);
      expect(rows[1].cells.values.single, isA<EventValue>());
    });
  });
}
