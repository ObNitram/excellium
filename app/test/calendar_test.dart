import 'package:excellium_app/features/calendar/calendar_view.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// "Échéance" is the Event column of the calendar: "Maquette" from 2 to 4
/// December, "Import CSV" on 3 December from 9:00 to 11:30, "Atelier client" on
/// 4 December from 14:00 to 15:00. December 2026 starts on a Tuesday; its first
/// week goes from Monday 30 November to Sunday 6 December.
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async {
    book = await Workbook.create();
    await book.service.changeColumnType(
      await book.column('Échéance'),
      ColumnType.event,
    );
    await setDue(book, 0, days(2, 4));
    await setDue(book, 1, hours(3, 9, 0, 11, 30));
    await setDue(book, 2, hours(4, 14, 0, 15, 0));
  });
  tearDown(() => book.store.close());

  CalendarPeriodState period() =>
      container.read(calendarPeriodProvider(book.tasks.id).notifier);

  /// Outside December: going from December to the weeks shows its first week,
  /// rather than the week of today.
  DateTime today() => DateTime(2026, 11, 16);

  Future<void> openDecember(
    WidgetTester tester, {
    Size? size,
    List<Override> overrides = const [],
  }) async {
    container = size == null
        ? await pumpApp(tester, book.store, clock: today, overrides: overrides)
        : await pumpApp(
            tester,
            book.store,
            size: size,
            clock: today,
            overrides: overrides,
          );
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Affichage : '));
    await tester.pumpAndSettle();
    await tester.tap(inPanel('Calendrier'));
    await tester.pumpAndSettle();
    period().show(DateTime(2026, 12));
    await tester.pumpAndSettle();
  }

  /// The week of 30 November to 6 December.
  Future<void> openFirstWeek(WidgetTester tester) async {
    await openDecember(tester);
    await tester.tap(find.text('Semaine'));
    await tester.pumpAndSettle();
    period().show(DateTime(2026, 12, 3));
    await tester.pumpAndSettle();
  }

  /// The number of the day in the month, or its header in the week.
  Finder day(int dayOfDecember) => find.bySemanticsLabel(
    '${dayOfDecember.toString().padLeft(2, '0')}/12/2026',
  );

  /// The draggable label of a row: a bar, or a block of the hours.
  Finder label(String title) => find
      .ancestor(
        of: find.textContaining(title),
        matching: find.byWidgetPredicate((widget) => widget is Draggable),
      )
      .first;

  Finder endOf(String title) => find.bySemanticsLabel('Fin de $title');

  Future<CellValue?> due(int rowIndex) => book.cell(rowIndex, 'Échéance');

  /// [whileDragging] runs with the row over [to], before it is dropped.
  Future<void> drag(
    WidgetTester tester,
    Offset from,
    Offset to, {
    Future<void> Function()? whileDragging,
  }) async {
    final gesture = await tester.startGesture(from);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(Offset.lerp(from, to, 0.5)!);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(to);
    await tester.pump(const Duration(milliseconds: 50));
    await whileDragging?.call();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// Under the number of the day, in its empty part.
  Offset inside(WidgetTester tester, int dayOfDecember) =>
      tester.getCenter(day(dayOfDecember)) + const Offset(30, 60);

  group('mois', () {
    testWidgets('un événement sur plusieurs jours est une barre qui les '
        'couvre', (tester) async {
      await openDecember(tester);

      final bar = tester.getRect(label('Maquette'));
      expect(bar.left, lessThan(tester.getRect(day(2)).right));
      expect(bar.right, greaterThan(tester.getRect(day(4)).right));
      expect(bar.right, lessThan(tester.getRect(day(5)).left));
      // A row with a time shows it before its title.
      expect(find.text('09:00 Import CSV'), findsOne);
      expect(find.text('14:00 Atelier client'), findsOne);
    });

    testWidgets('une barre sur deux semaines y est coupée', (tester) async {
      await setDue(book, 0, days(5, 9));
      await openDecember(tester);

      expect(find.text('Maquette'), findsNWidgets(2));
      final first = tester.getRect(label('Maquette'));
      final second = tester.getRect(
        find
            .ancestor(
              of: find.text('Maquette').last,
              matching: find.byWidgetPredicate((widget) => widget is Draggable),
            )
            .first,
      );
      expect(first.left, lessThan(tester.getRect(day(5)).right));
      expect(first.right, greaterThan(tester.getRect(day(6)).right));
      expect(second.left, lessThan(tester.getRect(day(7)).right));
      expect(second.right, greaterThan(tester.getRect(day(9)).right));
      expect(second.right, lessThan(tester.getRect(day(10)).left));
      // Its end can only be moved on its last week.
      expect(endOf('Maquette'), findsOne);
      expect(
        tester.getCenter(endOf('Maquette')).dy,
        moreOrLessEquals(second.center.dy, epsilon: 1),
      );
    });

    testWidgets('une barre qui ne tient pas est annoncée sur chacun de ses '
        'jours', (tester) async {
      await setDue(
        book,
        2,
        EventValue.allDay(DateValue(2026, 12, 3), DateValue(2026, 12, 3)),
      );
      await openDecember(tester, size: const Size(1440, 700));

      expect(find.text('Maquette'), findsNothing);
      expect(find.text('+ 1 autre'), findsNWidgets(2));
      expect(find.text('+ 3 autres'), findsOne);
      expect(tester.takeException(), isNull);
    });

    testWidgets('les lignes masquées par les filtres sont comptées', (
      tester,
    ) async {
      await openDecember(tester);

      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(
            (await book.column('Tâche')).id,
            const TextContains('maq'),
          );
      await tester.pumpAndSettle();

      expect(find.text('2 lignes masquées par les filtres'), findsOne);
      expect(find.text('Maquette'), findsOne);
      expect(find.text('09:00 Import CSV'), findsNothing);
    });
  });

  group('semaine', () {
    testWidgets('passer à la semaine, puis d\'une semaine à l\'autre', (
      tester,
    ) async {
      await openFirstWeek(tester);

      expect(find.text('30 nov. – 6 déc. 2026'), findsOne);
      await tester.tap(find.byTooltip('Semaine précédente'));
      await tester.pumpAndSettle();
      expect(find.text('23 – 29 novembre 2026'), findsOne);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Semaine suivante'));
        await tester.pumpAndSettle();
      }
      expect(find.text('7 – 13 décembre 2026'), findsOne);

      await tester.tap(find.text('Mois'));
      await tester.pumpAndSettle();
      expect(find.text('Décembre 2026'), findsOne);
      expect(find.byTooltip('Mois suivant'), findsOne);
    });

    testWidgets('les journées dans la bande, les heures à leur place', (
      tester,
    ) async {
      await openFirstWeek(tester);

      final journee = tester.getRect(find.text('Journée'));
      final bar = tester.getRect(label('Maquette'));
      expect(bar.center.dy, moreOrLessEquals(journee.center.dy, epsilon: 10));
      expect(bar.left, lessThan(tester.getRect(day(2)).right));
      expect(bar.right, greaterThan(tester.getRect(day(4)).right));

      // The labels of the hours are centered on their line.
      final block = tester.getRect(label('Import CSV'));
      expect(
        block.top,
        moreOrLessEquals(tester.getCenter(find.text('09:00')).dy, epsilon: 2),
      );
      expect(
        block.bottom,
        moreOrLessEquals(
          tester.getCenter(find.text('11:00')).dy + 24,
          epsilon: 2,
        ),
      );
      expect(block.left, greaterThan(tester.getRect(day(3)).left - 10));
      expect(block.right, lessThan(tester.getRect(day(4)).left));
      expect(find.text('09:00 – 11:30'), findsOne);
    });

    testWidgets('celles qui se chevauchent sont côte à côte', (tester) async {
      await setDue(book, 2, hours(3, 10, 0, 12, 0));
      await openFirstWeek(tester);

      final first = tester.getRect(label('Import CSV'));
      final second = tester.getRect(label('Atelier client'));
      expect(first.right, lessThanOrEqualTo(second.left));
      expect(first.top, lessThan(second.top));
      expect(second.right, lessThan(tester.getRect(day(4)).left));
    });

    testWidgets('une ligne à heure sur plusieurs jours va dans la bande', (
      tester,
    ) async {
      await setDue(
        book,
        2,
        EventValue.timed(DateTime(2026, 12, 5, 22), DateTime(2026, 12, 6, 2)),
      );
      await openFirstWeek(tester);

      final bar = tester.getRect(label('Atelier client'));
      expect(find.text('22:00 Atelier client'), findsOne);
      expect(bar.center.dy, lessThan(tester.getRect(label('Import CSV')).top));
    });

    testWidgets('elle s\'ouvre sur la matinée', (tester) async {
      await openFirstWeek(tester);

      final journee = tester.getRect(find.text('Journée'));
      // 7:30 at the top: 8:00 just below the band, midnight out of sight.
      expect(
        tester.getCenter(find.text('08:00')).dy - journee.top,
        inInclusiveRange(30, 80),
      );
      expect(find.text('01:00').hitTestable(), findsNothing);
    });

    testWidgets('à l\'étroit, l\'en-tête passe à la ligne et chaque jour '
        'garde son numéro, sans déborder', (tester) async {
      await openDecember(tester, size: const Size(400, 900));
      await tester.tap(find.text('Semaine'));
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.text('Aujourd\'hui')).dy,
        greaterThan(
          tester.getBottomLeft(find.byTooltip('Semaine précédente')).dy,
        ),
      );
      expect(find.text('30').hitTestable(), findsOne);
    });
  });

  group('déplacer', () {
    testWidgets('une barre arrive sous le pointeur par le jour saisi', (
      tester,
    ) async {
      await openDecember(tester);

      final bar = tester.getRect(label('Maquette'));
      await drag(
        tester,
        Offset(bar.left + bar.width / 2, bar.center.dy),
        inside(tester, 10),
      );

      expect(await due(0), days(9, 11));
    });

    testWidgets('lâché sur un autre jour, il ne revient pas à son ancienne '
        'place le temps que la base le renvoie', (tester) async {
      await openDecember(tester, overrides: [rowsReadAgainLater(book.store)]);
      final bar = tester.getRect(label('Maquette'));
      bool inSecondWeek() => find
          .text('Maquette')
          .evaluate()
          .every(
            (element) =>
                tester
                    .getCenter(find.byElementPredicate((e) => e == element))
                    .dy >
                tester.getRect(day(7)).top,
          );

      final gesture = await tester.startGesture(
        Offset(bar.left + bar.width / 2, bar.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(inside(tester, 10));
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pump();
      expect(inSecondWeek(), isTrue);

      await tester.pumpAndSettle();
      expect(inSecondWeek(), isTrue);
      expect(await due(0), days(9, 11));
    });

    testWidgets('dans les heures, un bloc commence au quart d\'heure où '
        'arrive son haut, montré pendant le glisser', (tester) async {
      await openFirstWeek(tester);

      final block = tester.getCenter(label('Import CSV'));
      final dayWidth =
          tester.getCenter(day(4)).dx - tester.getCenter(day(3)).dx;
      await drag(
        tester,
        block,
        block + Offset(dayWidth, 48),
        whileDragging: () async => expect(find.text('10:00 – 12:30'), findsOne),
      );

      expect(await due(1), hours(4, 10, 0, 12, 30));
    });

    testWidgets('une barre déposée dans les heures ne change que de jour', (
      tester,
    ) async {
      await openFirstWeek(tester);

      final bar = tester.getRect(label('Maquette'));
      await drag(
        tester,
        Offset(bar.left + 10, bar.center.dy),
        Offset(
          tester.getCenter(find.bySemanticsLabel('30/11/2026')).dx,
          tester.getCenter(find.text('12:00')).dy,
        ),
      );

      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 11, 30), DateValue(2026, 12, 2)),
      );
    });
  });

  group('allonger', () {
    testWidgets('le bord droit d\'une barre va jusqu\'au jour visé, même dans '
        'une autre semaine', (tester) async {
      await openDecember(tester);

      await drag(
        tester,
        tester.getCenter(endOf('Maquette')),
        inside(tester, 10),
      );
      expect(await due(0), days(2, 10));

      // The handle is now on the second week.
      await drag(
        tester,
        tester.getCenter(endOf('Maquette')),
        inside(tester, 3),
      );
      expect(await due(0), days(2, 3));
    });

    testWidgets('le bord bas d\'un bloc va au quart d\'heure visé, un quart '
        'd\'heure au moins après le début', (tester) async {
      await openFirstWeek(tester);

      final end = tester.getCenter(endOf('Atelier client'));
      await drag(
        tester,
        end,
        end + const Offset(0, 72),
        whileDragging: () async => expect(find.text('14:00 – 16:30'), findsOne),
      );
      expect(await due(2), hours(4, 14, 0, 16, 30));

      final longer = tester.getCenter(endOf('Atelier client'));
      // Even dropped on another day, the end stays on its day.
      await drag(tester, longer, longer + const Offset(-300, -300));
      expect(await due(2), hours(4, 14, 0, 14, 15));
    });

    testWidgets('une colonne Date n\'a pas de bord à tirer', (tester) async {
      await book.service.changeColumnType(
        await book.column('Échéance'),
        ColumnType.date,
      );
      await openDecember(tester);

      expect(find.text('Maquette'), findsOne);
      expect(find.bySemanticsLabel(RegExp('^Fin de')), findsNothing);
    });
  });

  group('créer', () {
    final titleField = find.byKey(const Key('new-row-title'));

    testWidgets('un clic sur un jour vide ouvre le panneau ; Entrée crée la '
        'ligne et la sélectionne', (tester) async {
      await openDecember(tester);

      await tester.tapAt(inside(tester, 15));
      await tester.pumpAndSettle();
      expect(inPanel('NOUVELLE LIGNE'), findsOne);
      expect(inPanel('mardi 15 décembre 2026'), findsOne);

      await tester.enterText(titleField, 'Revue');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final rows = await book.rows();
      expect(rows, hasLength(4));
      expect(await book.cell(3, 'Tâche'), const TextValue('Revue'));
      expect(await due(3), days(15, 15));
      expect(titleField, findsNothing);
      expect(find.text('Revue'), findsWidgets);
      expect(editReference('Tâche:4'), findsOne);
    });

    testWidgets('en bas de la fenêtre, le panneau s\'ouvre au-dessus du '
        'pointeur', (tester) async {
      await openDecember(tester, size: const Size(1600, 700));
      final pointer = inside(tester, 31);

      await tester.tapAt(pointer);
      await tester.pumpAndSettle();

      expect(inPanel('jeudi 31 décembre 2026'), findsOne);
      final panel = tester.getRect(find.byKey(const Key('popover-panel')));
      expect(panel.bottom, pointer.dy);
    });

    testWidgets('dans les heures, une heure à partir de la demi-heure '
        'cliquée', (tester) async {
      await openFirstWeek(tester);

      await tester.tapAt(
        Offset(
          tester.getCenter(day(1)).dx,
          tester.getCenter(find.text('10:00')).dy + 32,
        ),
      );
      await tester.pumpAndSettle();
      expect(inPanel('mardi 1 décembre 2026, 10:30 – 11:30'), findsOne);

      await tester.tap(inPanel('Créer'));
      await tester.pumpAndSettle();

      expect(await due(3), hours(1, 10, 30, 11, 30));
      expect(await book.cell(3, 'Tâche'), isNull);
      expect(find.text('Ligne 4'), findsOne);
    });

    testWidgets('dans une colonne Date, une date, même cliquée dans les '
        'heures', (tester) async {
      await book.service.changeColumnType(
        await book.column('Échéance'),
        ColumnType.date,
      );
      await openFirstWeek(tester);

      await tester.tapAt(
        Offset(
          tester.getCenter(day(1)).dx,
          tester.getCenter(find.text('10:00')).dy,
        ),
      );
      await tester.pumpAndSettle();
      expect(inPanel('mardi 1 décembre 2026'), findsOne);
      await tester.enterText(titleField, 'Point');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await due(3), DateValue(2026, 12, 1));
    });

    testWidgets('un clic qui ferme le panneau n\'en ouvre pas un autre ; '
        'Échap le ferme', (tester) async {
      await openDecember(tester);

      await tester.tapAt(inside(tester, 15));
      await tester.pumpAndSettle();
      expect(titleField, findsOne);
      await tester.tapAt(inside(tester, 22));
      await tester.pumpAndSettle();
      expect(titleField, findsNothing);
      await tester.tapAt(inside(tester, 22));
      await tester.pumpAndSettle();
      expect(inPanel('mardi 22 décembre 2026'), findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(titleField, findsNothing);

      expect(await book.rows(), hasLength(3));
    });

    testWidgets('Ctrl+Z annule la création d\'un coup', (tester) async {
      await openDecember(tester);
      await tester.tapAt(inside(tester, 15));
      await tester.pumpAndSettle();
      await tester.enterText(titleField, 'Revue');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(await book.rows(), hasLength(4));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(3));
      expect(find.text('Revue'), findsNothing);
    });
  });
}

EventValue days(int firstDay, int lastDay) => EventValue.allDay(
  DateValue(2026, 12, firstDay),
  DateValue(2026, 12, lastDay),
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

Future<void> setDue(Workbook book, int rowIndex, CellValue? value) async =>
    book.store.rows.setCell(
      (await book.rows())[rowIndex].id,
      (await book.column('Échéance')).id,
      value,
    );
