import 'package:excellium_app/features/calendar/calendar_layout.dart';
import 'package:excellium_app/features/calendar/calendar_view.dart';
import 'package:excellium_app/shared/dates.dart';
import 'package:excellium_app/shared/drag_data.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart' show fixedClock, testNow;

/// The week of Monday 30 November to Sunday 6 December 2026 is that of most
/// cases.
final monday = DateValue(2026, 11, 30);

EventValue days(int firstDay, int lastDay, {int month = 12}) =>
    EventValue.allDay(
      DateValue(2026, month, firstDay),
      DateValue(2026, month, lastDay),
    );

EventValue hours(
  int day,
  int startHour,
  int startMinute,
  int endHour,
  int endMinute,
) => EventValue.timed(
  DateTime(2026, 12, day, startHour, startMinute),
  DateTime(2026, 12, day, endHour, endMinute),
);

CalendarItem item(int position, EventValue period) => CalendarItem(
  row: SheetRow(
    id: RowId('r$position'),
    sheetId: const SheetId('s'),
    position: position,
  ),
  title: 'Ligne ${position + 1}',
  period: period,
);

void main() {
  group('semaines', () {
    test('une semaine commence le lundi', () {
      expect(mondayOf(DateValue(2026, 12, 3)), monday);
      expect(mondayOf(monday), monday);
      expect(mondayOf(DateValue(2026, 12, 6)), monday);
      expect(mondayOf(DateValue(2026, 12, 7)), DateValue(2026, 12, 7));
    });

    test('son titre ne répète le mois et l\'année que s\'ils changent', () {
      expect(weekLabel(DateTime.utc(2026, 12, 7)), '7 – 13 décembre 2026');
      expect(weekLabel(monday.date), '30 nov. – 6 déc. 2026');
      expect(
        weekLabel(DateTime.utc(2026, 12, 28)),
        '28 déc. 2026 – 3 janv. 2027',
      );
    });
  });

  group('barres d\'une semaine', () {
    test('chacune sur la plus haute ligne libre sur tous ses jours', () {
      final bars = weekBars([
        item(0, days(3, 3)),
        item(1, days(2, 4)),
        item(2, days(5, 6)),
        item(3, hours(3, 9, 0, 10, 0)),
        item(4, days(1, 1)),
      ], monday);

      // By first day, the longest first, whole days before times.
      expect(
        [for (final bar in bars) (bar.item.title, bar.lane)],
        [
          ('Ligne 5', 0),
          ('Ligne 2', 0),
          ('Ligne 1', 1),
          ('Ligne 4', 2),
          ('Ligne 3', 0),
        ],
      );
      expect([for (final bar in bars) bar.firstColumn], [1, 2, 3, 3, 5]);
      expect([for (final bar in bars) bar.lastColumn], [1, 4, 3, 3, 6]);
    });

    test('une ligne qui déborde de la semaine y est coupée, les autres '
        'semaines ne la voient pas', () {
      final salon = item(
        0,
        EventValue.allDay(DateValue(2026, 11, 26), DateValue(2026, 12, 8)),
      );
      final bars = weekBars([
        salon,
        item(1, days(6, 9)),
        item(2, days(20, 29, month: 11)),
        item(3, days(7, 7)),
      ], monday);

      expect([for (final bar in bars) bar.item.title], ['Ligne 1', 'Ligne 2']);
      final (whole, sunday) = (bars[0], bars[1]);
      expect((whole.firstColumn, whole.lastColumn), (0, 6));
      expect(whole.continuesBefore, isTrue);
      expect(whole.continuesAfter, isTrue);
      expect(whole.daysBeforeThisWeek, 4);
      expect((sunday.firstColumn, sunday.lastColumn), (6, 6));
      expect(sunday.continuesBefore, isFalse);
      expect(sunday.continuesAfter, isTrue);

      // A row that ends on Sunday or starts on Monday does not continue.
      final exact = weekBars([
        item(0, days(30, 30, month: 11)),
        item(1, days(6, 6)),
      ], monday);
      expect(exact.map((bar) => bar.continuesBefore), [false, false]);
      expect(exact.map((bar) => bar.continuesAfter), [false, false]);
    });

    test('une ligne commencée le lundi d\'une semaine passée continue, comme '
        'une ligne qui finit le dimanche d\'une semaine suivante', () {
      final fromMonday = item(
        0,
        EventValue.allDay(DateValue(2026, 11, 23), DateValue(2026, 12, 2)),
      );
      final toSunday = item(
        1,
        EventValue.allDay(DateValue(2026, 11, 25), DateValue(2026, 12, 6)),
      );

      final previousWeek = weekBars([
        fromMonday,
        toSunday,
      ], DateValue(2026, 11, 23));
      expect(previousWeek.map((bar) => bar.continuesBefore), [false, false]);
      expect(previousWeek.map((bar) => bar.continuesAfter), [true, true]);

      final thisWeek = weekBars([fromMonday, toSunday], monday);
      expect(thisWeek.map((bar) => bar.continuesBefore), [true, true]);
      expect(thisWeek.map((bar) => bar.continuesAfter), [false, false]);
    });

    test('tout tient : rien n\'est annoncé', () {
      final bars = weekBars([item(0, days(2, 4)), item(1, days(3, 3))], monday);

      final fitted = fitWeek(bars, 2);

      expect(fitted.shown, hasLength(2));
      expect(fitted.hiddenByColumn, everyElement(0));
    });

    test('une case trop petite garde sa dernière ligne pour annoncer le '
        'reste', () {
      final bars = weekBars([
        item(0, days(3, 3)),
        item(1, days(3, 3)),
        item(2, days(3, 3)),
        item(3, days(5, 5)),
      ], monday);

      final fitted = fitWeek(bars, 2);

      expect(
        [for (final bar in fitted.shown) bar.item.title],
        ['Ligne 1', 'Ligne 4'],
      );
      expect(fitted.hiddenByColumn, [0, 0, 0, 2, 0, 0, 0]);
    });

    test('une barre qui ne tient pas sur l\'un de ses jours est annoncée sur '
        'chacun', () {
      final bars = weekBars([
        item(0, days(1, 2)),
        item(1, days(2, 4)),
        item(2, days(2, 2)),
      ], monday);
      expect([for (final bar in bars) bar.lane], [0, 1, 2]);

      final fitted = fitWeek(bars, 2);

      // Wednesday needs three lanes: its last slot announces the rest, which
      // hides "Ligne 2" (2 to 4 December) on Thursday and Friday too, though
      // they had room for it.
      expect([for (final bar in fitted.shown) bar.item.title], ['Ligne 1']);
      expect(fitted.hiddenByColumn, [0, 0, 2, 1, 1, 0, 0]);
    });

    test('sans place pour une seule ligne, tout est annoncé', () {
      final bars = weekBars([item(0, days(2, 4)), item(1, days(3, 3))], monday);

      final fitted = fitWeek(bars, 0);

      expect(fitted.shown, isEmpty);
      expect(fitted.hiddenByColumn, [0, 0, 1, 2, 1, 0, 0]);
    });
  });

  group('heures d\'un jour', () {
    List<(String, int, int)> sides(List<TimedBlock> blocks) => [
      for (final block in blocks) (block.item.title, block.side, block.sides),
    ];

    test('une ligne seule prend toute la largeur', () {
      expect(
        sides(
          timedBlocks([item(0, hours(3, 9, 0, 10, 0))], minimumMinutes: 30),
        ),
        [('Ligne 1', 0, 1)],
      );
    });

    test('celles qui se chevauchent se partagent la largeur', () {
      final blocks = timedBlocks([
        item(0, hours(3, 9, 0, 11, 30)),
        item(1, hours(3, 10, 0, 12, 0)),
        item(2, hours(3, 14, 0, 15, 0)),
      ], minimumMinutes: 30);

      expect(sides(blocks), [
        ('Ligne 1', 0, 2),
        ('Ligne 2', 1, 2),
        ('Ligne 3', 0, 1),
      ]);
    });

    test('une place libérée est reprise, dans le même groupe', () {
      // 9:00–10:00 and 9:30–11:00 overlap, 10:00–10:30 overlaps the second
      // only: it takes the place of the first.
      final blocks = timedBlocks([
        item(0, hours(3, 9, 0, 10, 0)),
        item(1, hours(3, 9, 30, 11, 0)),
        item(2, hours(3, 10, 0, 10, 30)),
      ], minimumMinutes: 30);

      expect(sides(blocks), [
        ('Ligne 1', 0, 2),
        ('Ligne 2', 1, 2),
        ('Ligne 3', 0, 2),
      ]);
    });

    test('une ligne courte est comptée sur sa hauteur minimale', () {
      final blocks = timedBlocks([
        item(0, hours(3, 9, 0, 9, 0)),
        item(1, hours(3, 9, 15, 10, 0)),
      ], minimumMinutes: 30);

      expect(sides(blocks), [('Ligne 1', 0, 2), ('Ligne 2', 1, 2)]);
    });

    test('une ligne qui finit à minuit va jusqu\'en bas du jour', () {
      final late = item(
        0,
        EventValue.timed(DateTime(2026, 12, 3, 22), DateTime(2026, 12, 4)),
      );

      expect(late.placedAtItsTime, isTrue);
      expect((late.startMinute, late.endMinute), (22 * 60, 24 * 60));
    });
  });

  group('période après un dépôt', () {
    final threeDays = item(0, days(2, 4));
    final morning = item(1, hours(3, 9, 0, 11, 30));
    final night = item(
      2,
      EventValue.timed(DateTime(2026, 12, 5, 22), DateTime(2026, 12, 6, 2)),
    );
    final content = CalendarContent(
      items: [threeDays, morning, night],
      hover: ValueNotifier(null),
      endsCanMove: true,
      isSelected: (_) => false,
      onTap: null,
      onDrop: (drag, day, {minute}) {},
      onPointerDownOnEmptySpot: () {},
      onEmptySpotTapped: (day, time, position) {},
    );
    CalendarDrag move(CalendarItem item, {int grabbedDay = 0}) =>
        CalendarDrag.move(item.row.id, placedAtItsTime: item.placedAtItsTime)
          ..grabbedDayOffset = grabbedDay;
    CalendarDrag end(CalendarItem item) =>
        CalendarDrag.end(item.row.id, placedAtItsTime: item.placedAtItsTime);

    test('déplacée, une barre arrive sous le pointeur par le jour saisi', () {
      expect(
        content.periodAfter(
          move(threeDays, grabbedDay: 1),
          DateValue(2026, 12, 10),
        ),
        days(9, 11),
      );
    });

    test('déplacé sur un jour, un bloc garde ses heures ; dans les heures, il '
        'commence où arrive son haut', () {
      expect(
        content.periodAfter(move(morning), DateValue(2026, 12, 8)),
        hours(8, 9, 0, 11, 30),
      );
      expect(
        content.periodAfter(
          move(morning),
          DateValue(2026, 12, 4),
          minute: 14 * 60 + 15,
        ),
        hours(4, 14, 15, 16, 45),
      );
    });

    test('une barre déposée dans les heures ne change que de jour', () {
      expect(
        content.periodAfter(
          move(threeDays),
          DateValue(2026, 12, 7),
          minute: 600,
        ),
        days(7, 9),
      );
    });

    test('la fin d\'une barre va au jour visé, jamais avant le premier', () {
      expect(
        content.periodAfter(end(threeDays), DateValue(2026, 12, 10)),
        days(2, 10),
      );
      expect(
        content.periodAfter(end(threeDays), DateValue(2026, 12, 3)),
        days(2, 3),
      );
      expect(
        content.periodAfter(end(threeDays), DateValue(2026, 11, 28)),
        days(2, 2),
      );
    });

    test('la fin d\'une barre à heure garde son heure', () {
      expect(
        content.periodAfter(end(night), DateValue(2026, 12, 8)),
        EventValue.timed(DateTime(2026, 12, 5, 22), DateTime(2026, 12, 8, 2)),
      );
    });

    test('la fin d\'un bloc va au quart d\'heure visé, le même jour, un quart '
        'd\'heure au moins après le début', () {
      expect(
        content.periodAfter(
          end(morning),
          DateValue(2026, 12, 6),
          minute: 13 * 60,
        ),
        hours(3, 9, 0, 13, 0),
      );
      expect(
        content.periodAfter(
          end(morning),
          DateValue(2026, 12, 3),
          minute: 8 * 60,
        ),
        hours(3, 9, 0, 9, 15),
      );
      expect(
        content.periodAfter(
          end(morning),
          DateValue(2026, 12, 3),
          minute: 24 * 60,
        ),
        EventValue.timed(DateTime(2026, 12, 3, 9), DateTime(2026, 12, 4)),
      );
    });

    test('une ligne inconnue n\'a pas de période', () {
      expect(
        content.periodAfter(
          CalendarDrag.move(const RowId('autre'), placedAtItsTime: false),
          monday,
        ),
        isNull,
      );
    });

    test('pendant le glisser, la période montrée est celle du dépôt', () {
      expect(content.hoveredPeriod(), isNull);
      content.hover.value = (
        drag: end(threeDays),
        day: DateValue(2026, 12, 5),
        minute: null,
        inHours: false,
      );
      expect(content.hoveredPeriod(), days(2, 5));
    });
  });

  group('nouveau début', () {
    test('des journées commencent au jour visé, jamais après le dernier', () {
      expect(
        startingOn(days(2, 4), DateValue(2026, 11, 30)),
        EventValue.allDay(DateValue(2026, 11, 30), DateValue(2026, 12, 4)),
      );
      expect(startingOn(days(2, 4), DateValue(2026, 12, 3)), days(3, 4));
      expect(startingOn(days(2, 4), DateValue(2026, 12, 9)), days(4, 4));
    });

    test('avec les heures, le début garde son heure, un quart d\'heure au '
        'moins avant la fin', () {
      expect(
        startingOn(hours(3, 9, 0, 17, 0), DateValue(2026, 12, 1)),
        EventValue.timed(DateTime(2026, 12, 1, 9), DateTime(2026, 12, 3, 17)),
      );
      expect(
        startingOn(
          EventValue.timed(DateTime(2026, 12, 3, 22), DateTime(2026, 12, 5, 2)),
          DateValue(2026, 12, 5),
        ),
        EventValue.timed(
          DateTime(2026, 12, 5, 1, 45),
          DateTime(2026, 12, 5, 2),
        ),
      );
    });
  });

  test('une borne laissée à son jour ne change pas, même à moins '
      'd\'un quart d\'heure de l\'autre', () {
    final short = hours(3, 9, 0, 9, 5);
    final moment = hours(3, 9, 0, 9, 0);
    final sameDay = DateValue(2026, 12, 3);
    for (final period in [short, moment]) {
      expect(endingOn(period, sameDay), period);
      expect(startingOn(period, sameDay), period);
    }
    // Held back by the other bound, it stays on its own day.
    expect(endingOn(short, DateValue(2026, 11, 30)), short);
    expect(startingOn(short, DateValue(2026, 12, 6)), short);
  });

  group('période affichée', () {
    late ProviderContainer container;
    const sheetId = SheetId('s');

    setUp(() => container = ProviderContainer(overrides: [fixedClock]));
    tearDown(() => container.dispose());

    CalendarPeriod period() => container.read(calendarPeriodProvider(sheetId));
    CalendarPeriodState state() =>
        container.read(calendarPeriodProvider(sheetId).notifier);

    test('le mois d\'aujourd\'hui, au départ', () {
      final today = DateValue.fromDateTime(testNow);
      expect(period().scale, CalendarScale.month);
      expect(period().day, today);
    });

    test('les flèches passent d\'un mois ou d\'une semaine à l\'autre', () {
      state().show(DateTime(2026, 12, 3));
      state().shift(1);
      expect(period().day, DateValue(2027, 1, 1));
      state().shift(-2);
      expect(period().day, DateValue(2026, 11, 1));

      state().setScale(CalendarScale.week);
      state().show(DateTime(2026, 12, 3));
      state().shift(1);
      expect(period().day, DateValue(2026, 12, 10));
      state().shift(-2);
      expect(period().day, DateValue(2026, 11, 26));
    });

    test('d\'un mois à la semaine : celle d\'aujourd\'hui dans son mois, la '
        'première sinon', () {
      final today = DateValue.fromDateTime(testNow);
      state().show(DateTime(today.date.year, today.date.month));
      state().setScale(CalendarScale.week);
      expect(period(), (scale: CalendarScale.week, day: today));

      state().setScale(CalendarScale.month);
      state().show(DateTime(today.date.year + 1, 3));
      state().setScale(CalendarScale.week);
      expect(period().day, DateValue(today.date.year + 1, 3, 1));
    });
  });
}
