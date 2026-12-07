import 'package:excellium_app/features/timeline/timeline_layout.dart';
import 'package:excellium_app/features/timeline/timeline_view.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart' show fixedClock, testNow;

/// Thursday 3 December 2026 is the day of most cases.
final thursday = DateValue(2026, 12, 3);

EventValue days(DateValue first, DateValue last) =>
    EventValue.allDay(first, last);

DateValue december(int day) => DateValue(2026, 12, day);

void main() {
  group('période affichée', () {
    test('deux semaines par jour, à partir du lundi', () {
      final range = TimelineRange.from(TimelineScale.days, thursday);

      expect(range.first, DateValue(2026, 11, 30));
      expect(range.dayCount, 14);
      expect(range.last, december(13));
      expect(range.end, DateTime.utc(2026, 12, 14));
      expect(range.label, '30 nov. – 13 déc. 2026');
      expect(range.contains(december(13)), isTrue);
      expect(range.contains(december(14)), isFalse);
      expect(range.contains(DateValue(2026, 11, 29)), isFalse);
    });

    test('douze semaines par semaine, à partir du lundi', () {
      final range = TimelineRange.from(TimelineScale.weeks, thursday);

      expect(range.first, DateValue(2026, 11, 30));
      expect(range.dayCount, 84);
      expect(range.last, DateValue(2027, 2, 21));
      expect(range.label, '30 nov. 2026 – 21 févr. 2027');
    });

    test('douze mois par mois, à partir du premier', () {
      final range = TimelineRange.from(TimelineScale.months, thursday);

      expect(range.first, december(1));
      expect(range.dayCount, 365);
      expect(range.last, DateValue(2027, 11, 30));
      expect(range.label, 'Décembre 2026 – novembre 2027');
    });

    test('décalée d\'un jour, d\'une semaine ou d\'un mois par colonne ; par '
        'jour, elle commence n\'importe quel jour', () {
      final byDay = TimelineRange.from(TimelineScale.days, thursday).movedBy(3);
      expect(byDay.first, thursday);
      expect(byDay.dayCount, 14);
      expect(byDay.label, '3 – 16 décembre 2026');
      expect(byDay.units.first.label, 'jeu. 3');

      final byWeek = TimelineRange.from(
        TimelineScale.weeks,
        thursday,
      ).movedBy(-2);
      expect(byWeek.first, DateValue(2026, 11, 16));
      expect(byWeek.dayCount, 84);

      // Twelve months still, however long they are.
      final byMonth = TimelineRange.from(
        TimelineScale.months,
        thursday,
      ).movedBy(2);
      expect(byMonth.first, DateValue(2027, 2, 1));
      expect(byMonth.last, DateValue(2028, 1, 31));
    });
  });

  group('axe', () {
    test('par jour : les jours, sous leurs mois', () {
      final range = TimelineRange.from(TimelineScale.days, thursday);

      expect(range.units.map((unit) => unit.label).take(3), [
        'lun. 30',
        'mar. 1',
        'mer. 2',
      ]);
      expect(range.units, hasLength(14));
      expect(range.units.map((unit) => unit.days), everyElement(1));
      expect(
        [for (final group in range.groups) (group.label, group.days)],
        [('Novembre 2026', 1), ('Décembre 2026', 13)],
      );
    });

    test('par semaine : les lundis, sous leurs mois coupés aux bords', () {
      final range = TimelineRange.from(TimelineScale.weeks, thursday);

      expect(range.units.map((unit) => unit.label).take(3), [
        '30 nov.',
        '7 déc.',
        '14 déc.',
      ]);
      expect(range.units, hasLength(12));
      expect(range.units.map((unit) => unit.days), everyElement(7));
      expect(
        [for (final group in range.groups) (group.label, group.days)],
        [
          ('Novembre 2026', 1),
          ('Décembre 2026', 31),
          ('Janvier 2027', 31),
          ('Février 2027', 21),
        ],
      );
    });

    test('par mois : les mois, sous leurs années', () {
      final range = TimelineRange.from(TimelineScale.months, thursday);

      expect(range.units.map((unit) => unit.label), [
        'déc.',
        'janv.',
        'févr.',
        'mars',
        'avr.',
        'mai',
        'juin',
        'juil.',
        'août',
        'sept.',
        'oct.',
        'nov.',
      ]);
      expect(range.units.map((unit) => unit.days), [
        31,
        31,
        28,
        31,
        30,
        31,
        30,
        31,
        31,
        30,
        31,
        30,
      ]);
      expect(
        [for (final group in range.groups) (group.label, group.days)],
        [('2026', 31), ('2027', 334)],
      );
    });
  });

  group('place d\'une ligne', () {
    final range = TimelineRange.from(TimelineScale.days, thursday);
    TimelinePlace place(EventValue period, {bool milestone = false}) =>
        placeOf(period, range, milestone: milestone);

    test('des journées vont de minuit du premier jour à minuit après le '
        'dernier', () {
      final bar = place(days(december(2), december(4))) as TimelineBar;

      expect((bar.start, bar.end), (2.0, 5.0));
      expect((bar.cutBefore, bar.cutAfter), (false, false));
    });

    test('des heures tombent entre deux jours', () {
      final bar = place(
        EventValue.timed(DateTime(2026, 12, 3, 9), DateTime(2026, 12, 3, 17)),
      ) as TimelineBar;

      expect(bar.start, 3.375);
      expect(bar.end, closeTo(3 + 17 / 24, 1e-9));
    });

    test('une ligne qui déborde est coupée aux bords', () {
      final before =
          place(days(DateValue(2026, 11, 26), december(1))) as TimelineBar;
      final after = place(days(december(12), december(20))) as TimelineBar;

      expect((before.start, before.end), (0.0, 2.0));
      expect((before.cutBefore, before.cutAfter), (true, false));
      expect((after.start, after.end), (12.0, 14.0));
      expect((after.cutBefore, after.cutAfter), (false, true));
    });

    test('une ligne hors de la période est avant ou après', () {
      expect(
        place(days(DateValue(2026, 11, 20), DateValue(2026, 11, 29))),
        isA<TimelineBefore>(),
      );
      expect(place(days(december(14), december(15))), isA<TimelineAfter>());
    });

    test('une date est un jalon au milieu de son jour', () {
      final milestone = place(
        days(december(4), december(4)),
        milestone: true,
      ) as TimelineMilestone;

      expect(milestone.center, 4.5);
      expect(
        place(days(december(20), december(20)), milestone: true),
        isA<TimelineAfter>(),
      );
    });

    test('le jour sous le pointeur reste dans la période', () {
      expect(dayAt(range, 2.7), december(2));
      expect(dayAt(range, -1), DateValue(2026, 11, 30));
      expect(dayAt(range, 20), december(13));
    });
  });

  test('le texte court d\'une période n\'écrit l\'année que si elle '
      'change', () {
    String label(EventValue period, {int year = 2026}) =>
        shortPeriodLabel(period, year: year);

    expect(label(days(december(4), december(4))), '4 déc.');
    expect(label(days(december(4), december(6))), '4 – 6 déc.');
    expect(
      label(days(DateValue(2026, 11, 28), december(3))),
      '28 nov. – 3 déc.',
    );
    expect(
      label(days(december(28), DateValue(2027, 1, 3))),
      '28 déc. – 3 janv. 2027',
    );
    expect(
      label(
        EventValue.timed(
          DateTime(2026, 12, 4, 9),
          DateTime(2026, 12, 4, 11, 30),
        ),
      ),
      '4 déc., 09:00 – 11:30',
    );
    expect(
      label(
        EventValue.timed(DateTime(2026, 12, 4, 22), DateTime(2026, 12, 5, 2)),
      ),
      '4 déc. 22:00 – 5 déc. 02:00',
    );
    expect(
      label(
        EventValue.timed(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 9)),
      ),
      '4 déc., 09:00',
    );
    expect(label(days(december(4), december(4)), year: 2027), '4 déc. 2026');
  });

  group('navigation', () {
    late ProviderContainer container;
    const sheetId = SheetId('s');

    setUp(() => container = ProviderContainer(overrides: [fixedClock]));
    tearDown(() => container.dispose());

    TimelinePeriod period() => container.read(timelinePeriodProvider(sheetId));
    TimelinePeriodState state() =>
        container.read(timelinePeriodProvider(sheetId).notifier);
    DateValue first() => TimelinePeriodState.rangeOf(period()).first;

    test('par semaine, autour d\'aujourd\'hui, au départ', () {
      expect(period().scale, TimelineScale.weeks);
      expect(period().focus, DateValue.fromDateTime(testNow));
    });

    test('la période montre un peu de ce qui précède le jour visé', () {
      state().show(thursday);
      expect(first(), DateValue(2026, 11, 16));

      state().setScale(TimelineScale.days);
      expect(first(), DateValue(2026, 11, 30));

      state().setScale(TimelineScale.months);
      expect(first(), DateValue(2026, 10, 1));
      // The day aimed at stays the same from one scale to another.
      expect(period().focus, thursday);
    });

    test('les flèches avancent d\'une semaine, de quatre semaines ou de trois '
        'mois', () {
      state().show(thursday);
      state().setScale(TimelineScale.days);
      state().shift(1);
      expect(period().focus, december(10));

      state().setScale(TimelineScale.weeks);
      state().shift(-1);
      expect(period().focus, DateValue(2026, 11, 12));

      state().setScale(TimelineScale.months);
      state().shift(1);
      expect(period().focus, DateValue(2027, 2, 1));
    });

    test(
      'la molette décale la période d\'une colonne, que les flèches '
      'gardent ; une autre échelle part de là ; « Aujourd\'hui » l\'oublie',
      () {
        state().show(thursday);
        state().setScale(TimelineScale.days);
        state().scroll(3);
        expect(first(), thursday);

        state().shift(1);
        expect(first(), december(10));

        // The days shown first by day, 13 December, are then the day aimed at.
        state().setScale(TimelineScale.weeks);
        expect(period().focus, december(13));
        expect(period().scrolledColumns, 0);
        expect(first(), DateValue(2026, 11, 23));

        state().scroll(-1);
        expect(first(), DateValue(2026, 11, 16));

        state().show(thursday);
        expect(period().scrolledColumns, 0);
        expect(first(), DateValue(2026, 11, 16));
      },
    );

    test('par mois, une autre échelle part du premier du mois atteint', () {
      state().show(DateValue(2026, 12, 31));
      state().setScale(TimelineScale.months);
      state().scroll(2);
      expect(first(), december(1));

      state().setScale(TimelineScale.days);
      expect(period().focus, DateValue(2027, 2, 1));
      expect(first(), DateValue(2027, 2, 1));
    });
  });
}
