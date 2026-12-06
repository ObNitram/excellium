import 'package:excellium_app/features/timeline/timeline_layout.dart';
import 'package:excellium_app/features/timeline/timeline_view.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// "Échéance" is the Event column: "Maquette" from 2 to 4 December, "Import
/// CSV" on 3 December from 9:00 to 17:00, "Atelier client" from 2 to 6
/// November. Most cases show the two weeks of 30 November to 13 December, by
/// day.
void main() {
  late Workbook book;
  late ProviderContainer container;

  Future<void> setDue(int rowIndex, CellValue? value) async =>
      book.store.rows.setCell(
        (await book.rows())[rowIndex].id,
        (await book.column('Échéance')).id,
        value,
      );

  setUp(() async {
    book = await Workbook.create();
    await book.service.changeColumnType(
      await book.column('Échéance'),
      ColumnType.event,
    );
    await setDue(0, days(2, 4));
    await setDue(
      1,
      EventValue.timed(DateTime(2026, 12, 3, 9), DateTime(2026, 12, 3, 17)),
    );
    await setDue(
      2,
      EventValue.allDay(DateValue(2026, 11, 2), DateValue(2026, 11, 6)),
    );
  });
  tearDown(() => book.store.close());

  TimelinePeriodState period() =>
      container.read(timelinePeriodProvider(book.tasks.id).notifier);

  Future<void> openTimeline(
    WidgetTester tester, {
    Size? size,
    List<Override> overrides = const [],
  }) async {
    container = size == null
        ? await pumpApp(tester, book.store, overrides: overrides)
        : await pumpApp(tester, book.store, size: size, overrides: overrides);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Affichage : '));
    await tester.pumpAndSettle();
    await tester.tap(inPanel('Chronologie'));
    await tester.pumpAndSettle();
  }

  /// From 30 November to 13 December, by day.
  Future<void> openTwoWeeks(
    WidgetTester tester, {
    Size? size,
    List<Override> overrides = const [],
  }) async {
    await openTimeline(tester, size: size, overrides: overrides);
    period()
      ..setScale(TimelineScale.days)
      ..show(DateValue(2026, 12, 3));
    await tester.pumpAndSettle();
  }

  Future<CellValue?> due(int rowIndex) => book.cell(rowIndex, 'Échéance');

  final panel = find.byKey(const Key('popover-panel'));

  /// "Tâche 1", "Tâche 2"… from 7 to 8 December: in a low window, the lanes
  /// scroll.
  Future<void> addRows(int count) async {
    final titleColumn = await book.column('Tâche');
    final dueColumn = await book.column('Échéance');
    for (var number = 1; number <= count; number++) {
      await book.service.addRowWith(book.tasks.id, {
        titleColumn.id: TextValue('Tâche $number'),
        dueColumn.id: days(7, 8),
      });
    }
  }

  /// The last lane, "Nouvelle ligne", at the bottom of the window.
  Future<void> scrollLanesToTheEnd(WidgetTester tester) async {
    await tester.drag(find.text('Maquette'), const Offset(0, -3000));
    await tester.pumpAndSettle();
  }

  /// Of the lane of [title].
  double laneTop(WidgetTester tester, Finder title) =>
      tester.getCenter(title).dy - TimelineView.laneHeight / 2;

  /// The left edge of the column of a day, from its label on the axis.
  double dayLeft(WidgetTester tester, String label) =>
      tester.getTopLeft(find.text(label)).dx - 6;

  double dayWidth(WidgetTester tester) =>
      dayLeft(tester, 'mar. 1') - dayLeft(tester, 'lun. 30');

  Finder bar(String title) => find.bySemanticsLabel(RegExp('^$title, '));
  Finder endOf(String title) =>
      find.bySemanticsLabel(RegExp('^Fin de $title, '));
  Finder startOf(String title) =>
      find.bySemanticsLabel(RegExp('^Début de $title, '));

  /// In the lane of [title], in the column of the day labelled [day].
  Offset inLane(WidgetTester tester, String title, String day) => Offset(
    tester.getCenter(find.text(day)).dx,
    tester.getCenter(find.text(title).first).dy,
  );

  Future<void> drag(
    WidgetTester tester,
    Offset from,
    Offset by, {
    Future<void> Function()? whileDragging,
  }) async {
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 4; step++) {
      await gesture.moveTo(from + by * (step / 4));
      await tester.pump();
    }
    await whileDragging?.call();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// Across the empty days of [lane], from the day labelled [from] to the one
  /// labelled [to].
  Future<void> sweep(
    WidgetTester tester,
    Finder lane,
    String from,
    String to, {
    Future<void> Function()? whileSweeping,
  }) async {
    final y = tester.getCenter(lane).dy;
    final start = Offset(tester.getCenter(find.text(from)).dx, y);
    final end = Offset(tester.getCenter(find.text(to)).dx, y);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 4; step++) {
      await gesture.moveTo(Offset.lerp(start, end, step / 4)!);
      await tester.pump();
    }
    await whileSweeping?.call();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Finder sweptDays(String label) => find.descendant(
    of: find.byKey(const Key('timeline-swept-days')),
    matching: find.text(label),
  );

  /// Dropped, before the rows come back from the base: [rowsReadAgainLater].
  Future<void> dropBeforeRowsComeBack(
    WidgetTester tester,
    Offset from,
    Offset to,
  ) async {
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  Future<void> undo(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  group('affichage', () {
    testWidgets('choisie dans le menu Affichage, avec la colonne de date', (
      tester,
    ) async {
      await openTimeline(tester);

      expect(find.text('Affichage : Chronologie'), findsOne);
      expect(find.text('Date : Échéance'), findsOne);
      expect(find.text('Regrouper'), findsOne);
      expect(find.text('Tâche'), findsWidgets);
      for (final title in ['Maquette', 'Import CSV', 'Atelier client']) {
        expect(find.text(title), findsOne, reason: title);
      }
      expect(find.text('Nouvelle ligne'), findsOne);
    });

    testWidgets('« Utiliser comme vue Chronologie » depuis le menu de la '
        'colonne', (tester) async {
      container = await pumpApp(tester, book.store);
      await tester.tap(find.text('Tâches'));
      await tester.pumpAndSettle();

      await openColumnMenu(tester, 'Échéance');
      await tester.tap(find.text('Utiliser comme vue Chronologie'));
      await tester.pumpAndSettle();

      expect(find.text('Affichage : Chronologie'), findsOne);
      expect(
        container.read(viewSpecProvider(book.tasks.id)).layout,
        ViewLayout.timeline((await book.column('Échéance')).id),
      );
    });

    testWidgets('une barre couvre ses jours ; des heures tombent entre deux '
        'jours', (tester) async {
      await openTwoWeeks(tester);

      final width = dayWidth(tester);
      final maquette = tester.getRect(bar('Maquette'));
      expect(
        maquette.left,
        moreOrLessEquals(dayLeft(tester, 'mer. 2') + 2, epsilon: 1),
      );
      expect(
        maquette.right,
        moreOrLessEquals(dayLeft(tester, 'sam. 5') - 2, epsilon: 1),
      );
      expect(find.text('2 – 4 déc.'), findsOne);

      final import = tester.getRect(bar('Import CSV'));
      expect(
        import.left,
        moreOrLessEquals(
          dayLeft(tester, 'jeu. 3') + 9 / 24 * width + 2,
          epsilon: 1,
        ),
      );
      expect(import.width, moreOrLessEquals(8 / 24 * width - 4, epsilon: 1));
    });

    testWidgets('une ligne hors de la période se rejoint par sa flèche', (
      tester,
    ) async {
      await openTwoWeeks(tester);

      expect(bar('Atelier client'), findsNothing);
      await tester.tap(find.byTooltip('Aller au 02/11/2026'));
      await tester.pumpAndSettle();

      expect(find.text('2 – 15 novembre 2026'), findsOne);
      expect(bar('Atelier client'), findsOne);
      expect(find.byTooltip('Aller au 02/12/2026'), findsOne);
    });

    testWidgets('à l\'étroit, l\'en-tête passe à la ligne sans déborder', (
      tester,
    ) async {
      await openTimeline(tester, size: const Size(400, 900));

      expect(
        tester.getTopLeft(find.text('Aujourd\'hui')).dy,
        greaterThan(
          tester.getBottomLeft(find.byTooltip('Période précédente')).dy,
        ),
      );
      expect(find.text('Semaines').hitTestable(), findsOne);
    });

    testWidgets('les échelles, les flèches et « Aujourd\'hui »', (
      tester,
    ) async {
      await openTwoWeeks(tester);
      expect(find.text('30 nov. – 13 déc. 2026'), findsOne);
      expect(find.text('lun. 30'), findsOne);

      await tester.tap(find.text('Semaines'));
      await tester.pumpAndSettle();
      expect(find.text('16 nov. 2026 – 7 févr. 2027'), findsOne);
      expect(find.text('7 déc.'), findsOne);

      await tester.tap(find.text('Mois'));
      await tester.pumpAndSettle();
      expect(find.text('Octobre 2026 – septembre 2027'), findsOne);
      expect(find.text('2027'), findsOne);

      await tester.tap(find.byTooltip('Période suivante'));
      await tester.pumpAndSettle();
      expect(find.text('Janvier 2027 – décembre 2027'), findsOne);
      await tester.tap(find.byTooltip('Période précédente'));
      await tester.pumpAndSettle();
      expect(find.text('Octobre 2026 – septembre 2027'), findsOne);

      await tester.tap(find.text('Aujourd\'hui'));
      await tester.pumpAndSettle();
      final today = DateValue.fromDateTime(DateTime.now());
      expect(
        find.text(
          TimelinePeriodState.rangeOf((
            scale: TimelineScale.months,
            focus: today,
            scrolledColumns: 0,
          )).label,
        ),
        findsOne,
      );
    });
  });

  group('défiler de côté', () {
    testWidgets('chaque cran de la molette horizontale décale la période '
        'd\'un jour, sans déplacer la barre sous le pointeur', (tester) async {
      await openTwoWeeks(tester);
      final wheel = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        wheel.hover(tester.getCenter(bar('Maquette'))),
      );

      // A notch is 53 pixels on Linux, less than a column.
      await tester.sendEventToBinding(wheel.scroll(const Offset(53, 0)));
      await tester.pumpAndSettle();
      expect(find.text('1 – 14 décembre 2026'), findsOne);
      await tester.sendEventToBinding(wheel.scroll(const Offset(53, 0)));
      await tester.pumpAndSettle();
      expect(find.text('2 – 15 décembre 2026'), findsOne);
      await tester.sendEventToBinding(wheel.scroll(const Offset(-53, 0)));
      await tester.pumpAndSettle();
      expect(find.text('1 – 14 décembre 2026'), findsOne);

      expect(await due(0), days(2, 4));
    });

    testWidgets('une molette fine avance d\'un jour par cran ; avec Maj, la '
        'molette verticale va de côté', (tester) async {
      await openTwoWeeks(tester);
      final wheel = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        wheel.hover(tester.getCenter(find.text('mer. 9'))),
      );

      for (var eighth = 0; eighth < 8; eighth++) {
        await tester.sendEventToBinding(wheel.scroll(const Offset(53 / 8, 0)));
      }
      await tester.pumpAndSettle();
      expect(find.text('1 – 14 décembre 2026'), findsOne);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 53)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(find.text('2 – 15 décembre 2026'), findsOne);
    });

    testWidgets('un balayage du pavé tactile décale la période d\'autant de '
        'jours, sans déplacer la barre sous les doigts', (tester) async {
      await openTwoWeeks(tester);
      final columnWidth = dayWidth(tester);
      final touchpad = TestPointer(2, PointerDeviceKind.trackpad);
      final onBar = tester.getCenter(bar('Maquette'));

      // Three days to the left: the later ones come in.
      await tester.sendEventToBinding(touchpad.panZoomStart(onBar));
      for (var step = 1; step <= 6; step++) {
        await tester.sendEventToBinding(
          touchpad.panZoomUpdate(
            onBar,
            pan: Offset(-columnWidth * step / 2, 0),
          ),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(touchpad.panZoomEnd());
      await tester.pumpAndSettle();

      expect(await due(0), days(2, 4));
      expect(find.text('3 – 16 décembre 2026'), findsOne);
    });
  });

  group('déplacer et allonger', () {
    testWidgets('une barre glissée se déplace de jours entiers, montrés '
        'pendant le glisser', (tester) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(bar('Maquette')),
        Offset(2 * dayWidth(tester) + 10, 0),
        whileDragging: () async => expect(find.text('4 – 6 déc.'), findsOne),
      );

      expect(await due(0), days(4, 6));
      await undo(tester);
      expect(await due(0), days(2, 4));
    });

    testWidgets('lâchée, une barre ne revient pas à son ancienne place le '
        'temps que la base la renvoie', (tester) async {
      await openTwoWeeks(tester, overrides: [rowsReadAgainLater(book.store)]);
      final from = tester.getCenter(bar('Maquette'));

      await dropBeforeRowsComeBack(
        tester,
        from,
        from + Offset(2 * dayWidth(tester) + 10, 0),
      );
      expect(find.bySemanticsLabel('Maquette, 4 – 6 déc.'), findsOne);

      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Maquette, 4 – 6 déc.'), findsOne);
      expect(await due(0), days(4, 6));
      // Nothing holds it there any longer.
      await undo(tester);
      expect(find.bySemanticsLabel('Maquette, 2 – 4 déc.'), findsOne);
    });

    testWidgets('une ligne à heure garde ses heures', (tester) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(bar('Import CSV')),
        Offset(-dayWidth(tester), 0),
      );

      expect(
        await due(1),
        EventValue.timed(DateTime(2026, 12, 2, 9), DateTime(2026, 12, 2, 17)),
      );
    });

    testWidgets('le bord droit d\'une barre déplace sa fin, jamais avant son '
        'premier jour', (tester) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(endOf('Maquette')),
        Offset(3 * dayWidth(tester), 0),
        whileDragging: () async => expect(find.text('2 – 7 déc.'), findsOne),
      );
      expect(await due(0), days(2, 7));

      await drag(
        tester,
        tester.getCenter(endOf('Maquette')),
        Offset(-9 * dayWidth(tester), 0),
      );
      expect(await due(0), days(2, 2));
    });

    testWidgets('le bord gauche d\'une barre déplace son début, jamais après '
        'son dernier jour', (tester) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(startOf('Maquette')),
        Offset(-2 * dayWidth(tester), 0),
        whileDragging: () async =>
            expect(find.text('30 nov. – 4 déc.'), findsOne),
      );
      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 11, 30), DateValue(2026, 12, 4)),
      );

      await drag(
        tester,
        tester.getCenter(startOf('Maquette')),
        Offset(9 * dayWidth(tester), 0),
      );
      expect(await due(0), days(4, 4));
    });

    testWidgets('le bord gauche tiré avant la période garde la fin', (
      tester,
    ) async {
      await openTwoWeeks(tester);
      final width = dayWidth(tester);
      final from = tester.getCenter(startOf('Maquette'));

      // 29 November is the first day out of the range, 28 November the next.
      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (final shift in [1, 3, 4]) {
        await gesture.moveTo(from - Offset(shift * width, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 11, 28), DateValue(2026, 12, 4)),
      );
    });

    testWidgets('le bord droit tiré après la période y emmène la fin', (
      tester,
    ) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(endOf('Maquette')),
        Offset(12 * dayWidth(tester), 0),
      );

      expect(await due(0), days(2, 16));
    });

    testWidgets('une barre glissée hors de la période y va, et sa flèche la '
        'suit', (tester) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(bar('Maquette')),
        Offset(-7 * dayWidth(tester), 0),
      );

      expect(
        await due(0),
        EventValue.allDay(DateValue(2026, 11, 25), DateValue(2026, 11, 27)),
      );
      expect(bar('Maquette'), findsNothing);
      expect(find.byTooltip('Aller au 25/11/2026'), findsOne);

      await undo(tester);
      expect(await due(0), days(2, 4));
      expect(bar('Maquette'), findsOne);
    });

    testWidgets('sortie puis revenue dans la période, une barre se dépose '
        'là où elle revient', (tester) async {
      await openTwoWeeks(tester);
      final width = dayWidth(tester);
      final from = tester.getCenter(bar('Maquette'));

      final gesture = await tester.startGesture(
        from,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      for (final shift in [-3, -7, -2, 1]) {
        await gesture.moveTo(from + Offset(shift * width, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();

      expect(await due(0), days(3, 5));
      expect(find.text('3 – 5 déc.'), findsOne);
    });

    testWidgets('le début d\'une ligne à heure garde son heure', (
      tester,
    ) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(startOf('Import CSV')),
        Offset(-dayWidth(tester), 0),
      );

      expect(
        await due(1),
        EventValue.timed(DateTime(2026, 12, 2, 9), DateTime(2026, 12, 3, 17)),
      );
    });

    testWidgets('sans regroupement, glisser en travers ne change que les '
        'jours', (tester) async {
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(bar('Maquette')),
        Offset(dayWidth(tester), 72),
        whileDragging: () async =>
            expect(find.byKey(const Key('timeline-dragged-bar')), findsNothing),
      );

      expect(await due(0), days(3, 5));
      expect(await book.cell(0, 'Statut'), CategoryValue.single('En cours'));
    });

    testWidgets('un clic sur une barre sélectionne sa ligne', (tester) async {
      await openTwoWeeks(tester);

      await tester.tap(bar('Maquette'));
      await tester.pumpAndSettle();

      expect(editReference('Tâche:1'), findsOne);
    });

    testWidgets('une colonne Date donne des jalons, qui se déplacent sans '
        'bord à tirer', (tester) async {
      await book.service.changeColumnType(
        await book.column('Échéance'),
        ColumnType.date,
      );
      await openTwoWeeks(tester);

      expect(bar('Maquette'), findsOne);
      expect(find.bySemanticsLabel(RegExp('^Fin de')), findsNothing);
      final milestone = tester.getRect(bar('Maquette'));
      expect(
        milestone.center.dx,
        moreOrLessEquals(
          dayLeft(tester, 'mer. 2') + dayWidth(tester) / 2,
          epsilon: 1,
        ),
      );

      await drag(tester, milestone.center, Offset(dayWidth(tester), 0));
      expect(await due(0), DateValue(2026, 12, 3));
    });

    testWidgets('un jalon glissé hors de la période y va', (tester) async {
      await book.service.changeColumnType(
        await book.column('Échéance'),
        ColumnType.date,
      );
      await openTwoWeeks(tester);

      await drag(
        tester,
        tester.getCenter(bar('Maquette')),
        Offset(-3 * dayWidth(tester), 0),
      );

      expect(await due(0), DateValue(2026, 11, 29));
      expect(find.byTooltip('Aller au 29/11/2026'), findsOne);
    });
  });

  group('planifier et créer', () {
    testWidgets('un clic sur une ligne sans date lui donne ce jour ; une '
        'ligne datée ne change pas', (tester) async {
      await setDue(2, null);
      await openTwoWeeks(tester);

      await tester.tapAt(inLane(tester, 'Atelier client', 'mar. 8'));
      await tester.pumpAndSettle();
      expect(
        await due(2),
        EventValue.allDay(DateValue(2026, 12, 8), DateValue(2026, 12, 8)),
      );

      await tester.tapAt(inLane(tester, 'Maquette', 'ven. 11'));
      await tester.pumpAndSettle();
      expect(await due(0), days(2, 4));
    });

    testWidgets('la dernière ligne crée une ligne au jour cliqué, et la '
        'sélectionne', (tester) async {
      await openTwoWeeks(tester);

      await tester.tapAt(inLane(tester, 'Nouvelle ligne', 'jeu. 10'));
      await tester.pumpAndSettle();
      expect(inPanel('jeudi 10 décembre 2026'), findsOne);
      await tester.enterText(find.byKey(const Key('new-row-title')), 'Revue');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Tâche'), const TextValue('Revue'));
      expect(await due(3), days(10, 10));
      expect(bar('Revue'), findsOne);
      expect(editReference('Tâche:4'), findsOne);

      await undo(tester);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('son titre crée une ligne sans date, une fois nommée', (
      tester,
    ) async {
      await openTwoWeeks(tester);

      await tester.tap(find.text('Nouvelle ligne'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('timeline-swept-days')), findsNothing);
      final create = find.descendant(
        of: find.byKey(const Key('popover-panel')),
        matching: find.byType(TextButton),
      );
      // Empty, the row would not be shown.
      expect(tester.widget<TextButton>(create).onPressed, isNull);
      await tester.enterText(find.byKey(const Key('new-row-title')), 'Revue');
      await tester.pump();
      await tester.tap(create);
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Tâche'), const TextValue('Revue'));
      expect(await due(3), isNull);
      expect(
        find.descendant(
          of: find.byType(TimelineView),
          matching: find.text('Revue'),
        ),
        findsOne,
      );
      expect(bar('Revue'), findsNothing);
    });

    testWidgets('tout en bas de la fenêtre, son panneau s\'ouvre au-dessus '
        'd\'elle, sans la couvrir', (tester) async {
      await addRows(30);
      await openTwoWeeks(tester, size: const Size(1200, 600));
      await scrollLanesToTheEnd(tester);
      final newRow = find.text('Nouvelle ligne');

      await tester.tap(newRow);
      await tester.pumpAndSettle();

      final opened = tester.getRect(panel);
      expect(opened.top, greaterThanOrEqualTo(0));
      expect(opened.bottom, closeTo(laneTop(tester, newRow), 1));
    });

    testWidgets('tout en bas de la fenêtre, un clic sur ses jours ouvre le '
        'panneau au-dessus du pointeur', (tester) async {
      await addRows(30);
      await openTwoWeeks(tester, size: const Size(1200, 600));
      await scrollLanesToTheEnd(tester);
      final pointer = inLane(tester, 'Nouvelle ligne', 'jeu. 10');

      await tester.tapAt(pointer);
      await tester.pumpAndSettle();

      expect(inPanel('jeudi 10 décembre 2026'), findsOne);
      expect(tester.getRect(panel).bottom, pointer.dy);
    });

    testWidgets('glisser dans la dernière ligne crée une ligne sur les jours '
        'balayés, montrés jusqu\'à sa création', (tester) async {
      await openTwoWeeks(tester);

      await sweep(
        tester,
        find.text('Nouvelle ligne'),
        'mar. 8',
        'jeu. 10',
        whileSweeping: () async => expect(sweptDays('8 – 10 déc.'), findsOne),
      );
      expect(inPanel('8 – 10 décembre 2026'), findsOne);
      expect(sweptDays('8 – 10 déc.'), findsOne);
      await tester.enterText(find.byKey(const Key('new-row-title')), 'Revue');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Tâche'), const TextValue('Revue'));
      expect(await due(3), days(8, 10));
      expect(bar('Revue'), findsOne);
      expect(find.byKey(const Key('timeline-swept-days')), findsNothing);
    });

    testWidgets('vers la gauche aussi ; Échap ne crée rien, et efface les '
        'jours balayés', (tester) async {
      await openTwoWeeks(tester);

      await sweep(tester, find.text('Nouvelle ligne'), 'ven. 11', 'mar. 8');
      expect(inPanel('8 – 11 décembre 2026'), findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('timeline-swept-days')), findsNothing);
      expect(await book.rows(), hasLength(3));
    });

    testWidgets('un glisser pendant que le panneau est ouvert en ouvre un '
        'autre sur ses jours', (tester) async {
      await openTwoWeeks(tester);
      await tester.tapAt(inLane(tester, 'Nouvelle ligne', 'jeu. 10'));
      await tester.pumpAndSettle();
      expect(inPanel('jeudi 10 décembre 2026'), findsOne);

      await sweep(tester, find.text('Nouvelle ligne'), 'lun. 7', 'mer. 9');

      expect(inPanel('jeudi 10 décembre 2026'), findsNothing);
      expect(inPanel('7 – 9 décembre 2026'), findsOne);
    });

    testWidgets('une ligne sans date reçoit les jours balayés ; une ligne '
        'datée ne change pas', (tester) async {
      await setDue(2, null);
      await openTwoWeeks(tester);

      await sweep(tester, find.text('Atelier client'), 'mar. 8', 'jeu. 10');
      expect(await due(2), days(8, 10));
      expect(bar('Atelier client'), findsOne);

      await sweep(tester, find.text('Maquette'), 'mar. 8', 'jeu. 10');
      expect(await due(0), days(2, 4));
    });

    testWidgets('une colonne Date n\'a pas de durée : glisser ne crée rien', (
      tester,
    ) async {
      await book.service.changeColumnType(
        await book.column('Échéance'),
        ColumnType.date,
      );
      await openTwoWeeks(tester);

      await sweep(tester, find.text('Nouvelle ligne'), 'mar. 8', 'jeu. 10');

      expect(find.byKey(const Key('timeline-swept-days')), findsNothing);
      expect(find.byKey(const Key('new-row-title')), findsNothing);
      expect(await book.rows(), hasLength(3));
    });
  });

  group('menu d\'une ligne', () {
    Future<void> rightClick(WidgetTester tester, Finder target) async {
      await tester.tap(
        target,
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('un clic droit sur un titre ouvre le menu de la ligne, sous '
        'ce titre, sans la sélectionner', (tester) async {
      await openTwoWeeks(tester);
      final title = find.text('Import CSV');

      await rightClick(tester, title);

      expect(inPanel('Supprimer la ligne 2'), findsOne);
      expect(
        tester.getRect(panel).top,
        closeTo(laneTop(tester, title) + TimelineView.laneHeight, 4),
      );
      expect(container.read(selectionProvider), isNull);
    });

    testWidgets('« Supprimer la ligne » demande confirmation ; la ligne quitte '
        'la chronologie, et Ctrl+Z la ramène', (tester) async {
      await openTwoWeeks(tester);

      await rightClick(tester, find.text('Import CSV'));
      await tester.tap(inPanel('Supprimer la ligne 2'));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer la ligne 2 ?'), findsOne);
      await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(2));
      expect(find.text('Import CSV'), findsNothing);
      expect(bar('Maquette'), findsOne);

      await undo(tester);
      expect(await book.rows(), hasLength(3));
      expect(find.text('Import CSV'), findsOne);
    });
  });

  group('regroupement', () {
    Future<void> groupByStatus(WidgetTester tester) async {
      await tester.tap(find.text('Regrouper'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Statut'));
      await tester.pumpAndSettle();
    }

    testWidgets('chaque groupe a ses lignes, et sa ligne d\'ajout qui lui '
        'donne la nouvelle', (tester) async {
      await openTwoWeeks(tester);
      await groupByStatus(tester);

      expect(find.text('Regroupé par : Statut'), findsOne);
      expect(find.bySemanticsLabel('Groupe À faire, 1 ligne'), findsOne);
      expect(find.bySemanticsLabel('Groupe En cours, 1 ligne'), findsOne);
      expect(find.text('Nouvelle ligne'), findsNWidgets(3));
      // "Import CSV" is to do, "Maquette" in progress.
      expect(
        tester.getCenter(find.text('Import CSV')).dy,
        lessThan(tester.getCenter(find.text('Maquette')).dy),
      );

      final toDo = find.byKey(const Key('timeline-new-row-c:À faire'));
      await tester.tapAt(
        Offset(
          tester.getCenter(find.text('mer. 9')).dx,
          tester.getCenter(toDo).dy,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Créer'));
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Statut'), CategoryValue.single('À faire'));
      expect(await due(3), days(9, 9));
      expect(find.bySemanticsLabel('Groupe À faire, 2 lignes'), findsOne);
    });

    /// From the middle of the bar of [title], [days] later, over the lane of
    /// [overLaneOf].
    Future<void> dragToLaneOf(
      WidgetTester tester,
      Finder bar,
      String overLaneOf, {
      int days = 0,
      Future<void> Function()? whileDragging,
    }) async {
      final from = tester.getCenter(bar);
      final to = Offset(
        from.dx + days * dayWidth(tester),
        tester.getCenter(find.text(overLaneOf).first).dy,
      );
      await drag(tester, from, to - from, whileDragging: whileDragging);
    }

    testWidgets('glissée vers un autre groupe, la ligne en prend la valeur et '
        'ses nouveaux jours, en une seule modification', (tester) async {
      await openTwoWeeks(tester);
      await groupByStatus(tester);

      await dragToLaneOf(
        tester,
        bar('Maquette'),
        'Import CSV',
        days: 1,
        whileDragging: () async {
          expect(
            find.descendant(
              of: find.byKey(const Key('timeline-target-group')),
              matching: find.text('À faire'),
            ),
            findsOne,
          );
          final ghost = tester.getRect(
            find.byKey(const Key('timeline-dragged-bar')),
          );
          expect(
            ghost.center.dy,
            moreOrLessEquals(
              tester.getCenter(find.text('Import CSV')).dy,
              epsilon: 1,
            ),
          );
        },
      );

      expect(await book.cell(0, 'Statut'), CategoryValue.single('À faire'));
      expect(await due(0), days(3, 5));
      expect(find.bySemanticsLabel('Groupe À faire, 2 lignes'), findsOne);
      expect(find.byKey(const Key('timeline-dragged-bar')), findsNothing);

      await undo(tester);
      expect(await book.cell(0, 'Statut'), CategoryValue.single('En cours'));
      expect(await due(0), days(2, 4));
    });

    testWidgets('lâchée sur l\'en-tête d\'un groupe, elle le rejoint aussi ; '
        'dans son propre groupe, elle le garde', (tester) async {
      await openTwoWeeks(tester);
      await groupByStatus(tester);

      await dragToLaneOf(tester, bar('Maquette'), 'Maquette', days: 2);
      expect(await book.cell(0, 'Statut'), CategoryValue.single('En cours'));
      expect(await due(0), days(4, 6));

      final header = find.bySemanticsLabel('Groupe Terminé, 1 ligne');
      final from = tester.getCenter(bar('Maquette'));
      await drag(
        tester,
        from,
        Offset(from.dx, tester.getCenter(header).dy) - from,
      );
      expect(await book.cell(0, 'Statut'), CategoryValue.single('Terminé'));
    });

    testWidgets('vers le groupe sans valeur, elle perd la sienne', (
      tester,
    ) async {
      await book.store.rows.setCell(
        (await book.rows())[2].id,
        (await book.column('Statut')).id,
        null,
      );
      await openTwoWeeks(tester);
      await groupByStatus(tester);

      await dragToLaneOf(tester, bar('Maquette'), 'Atelier client');

      expect(await book.cell(0, 'Statut'), isNull);
      expect(find.bySemanticsLabel('Groupe Sans statut, 2 lignes'), findsOne);
    });

    testWidgets('plusieurs catégories : celle du groupe quitté est remplacée '
        'par celle du groupe rejoint', (tester) async {
      await openTwoWeeks(tester);
      await tester.tap(find.text('Regrouper'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Étiquettes'));
      await tester.pumpAndSettle();

      // "Maquette" is in "Design" and "Urgent"; its first bar is in "Design".
      expect(bar('Maquette'), findsNWidgets(2));
      await dragToLaneOf(tester, bar('Maquette').first, 'Atelier client');

      expect(
        await book.cell(0, 'Étiquettes'),
        CategoryValue(['Client', 'Urgent']),
      );
    });

    testWidgets('un jalon d\'une colonne Date change aussi de groupe', (
      tester,
    ) async {
      await book.service.changeColumnType(
        await book.column('Échéance'),
        ColumnType.date,
      );
      await openTwoWeeks(tester);
      await groupByStatus(tester);

      await dragToLaneOf(tester, bar('Maquette'), 'Import CSV', days: 1);

      expect(await book.cell(0, 'Statut'), CategoryValue.single('À faire'));
      expect(await due(0), DateValue(2026, 12, 3));
    });

    testWidgets('lâchée dans un autre groupe, elle y passe sans attendre que '
        'la base la renvoie', (tester) async {
      await openTwoWeeks(tester, overrides: [rowsReadAgainLater(book.store)]);
      await groupByStatus(tester);
      final from = tester.getCenter(bar('Maquette'));

      await dropBeforeRowsComeBack(
        tester,
        from,
        Offset(from.dx, tester.getCenter(find.text('Import CSV').first).dy),
      );
      expect(find.bySemanticsLabel('Groupe À faire, 2 lignes'), findsOne);

      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Groupe À faire, 2 lignes'), findsOne);
      expect(await book.cell(0, 'Statut'), CategoryValue.single('À faire'));
    });

    testWidgets('glisser dans la ligne d\'ajout d\'un groupe y crée la ligne '
        'sur ces jours', (tester) async {
      await openTwoWeeks(tester);
      await groupByStatus(tester);

      await sweep(
        tester,
        find.byKey(const Key('timeline-new-row-c:À faire')),
        'mar. 8',
        'jeu. 10',
      );
      await tester.tap(inPanel('Créer'));
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Statut'), CategoryValue.single('À faire'));
      expect(await due(3), days(8, 10));
    });

    testWidgets('le titre de la ligne d\'ajout d\'un groupe y crée une ligne '
        'sans date, même sans titre', (tester) async {
      await openTwoWeeks(tester);
      await groupByStatus(tester);
      final toDo = find.byKey(const Key('timeline-new-row-c:À faire'));

      await tester.tapAt(
        Offset(
          tester.getCenter(find.text('Nouvelle ligne').first).dx,
          tester.getCenter(toDo).dy,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Créer'));
      await tester.pumpAndSettle();

      expect(await book.cell(3, 'Statut'), CategoryValue.single('À faire'));
      expect(await due(3), isNull);
      expect(find.bySemanticsLabel('Groupe À faire, 2 lignes'), findsOne);
    });

    testWidgets('un groupe se replie', (tester) async {
      await openTwoWeeks(tester);
      await groupByStatus(tester);

      await tester.tap(find.bySemanticsLabel('Groupe Terminé, 1 ligne'));
      await tester.pumpAndSettle();

      expect(find.text('Atelier client'), findsNothing);
      expect(find.text('Nouvelle ligne'), findsNWidgets(2));
    });
  });
}

EventValue days(int firstDay, int lastDay) => EventValue.allDay(
  DateValue(2026, 12, firstDay),
  DateValue(2026, 12, lastDay),
);
