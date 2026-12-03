import 'package:excellium_app/features/editing/event_editor.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// "Échéance" (column F) is the Event column: its dates become events of a
/// whole day, 4 December for "Maquette", 11 December for "Import CSV", 27
/// November for "Atelier client".
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async {
    book = await Workbook.create();
    await book.service.changeColumnType(
      await book.column('Échéance'),
      ColumnType.event,
    );
  });
  tearDown(() => book.store.close());

  Future<void> openTasks(WidgetTester tester) async {
    container = await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  /// Before the application is shown.
  Future<void> setDue(int rowIndex, CellValue? value) async =>
      book.store.rows.setCell(
        (await book.rows())[rowIndex].id,
        (await book.column('Échéance')).id,
        value,
      );

  Future<CellValue?> due(int rowIndex) => book.cell(rowIndex, 'Échéance');

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String reference, String text) async {
    await tap(tester, cell(reference));
    await tester.enterText(cellField(reference), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  final panelOfTheEvent = find.byType(EventPanel);
  Finder inEventPanel(String text) =>
      find.descendant(of: panelOfTheEvent, matching: find.text(text));

  /// Selects the cell of the row and opens the panel of the edit bar.
  Future<void> openEventPanel(WidgetTester tester, int row) async {
    await tap(tester, cell('F$row'));
    await tap(tester, find.byTooltip('Choisir les jours et les heures'));
  }

  bool allDayIsChecked(WidgetTester tester) => tester
      .widget<AppCheckbox>(
        find.descendant(
          of: panelOfTheEvent,
          matching: find.byType(AppCheckbox),
        ),
      )
      .value;

  Finder inTimeList(String time) => find.descendant(
    of: find.byType(ListView),
    matching: find.text(time, findRichText: true),
  );

  /// In the list of times opened from the field of [bound], "Début" or "Fin".
  Future<void> pickTime(WidgetTester tester, String bound, String time) async {
    await tap(tester, find.byKey(Key('event-time-$bound')));
    await tap(tester, inTimeList(time));
  }

  /// In the calendar opened from the field of [bound].
  Future<void> pickDay(WidgetTester tester, String bound, String day) async {
    await tap(tester, find.byKey(Key('event-day-$bound')));
    await tap(tester, find.bySemanticsLabel(day));
  }

  group('affichage', () {
    testWidgets('dans la grille, comme il se saisit', (tester) async {
      await setDue(
        0,
        EventValue.timed(
          DateTime(2026, 12, 4, 9),
          DateTime(2026, 12, 4, 11, 30),
        ),
      );
      await setDue(
        1,
        EventValue.allDay(DateValue(2026, 12, 11), DateValue(2026, 12, 13)),
      );
      await openTasks(tester);

      expect(
        find.descendant(
          of: cell('F1'),
          matching: find.text('04/12/2026 09:00 – 11:30'),
        ),
        findsOne,
      );
      expect(
        find.descendant(
          of: cell('F2'),
          matching: find.text('11/12/2026 – 13/12/2026'),
        ),
        findsOne,
      );
      expect(
        find.descendant(of: cell('F3'), matching: find.text('27/11/2026')),
        findsOne,
      );
    });

    testWidgets('le type se choisit après Date, avec un exemple', (
      tester,
    ) async {
      await openTasks(tester);

      await openColumnMenu(tester, 'Échéance');
      expect(
        find.textContaining('Type : Événement', findRichText: true),
        findsOne,
      );
      // An Event column places the rows on the calendar.
      expect(find.text('Utiliser comme vue Calendrier'), findsOne);
      await closePanel(tester);

      // The example is shown by the types the column does not have.
      await openColumnMenu(tester, 'Tâche');
      await tap(tester, find.textContaining('Type : ', findRichText: true));

      final date = tester.getTopLeft(inPanel('Date'));
      final event = tester.getTopLeft(inPanel('Événement'));
      final duration = tester.getTopLeft(inPanel('Durée'));
      expect(event.dy, greaterThan(date.dy));
      expect(event.dy, lessThan(duration.dy));
      expect(inPanel('01/12 – 03/12'), findsOne);
    });

    testWidgets('une carte du kanban montre l\'événement', (tester) async {
      await setDue(
        0,
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
      );
      await openTasks(tester);

      await tap(tester, find.textContaining('Affichage : '));
      await tap(tester, inPanel('Kanban'));

      expect(find.text('Échéance : 04/12/2026 – 06/12/2026'), findsOne);
    });
  });

  group('saisie dans la case', () {
    testWidgets('des journées, ou des heures', (tester) async {
      await openTasks(tester);

      await type(tester, 'F1', 'du 04/12/2026 au 06/12/2026');
      await type(tester, 'F2', '11/12/2026 9h – 11h30');

      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
      );
      expect(
        await due(1),
        EventValue.timed(
          DateTime(2026, 12, 11, 9),
          DateTime(2026, 12, 11, 11, 30),
        ),
      );
    });

    testWidgets('la case montre le texte de l\'événement, prêt à être '
        'remplacé', (tester) async {
      await setDue(
        0,
        EventValue.timed(
          DateTime(2026, 12, 4, 9),
          DateTime(2026, 12, 4, 11, 30),
        ),
      );
      await openTasks(tester);

      await tap(tester, cell('F1'));

      final field = tester.widget<TextField>(cellField('F1'));
      expect(field.controller!.text, '04/12/2026 09:00 – 11:30');
      expect(
        tester.widget<TextField>(barField()).controller!.text,
        '04/12/2026 09:00 – 11:30',
      );
    });

    testWidgets('une saisie refusée dit pourquoi, et laisse la valeur', (
      tester,
    ) async {
      await openTasks(tester);

      await type(tester, 'F1', 'demain');
      expect(
        find.text(
          'Saisissez un jour, deux jours ou des heures, par exemple '
          '04/12/2026 – 06/12/2026 ou 04/12/2026 9:00 – 11:30.',
        ),
        findsOne,
      );

      await tester.enterText(cellField('F1'), '06/12/2026 – 04/12/2026');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('La fin de l\'événement précède son début.'), findsOne);
      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
      );
    });
  });

  group('panneau de la barre d\'édition', () {
    testWidgets('« Toute la journée » décochée donne 9:00 – 10:00 sur les '
        'mêmes jours', (tester) async {
      await setDue(
        0,
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
      );
      await openTasks(tester);
      await openEventPanel(tester, 1);

      expect(inEventPanel('ÉVÉNEMENT'), findsOne);
      expect(allDayIsChecked(tester), isTrue);
      expect(inEventPanel('04/12/2026'), findsOne);
      expect(inEventPanel('06/12/2026'), findsOne);
      expect(find.byKey(const Key('event-time-Début')), findsNothing);

      await tap(tester, inEventPanel('Toute la journée'));

      expect(
        await due(0),
        EventValue.timed(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 6, 10)),
      );
      expect(allDayIsChecked(tester), isFalse);
      expect(inEventPanel('09:00'), findsOne);
      expect(inEventPanel('10:00'), findsOne);

      // Checked again, it covers the same days.
      await tap(tester, inEventPanel('Toute la journée'));
      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
      );
    });

    testWidgets('changer l\'heure du début déplace l\'événement, qui garde sa '
        'durée', (tester) async {
      await setDue(
        0,
        EventValue.timed(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 10)),
      );
      await openTasks(tester);
      await openEventPanel(tester, 1);

      await pickTime(tester, 'Début', '09:30');

      expect(
        await due(0),
        EventValue.timed(
          DateTime(2026, 12, 4, 9, 30),
          DateTime(2026, 12, 4, 10, 30),
        ),
      );
      // The panel stays open, with the new times.
      expect(inEventPanel('09:30'), findsOne);
      expect(inEventPanel('10:30'), findsOne);
    });

    testWidgets('la fin ne propose que les heures après le début, le même '
        'jour', (tester) async {
      await setDue(
        0,
        EventValue.timed(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 10)),
      );
      await openTasks(tester);
      await openEventPanel(tester, 1);

      await tap(tester, find.byKey(const Key('event-time-Fin')));
      // The list starts at the start, at its top.
      final first = tester.getTopLeft(find.byType(ListView));
      expect(
        tester.getTopLeft(inTimeList('09:00')).dy,
        lessThan(first.dy + 30),
      );
      expect(inTimeList('08:45'), findsNothing);
      await tap(tester, inTimeList('10:45'));

      expect(
        await due(0),
        EventValue.timed(
          DateTime(2026, 12, 4, 9),
          DateTime(2026, 12, 4, 10, 45),
        ),
      );
    });

    testWidgets('changer le premier jour déplace l\'événement ; une fin '
        'avant le début le déplace pour qu\'il finisse là', (tester) async {
      await setDue(
        0,
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 6)),
      );
      await openTasks(tester);
      await openEventPanel(tester, 1);

      await pickDay(tester, 'Début', 'mercredi 9 décembre 2026');
      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 9), DateValue(2026, 12, 11)),
      );

      await pickDay(tester, 'Fin', 'samedi 12 décembre 2026');
      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 9), DateValue(2026, 12, 12)),
      );

      await pickDay(tester, 'Fin', 'lundi 7 décembre 2026');
      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 7)),
      );
    });

    testWidgets('une cellule vide commence par son premier jour', (
      tester,
    ) async {
      await setDue(0, null);
      await openTasks(tester);
      await openEventPanel(tester, 1);

      expect(
        inEventPanel('Choisissez le premier jour de l\'événement.'),
        findsOne,
      );
      expect(inEventPanel('Fin'), findsNothing);
      expect(inEventPanel('Toute la journée'), findsNothing);

      await pickDay(tester, 'Début', 'mardi 15 décembre 2026');

      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 15), DateValue(2026, 12, 15)),
      );
      expect(inEventPanel('Toute la journée'), findsOne);
    });

    testWidgets('un choix du panneau remplace ce qui était en cours de '
        'saisie, et Ctrl+Z l\'annule', (tester) async {
      await openTasks(tester);
      await tap(tester, cell('F1'));
      await tester.enterText(cellField('F1'), '25/12/2026');
      await tester.pump();

      await tap(tester, find.byTooltip('Choisir les jours et les heures'));
      await tap(tester, inEventPanel('Toute la journée'));

      expect(
        await due(0),
        EventValue.timed(DateTime(2026, 12, 4, 9), DateTime(2026, 12, 4, 10)),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await closePanel(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 12, 4), DateValue(2026, 12, 4)),
      );
    });
  });

  group('filtre', () {
    testWidgets('celui des dates, qui garde les événements qui chevauchent la '
        'période', (tester) async {
      await setDue(
        2,
        EventValue.allDay(DateValue(2026, 11, 27), DateValue(2026, 12, 5)),
      );
      await openTasks(tester);

      await openColumnMenu(tester, 'Échéance');
      expect(inPanel('À partir du'), findsOne);
      expect(inPanel('Jusqu’au'), findsOne);
      await closePanel(tester);

      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(
            (await book.column('Échéance')).id,
            DateRange(from: DateValue(2026, 12, 5)),
          );
      await tester.pumpAndSettle();

      // "Maquette" ends on the 4th; "Atelier client" lasts until the 5th.
      expect(find.text('Maquette'), findsNothing);
      expect(find.text('Import CSV'), findsOne);
      expect(find.text('Atelier client'), findsOne);
      expect(find.textContaining('Échéance ≥ 05/12/2026'), findsOne);
    });
  });
}
