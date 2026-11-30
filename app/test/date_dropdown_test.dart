import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/date_dropdown.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Le calendrier déroulant : seul, dans la barre d'édition et dans le filtre
/// d'une colonne Date. En mode Linux et à la souris, où un champ rend le focus
/// dès qu'on clique ailleurs.
void main() {
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  final calendar = find.byType(DateCalendar);

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> clickAt(WidgetTester tester, Offset at) async {
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Finder inCalendar(String text) =>
      find.descendant(of: calendar, matching: find.text(text));

  /// Un jour du calendrier, par son libellé complet.
  Finder day(String label) => find.bySemanticsLabel(label);

  group('calendrier', () {
    final picked = <DateValue?>[];
    setUp(picked.clear);

    Future<void> show(
      WidgetTester tester, {
      DateValue? value,
      DateValue? initial,
    }) async {
      await tester.runAsync(loadAppFonts);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: DateCalendar.width,
                child: DateCalendar(
                  key: UniqueKey(),
                  value: value,
                  initial: initial,
                  onChanged: picked.add,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    /// Les jours affichés, dans l'ordre.
    List<DateTime> days(WidgetTester tester) => [
      for (final element
          in find
              .descendant(
                of: calendar,
                matching: find.byWidgetPredicate(
                  (widget) => widget.key is ValueKey<DateTime>,
                ),
              )
              .evaluate())
        (element.widget.key! as ValueKey<DateTime>).value,
    ];

    testWidgets('montre le mois de la valeur, en français, à partir du lundi', (
      tester,
    ) async {
      await show(tester, value: DateValue(2026, 12, 4));

      expect(inCalendar('Décembre 2026'), findsOne);
      for (final (letter, count) in [
        ('L', 1),
        ('M', 2),
        ('J', 1),
        ('V', 1),
        ('S', 1),
        ('D', 1),
      ]) {
        expect(inCalendar(letter), findsNWidgets(count), reason: letter);
      }
      final shown = days(tester);
      expect(shown, hasLength(42));
      expect(shown.first, DateTime.utc(2026, 11, 30));
      expect(shown.last, DateTime.utc(2027, 1, 10));
      expect(
        tester.getSemantics(day('vendredi 4 décembre 2026')),
        isSemantics(isSelected: true, isButton: true),
      );
    });

    testWidgets(
      'chaque mois a six semaines de jours qui se suivent, changements '
      'd\'heure compris',
      (tester) async {
        await show(tester, value: DateValue(2026, 1, 15));
        for (var month = 0; month < 24; month++) {
          final shown = days(tester);
          expect(shown, hasLength(42));
          expect(shown.first.weekday, DateTime.monday);
          for (var i = 1; i < 42; i++) {
            expect(shown[i].difference(shown[i - 1]), const Duration(days: 1));
          }
          expect(tester.getSize(calendar).height, DateCalendar.height);
          await click(tester, find.byTooltip('Mois suivant'));
        }
        expect(inCalendar('Janvier 2028'), findsOne);
      },
    );

    testWidgets('les flèches changent de mois et d\'année, sans rien choisir', (
      tester,
    ) async {
      await show(tester, value: DateValue(2026, 12, 31));
      await click(tester, find.byTooltip('Mois suivant'));
      expect(inCalendar('Janvier 2027'), findsOne);
      await click(tester, find.byTooltip('Mois précédent'));
      await click(tester, find.byTooltip('Mois précédent'));
      expect(inCalendar('Novembre 2026'), findsOne);
      expect(picked, isEmpty);
    });

    testWidgets('cliquer un jour le choisit, même d\'un mois voisin', (
      tester,
    ) async {
      await show(tester, value: DateValue(2026, 12, 4));
      await click(tester, day('mercredi 16 décembre 2026'));
      await click(tester, day('lundi 30 novembre 2026'));
      expect(picked, [DateValue(2026, 12, 16), DateValue(2026, 11, 30)]);
    });

    testWidgets('« Aujourd\'hui » et « Effacer »', (tester) async {
      await show(tester, value: DateValue(2020, 2, 2));
      await click(tester, inCalendar('Aujourd\'hui'));
      await click(tester, inCalendar('Effacer'));
      expect(picked, [DateValue.fromDateTime(DateTime.now()), null]);
    });

    testWidgets('sans valeur, s\'ouvre sur aujourd\'hui ; sinon sur le jour '
        'demandé', (tester) async {
      final now = DateTime.now();
      await show(tester);
      expect(
        days(tester),
        contains(DateTime.utc(now.year, now.month, now.day)),
      );

      await show(
        tester,
        value: DateValue(2026, 12, 4),
        initial: DateValue(2019, 7, 1),
      );
      expect(inCalendar('Juillet 2019'), findsOne);
    });

    testWidgets('aujourd\'hui est encadré, et le jour visé au clavier', (
      tester,
    ) async {
      BorderSide frame(DateTime day) {
        final material = find.descendant(
          of: find.byKey(ValueKey(day)),
          matching: find.byType(Material),
        );
        final shape = tester.widget<Material>(material).shape;
        return (shape! as RoundedRectangleBorder).side;
      }

      await show(tester);
      final now = DateTime.now();
      final today = DateTime.utc(now.year, now.month, now.day);
      expect(frame(today).color, AppColors.fieldBorder);

      // Les flèches partent d'aujourd'hui.
      await press(tester, LogicalKeyboardKey.arrowRight);
      final tomorrow = today.add(const Duration(days: 1));
      expect(frame(tomorrow).color, AppColors.accent);
      expect(frame(tomorrow).width, 2);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(frame(today).color, AppColors.accent);
      expect(frame(tomorrow), BorderSide.none);
    });

    testWidgets('le titre ouvre la liste des années et de leurs mois', (
      tester,
    ) async {
      await show(tester, value: DateValue(2026, 12, 31));
      await click(tester, inCalendar('Décembre 2026'));

      // L'année en cours est dépliée, en haut de la liste.
      expect(inCalendar('2026'), findsOne);
      expect(inCalendar('déc.'), findsOne);
      expect(inCalendar('2027'), findsOne);
      expect(find.byTooltip('Mois suivant'), findsNothing);
      expect(tester.getSize(calendar).height, DateCalendar.height);

      // Déplier une autre année la met en haut, ses mois visibles.
      final top = tester.getTopLeft(inCalendar('2026')).dy;
      await click(tester, inCalendar('2028'));
      expect(tester.getTopLeft(inCalendar('2028')).dy, top);
      expect(inCalendar('déc.'), findsOne);
      await tester.drag(inCalendar('2028'), const Offset(0, 200));
      await tester.pumpAndSettle();
      await click(tester, inCalendar('2027'));
      expect(tester.getTopLeft(inCalendar('2027')).dy, top);
      await click(tester, inCalendar('févr.'));
      // Retour au mois, sans rien choisir.
      expect(inCalendar('Février 2027'), findsOne);
      expect(picked, isEmpty);
      await click(tester, day('dimanche 14 février 2027'));
      expect(picked, [DateValue(2027, 2, 14)]);
    });

    testWidgets('les années sont sur fond gris, soulignées, les mois sur fond '
        'blanc', (tester) async {
      /// La couleur réellement affichée en [at].
      Future<Color> pixel(Offset at) async {
        final view = tester.binding.renderViews.first;
        final layer = view.debugLayer! as OffsetLayer;
        final ratio = tester.view.devicePixelRatio;
        final color = await tester.runAsync(() async {
          final image = await layer.toImage(
            Rect.fromLTWH(
              (at.dx * ratio).floorToDouble(),
              (at.dy * ratio).floorToDouble(),
              1,
              1,
            ),
          );
          final bytes = (await image.toByteData())!;
          image.dispose();
          return Color.fromARGB(
            255,
            bytes.getUint8(0),
            bytes.getUint8(1),
            bytes.getUint8(2),
          );
        });
        return color!;
      }

      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await show(tester, value: DateValue(2026, 12, 4));
      // Au doigt : la souris n'arrive qu'à la fin, pour le survol.
      await tester.tap(inCalendar('Décembre 2026'));
      await tester.pumpAndSettle();
      final area = tester.getRect(calendar);

      for (final year in ['2026', '2027', '2028']) {
        // Le fond va d'un bord à l'autre de la liste.
        final middle = tester.getCenter(inCalendar(year)).dy;
        for (final x in [area.left + 6, area.right - 12]) {
          expect(
            await pixel(Offset(x, middle)),
            AppColors.track,
            reason: '$year en $x',
          );
        }
        // Un trait sous chaque année.
        expect(
          await pixel(Offset(area.center.dx, middle + 13)),
          AppColors.headerLine,
          reason: 'trait sous $year',
        );
      }
      final month = tester.getCenter(inCalendar('mai'));
      expect(await pixel(Offset(area.left + 8, month.dy)), AppColors.surface);

      // La dernière année visible n'est pas coupée : son trait se voit.
      final last = tester.getCenter(inCalendar('2029')).dy;
      expect(
        await pixel(Offset(area.center.dx, last + 13)),
        AppColors.headerLine,
      );

      // Le survol se voit par-dessus le fond.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final row = tester.getCenter(inCalendar('2028'));
      await mouse.addPointer(location: row);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        await pixel(Offset(area.center.dx, row.dy)),
        isSameColorAs(
          Color.alphaBlend(AppColors.hoverOnTint, AppColors.track),
          threshold: 2 / 255,
        ),
      );
      await mouse.removePointer();
    });

    testWidgets('le titre referme la liste des années', (tester) async {
      await show(tester, value: DateValue(2026, 12, 4));
      await click(tester, inCalendar('Décembre 2026'));
      await click(tester, inCalendar('Décembre 2026'));
      expect(days(tester), hasLength(42));
    });

    testWidgets('au clavier', (tester) async {
      await show(tester, value: DateValue(2026, 12, 31));
      Future<void> expectPick(
        List<LogicalKeyboardKey> keys,
        DateValue expected, {
        bool shift = false,
      }) async {
        picked.clear();
        await show(tester, value: DateValue(2026, 12, 31));
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        for (final key in keys) {
          await press(tester, key);
        }
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await press(tester, LogicalKeyboardKey.enter);
        expect(picked, [expected], reason: '$keys');
      }

      const left = LogicalKeyboardKey.arrowLeft;
      const right = LogicalKeyboardKey.arrowRight;
      const up = LogicalKeyboardKey.arrowUp;
      const down = LogicalKeyboardKey.arrowDown;
      const pageUp = LogicalKeyboardKey.pageUp;
      const pageDown = LogicalKeyboardKey.pageDown;
      await expectPick([], DateValue(2026, 12, 31));
      await expectPick([left], DateValue(2026, 12, 30));
      await expectPick([right], DateValue(2027, 1, 1));
      await expectPick([up], DateValue(2026, 12, 24));
      await expectPick([down, down], DateValue(2027, 1, 14));
      await expectPick([pageUp], DateValue(2026, 11, 30));
      await expectPick([pageDown, pageDown], DateValue(2027, 2, 28));
      await expectPick([pageUp], DateValue(2025, 12, 31), shift: true);
      await expectPick([LogicalKeyboardKey.home], DateValue(2026, 12, 1));
      await expectPick([
        pageUp,
        LogicalKeyboardKey.end,
      ], DateValue(2026, 11, 30));
    });

    testWidgets('Espace choisit aussi', (tester) async {
      await show(tester, value: DateValue(2026, 12, 31));
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.space);
      expect(picked, [DateValue(2026, 12, 30)]);
    });

    testWidgets('s\'arrête à 1900 et 2200, sauf pour une valeur au-delà', (
      tester,
    ) async {
      bool enabled(String tooltip) =>
          tester
              .widget<IconBtn>(
                find.ancestor(
                  of: find.byTooltip(tooltip),
                  matching: find.byType(IconBtn),
                ),
              )
              .onPressed !=
          null;

      await show(tester, value: DateValue(1900, 1, 10));
      expect(enabled('Mois précédent'), isFalse);
      expect(enabled('Mois suivant'), isTrue);
      await press(tester, LogicalKeyboardKey.pageUp);
      expect(inCalendar('Janvier 1900'), findsOne);

      await show(tester, value: DateValue(2200, 12, 10));
      expect(enabled('Mois suivant'), isFalse);

      await show(tester, value: DateValue(1789, 7, 14));
      expect(inCalendar('Juillet 1789'), findsOne);
      expect(enabled('Mois précédent'), isTrue);
    });
  });

  group('barre d\'édition', () {
    late Workbook book;
    late String ref;

    setUp(() async {
      book = await Workbook.create();
      ref = '${(await book.column('Échéance')).letter}1';
    });
    tearDown(() => book.store.close());

    Future<void> open(WidgetTester tester) async {
      await pumpApp(tester, book.store);
      await click(tester, find.text('Tâches'));
      await click(tester, cell(ref));
    }

    Future<void> dropDown(WidgetTester tester) =>
        click(tester, find.byTooltip('Choisir une date'));

    EditableText inCell(WidgetTester tester) => tester.widget<EditableText>(
      find.descendant(of: cellField(ref), matching: find.byType(EditableText)),
    );

    testWidgets('se déroule sous le champ, aligné à gauche, sans boîte de '
        'dialogue', (tester) async {
      await open(tester);
      await dropDown(tester);

      expect(find.byType(Dialog), findsNothing);
      expect(inCalendar('Décembre 2026'), findsOne);
      final panel = tester.getRect(find.byKey(const Key('popover-panel')));
      final field = tester.getRect(barField());
      expect(panel.left, moreOrLessEquals(field.left, epsilon: 1));
      expect(panel.top, greaterThan(field.bottom));
      expect(panel.top - field.bottom, lessThan(8));
    }, variant: linux);

    testWidgets('choisir un jour l\'enregistre, referme le calendrier et rend '
        'la saisie à la cellule', (tester) async {
      await open(tester);
      await dropDown(tester);
      await click(tester, day('mercredi 16 décembre 2026'));

      expect(calendar, findsNothing);
      expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 16));
      expect(inCell(tester).controller.text, '16/12/2026');
      expect(inCell(tester).focusNode.hasFocus, isTrue);
      // La date est sélectionnée : en taper une autre la remplace.
      expect(
        inCell(tester).controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 10),
      );

      // En une seule étape d'annulation.
      await click(tester, find.byTooltip('Annuler (Ctrl+Z)'));
      expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 4));
      expect(inCell(tester).controller.text, '04/12/2026');
    }, variant: linux);

    testWidgets('« Effacer » vide la cellule', (tester) async {
      await open(tester);
      await dropDown(tester);
      await click(tester, inCalendar('Effacer'));

      expect(calendar, findsNothing);
      expect(await book.cell(0, 'Échéance'), isNull);
      expect(inCell(tester).controller.text, '');
    }, variant: linux);

    testWidgets('au clavier, sans quitter le calendrier', (tester) async {
      await open(tester);
      await dropDown(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.enter);

      expect(calendar, findsNothing);
      expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 12));
      expect(editReference('Échéance:1'), findsOne);
    }, variant: linux);

    testWidgets('s\'ouvre sur la date en train d\'être tapée', (tester) async {
      await open(tester);
      await tester.enterText(barField(), '14/07/2019');
      await dropDown(tester);
      expect(inCalendar('Juillet 2019'), findsOne);
    }, variant: linux);

    testWidgets(
      'choisir remplace une saisie incomplète, même pour la date déjà '
      'enregistrée',
      (tester) async {
        await open(tester);
        await tester.enterText(barField(), '14/0');
        await dropDown(tester);
        expect(inCalendar('Décembre 2026'), findsOne);
        await click(tester, day('vendredi 4 décembre 2026'));

        expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 4));
        expect(inCell(tester).controller.text, '04/12/2026');
      },
      variant: linux,
    );

    testWidgets('Échap le referme sans rien changer, la saisie reprend', (
      tester,
    ) async {
      await open(tester);
      await dropDown(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.escape);

      expect(calendar, findsNothing);
      expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 4));
      expect(inCell(tester).focusNode.hasFocus, isTrue);
    }, variant: linux);

    testWidgets('Échap ferme d\'abord la liste des années', (tester) async {
      await open(tester);
      await dropDown(tester);
      await click(tester, inCalendar('Décembre 2026'));
      expect(inCalendar('déc.'), findsOne);

      await press(tester, LogicalKeyboardKey.escape);
      expect(calendar, findsOne);
      expect(inCalendar('déc.'), findsNothing);
      await press(tester, LogicalKeyboardKey.escape);
      expect(calendar, findsNothing);
    }, variant: linux);

    testWidgets('cliquer le bouton, le champ, le vide ou une cellule le '
        'referme', (tester) async {
      await open(tester);
      await dropDown(tester);
      await dropDown(tester);
      expect(calendar, findsNothing, reason: 'bouton');

      await dropDown(tester);
      await click(tester, barField());
      expect(calendar, findsNothing, reason: 'champ');

      await dropDown(tester);
      await clickAt(tester, const Offset(1590, 600));
      expect(calendar, findsNothing, reason: 'vide');

      await dropDown(tester);
      final other = '${(await book.column('Avancement')).letter}3';
      await click(tester, cell(other));
      expect(calendar, findsNothing, reason: 'cellule');
      expect(editReference('Avancement:3'), findsOne);
      expect(await book.cell(0, 'Échéance'), DateValue(2026, 12, 4));
    }, variant: linux);
  });

  group('filtre d\'une colonne Date', () {
    late Workbook book;
    late ProviderContainer container;

    setUp(() async => book = await Workbook.create());
    tearDown(() => book.store.close());

    final panels = find.byKey(const Key('popover-panel'));
    final from = find.byKey(const Key('filter-date-from'));
    final to = find.byKey(const Key('filter-date-to'));

    Future<void> open(
      WidgetTester tester, {
      Size size = const Size(1600, 1000),
    }) async {
      container = await pumpApp(tester, book.store, size: size);
      await click(tester, find.text('Tâches'));
      await click(tester, cell('A1'));
      await click(tester, find.byTooltip('Options de la colonne Échéance'));
    }

    Future<DateRange?> filter() async {
      final column = await book.column('Échéance');
      final spec = container.read(viewSpecProvider(book.tasks.id));
      return spec.query.filters[column.id] as DateRange?;
    }

    testWidgets('se déroule sous le champ, le menu reste ouvert, et le choix '
        'filtre', (tester) async {
      await open(tester);
      await click(tester, from);
      expect(find.byType(Dialog), findsNothing);
      expect(panels, findsNWidgets(2));
      final field = tester.getRect(from);
      final panel = tester.getRect(panels.last);
      expect(panel.left, moreOrLessEquals(field.left, epsilon: 1));
      expect(panel.top, greaterThan(field.bottom));

      await click(tester, inCalendar('Aujourd\'hui'));
      expect(calendar, findsNothing);
      expect(panels, findsOne);
      final today = DateValue.fromDateTime(DateTime.now());
      expect((await filter())?.from, today);

      // L'autre borne, à partir d'un jour choisi dans le calendrier.
      await click(tester, to);
      await click(tester, find.byTooltip('Mois suivant'));
      final next = DateTime.utc(today.date.year, today.date.month + 1, 15);
      await click(
        tester,
        find.descendant(of: calendar, matching: find.text('15')),
      );
      expect(panels, findsOne);
      expect((await filter())?.from, today);
      expect((await filter())?.to, DateValue.fromDateTime(next));
    }, variant: linux);

    testWidgets('rouvert, montre la date choisie ; « Effacer » la retire', (
      tester,
    ) async {
      await open(tester);
      final column = await book.column('Échéance');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(column.id, DateRange(from: DateValue(2025, 3, 30)));
      await tester.pumpAndSettle();
      await click(tester, from);
      expect(inCalendar('Mars 2025'), findsOne);
      await click(tester, inCalendar('Effacer'));

      expect(panels, findsOne);
      expect(await filter(), isNull);
    }, variant: linux);

    testWidgets('la croix retire la date sans ouvrir le calendrier', (
      tester,
    ) async {
      await open(tester);
      final column = await book.column('Échéance');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .setFilter(column.id, DateRange(from: DateValue(2025, 3, 30)));
      await tester.pumpAndSettle();
      await click(tester, find.byTooltip('Retirer la date'));

      expect(calendar, findsNothing);
      expect(await filter(), isNull);
    }, variant: linux);

    testWidgets('Échap ferme le calendrier, puis le menu', (tester) async {
      await open(tester);
      await click(tester, from);
      await press(tester, LogicalKeyboardKey.escape);
      expect(calendar, findsNothing);
      expect(panels, findsOne);
      await press(tester, LogicalKeyboardKey.escape);
      expect(panels, findsNothing);
    }, variant: linux);

    testWidgets('cliquer ailleurs dans le menu ne ferme que le calendrier', (
      tester,
    ) async {
      await open(tester);
      await click(tester, from);
      await click(tester, find.text('TRIER'));
      expect(calendar, findsNothing);
      expect(panels, findsOne);
    }, variant: linux);

    testWidgets('passer d\'un champ à l\'autre', (tester) async {
      await open(tester);
      await click(tester, from);
      await click(tester, to);
      expect(calendar, findsOne);
      expect(panels, findsNWidgets(2));
      expect(
        tester.getRect(panels.last).left,
        greaterThanOrEqualTo(tester.getRect(from).left),
      );
    }, variant: linux);

    testWidgets('cliquer hors des deux les ferme, et rend la saisie à la '
        'cellule', (tester) async {
      await open(tester);
      await click(tester, from);
      await clickAt(tester, const Offset(1590, 900));
      expect(panels, findsNothing);
      final inCell = find.descendant(
        of: cellField('A1'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(inCell).focusNode.hasFocus, isTrue);
    }, variant: linux);

    testWidgets('s\'ouvre au-dessus quand la place manque dessous', (
      tester,
    ) async {
      await open(tester, size: const Size(1600, 640));
      await click(tester, from);
      final field = tester.getRect(
        find.descendant(of: from, matching: find.byType(DateDropdown)),
      );
      final panel = tester.getRect(panels.last);
      expect(panel.bottom, lessThanOrEqualTo(field.top));
      expect(panel.top, greaterThanOrEqualTo(0));
    }, variant: linux);
  });
}
