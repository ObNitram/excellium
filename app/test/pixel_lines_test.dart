import 'dart:math';

import 'package:excellium_app/app/excellium_app.dart';
import 'package:excellium_app/features/calendar/calendar_view.dart';
import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/grid/group_rows.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/features/workbook/sheet_tabs.dart';
import 'package:excellium_app/shared/pixel_lines.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Les traits font un nombre entier de pixels de l'écran, d'une seule
/// couleur, même sur un écran réglé à 125 % ou 150 % où 1 point fait 1,25 ou
/// 1,5 pixel.
///
/// L'application est dessinée avec lissage ([debugSmoothLines]) : un trait mal
/// placé est alors étalé sur deux pixels, comme avec Impeller. À lancer aussi
/// avec Impeller : `flutter test --enable-impeller`.
void main() {
  late Workbook book;
  final boundary = GlobalKey();

  setUp(() async {
    debugSmoothLines = true;
    book = await Workbook.create();
  });
  tearDown(() {
    debugSmoothLines = false;
    return book.store.close();
  });

  void setScreen(WidgetTester tester, double ratio) {
    tester.view.physicalSize = Size(1600 * ratio, 1000 * ratio);
    tester.view.devicePixelRatio = ratio;
  }

  /// Ouvre la feuille « Tâches » sur un écran à [ratio] pixels par point.
  Future<ProviderContainer> open(
    WidgetTester tester,
    double ratio, {
    double zoom = 1,
  }) async {
    await tester.runAsync(loadAppFonts);
    setScreen(tester, ratio);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: ProviderScope(
          overrides: [
            storeProvider.overrideWithValue(book.store),
            formulaEngineProvider.overrideWithValue(ExcelliumFormulaEngine()),
          ],
          child: const ExcelliumApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ExcelliumApp)),
    );
    if (zoom != 1) {
      container.read(zoomProvider.notifier).set(zoom);
      await tester.pumpAndSettle();
    }
    return container;
  }

  /// Les suites de pixels identiques (couleur, longueur) rencontrées de [from]
  /// à [to], deux points de l'écran sur la même ligne ou la même colonne.
  Future<List<(String, int)>> runs(
    WidgetTester tester,
    Offset from,
    Offset to,
  ) async {
    final ratio = tester.view.devicePixelRatio;
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    return (await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: ratio);
      final data = (await image.toByteData())!;
      final start = from * ratio;
      final end = to * ratio;
      final steps = max(end.dx - start.dx, end.dy - start.dy).round();
      final vertical = from.dx == to.dx;
      final result = <(String, int)>[];
      for (var step = 0; step < steps; step++) {
        final x = start.dx.floor() + (vertical ? 0 : step);
        final y = start.dy.floor() + (vertical ? step : 0);
        final i = (y * image.width + x) * 4;
        final color = [
          for (var c = 0; c < 3; c++)
            data.getUint8(i + c).toRadixString(16).padLeft(2, '0'),
        ].join();
        if (result.isNotEmpty && result.last.$1 == color) {
          result.last = (color, result.last.$2 + 1);
        } else {
          result.add((color, 1));
        }
      }
      return result;
    }))!;
  }

  /// Vérifie que de [from] à [to] il n'y a que des fonds et des traits francs,
  /// d'une épaisseur juste, et au moins [atLeast] traits.
  Future<void> expectSharp(
    WidgetTester tester,
    Offset from,
    Offset to, {
    double zoom = 1,
    int atLeast = 1,
  }) async {
    const fills = {'ffffff', 'f4f5f7', 'fafbfc'};
    const lines = {'e3e6ea', 'd5d9df'};
    final found = await runs(tester, from, to);
    expect(
      found.map((run) => run.$1),
      everyElement(isIn({...fills, ...lines})),
      reason: '$found',
    );
    // 1 point donne 1 pixel, et 2 à partir d'une échelle de 2.
    final thickness = max(1, (tester.view.devicePixelRatio * zoom).floor());
    final thick = [
      for (final (color, length) in found)
        if (lines.contains(color)) length,
    ];
    expect(thick, everyElement(thickness), reason: '$found');
    expect(thick.length, greaterThanOrEqualTo(atLeast), reason: '$found');
  }

  /// Vérifie que les quatre bords de [finder] tombent sur un pixel entier.
  void expectOnPixels(WidgetTester tester, Finder finder) {
    final ratio = tester.view.devicePixelRatio;
    final rect = tester.getRect(finder);
    for (final edge in [rect.left, rect.top, rect.right, rect.bottom]) {
      expect(
        edge * ratio,
        closeTo((edge * ratio).roundToDouble(), 1e-6),
        reason: '$finder : $rect à $ratio pixels par point',
      );
    }
  }

  /// Traits de la table : entre les lignes, dans la marge gauche de la colonne
  /// A, puis entre les colonnes, en haut de la ligne 3, au-dessus du texte.
  Future<void> expectSharpGrid(WidgetTester tester, {double zoom = 1}) async {
    final a1 = tester.getRect(cell('A1'));
    final b3 = tester.getRect(cell('B3'));
    await expectSharp(
      tester,
      Offset(a1.left + 3, a1.top - 20),
      Offset(a1.left + 3, b3.bottom + 2),
      zoom: zoom,
      atLeast: 3,
    );
    await expectSharp(
      tester,
      Offset(a1.left - 20, b3.top + 3),
      Offset(b3.right + 2, b3.top + 3),
      zoom: zoom,
      atLeast: 3,
    );
  }

  for (final ratio in [1.0, 1.25, 1.5, 1.75, 2.0]) {
    for (final zoom in [0.75, 0.9, 1.0, 1.25, 1.5, 2.0]) {
      testWidgets('écran à ${(ratio * 100).round()} %, zoom à '
          '${(zoom * 100).round()} % : les traits de la table sont nets', (
        tester,
      ) async {
        await open(tester, ratio, zoom: zoom);
        await expectSharpGrid(tester, zoom: zoom);
      });
    }
  }

  for (final ratio in [1.0, 1.25, 1.5, 1.75]) {
    final screen = 'écran à ${(ratio * 100).round()} %';

    testWidgets('$screen : largeur et hauteur réglées à la souris', (
      tester,
    ) async {
      // Une largeur glissée à la souris tombe rarement juste.
      await book.service.resizeColumn(await book.column('Tâche'), 155.33203125);
      await book.service.resizeRow((await book.rows())[0], 31.37);
      await open(tester, ratio);
      await expectSharpGrid(tester);
      // Les cases elles-mêmes font un nombre entier de pixels.
      for (final name in ['A1', 'B1', 'B3']) {
        expectOnPixels(tester, cell(name));
      }
    });

    testWidgets('$screen : vue regroupée et filtrée', (tester) async {
      final container = await open(tester, ratio);
      container.read(viewSpecProvider(book.tasks.id).notifier)
        ..setGroupBy((await book.column('Statut')).id)
        ..setFilter(
          (await book.column('Budget')).id,
          const NumberRange(min: 100),
        );
      await tester.pumpAndSettle();
      // Replier un groupe déplace les suivants sans les redessiner : chaque
      // élément de la liste doit donc faire un nombre entier de pixels.
      final headers = find.byType(GroupHeader);
      expect(headers, findsAtLeast(2));
      for (var i = 0; i < headers.evaluate().length; i++) {
        expectOnPixels(tester, headers.at(i));
      }
      final footers = find.byType(GroupAddRow);
      for (var i = 0; i < footers.evaluate().length; i++) {
        expectOnPixels(tester, footers.at(i));
      }
      // Le message de fin de liste, dont la hauteur dépend du texte.
      expectOnPixels(
        tester,
        find
            .ancestor(
              of: find.textContaining('filtres'),
              matching: find.byType(RepaintBoundary),
            )
            .first,
      );
    });

    testWidgets('$screen : après un défilement', (tester) async {
      for (var i = 0; i < 60; i++) {
        await book.service.addRow(book.tasks.id);
      }
      await open(tester, ratio);
      final at = tester.getCenter(cell('B3'));
      for (final delta in [7.3, 2.1]) {
        await tester.sendEventToBinding(
          PointerScrollEvent(position: at, scrollDelta: Offset(0, delta)),
        );
        await tester.pumpAndSettle();
      }
      final a5 = tester.getRect(cell('A5'));
      final a9 = tester.getRect(cell('A9'));
      await expectSharp(
        tester,
        Offset(a5.left + 3, a5.top - 2),
        Offset(a5.left + 3, a9.bottom),
        atLeast: 4,
      );
    });

    testWidgets('$screen : cases de calcul, volet réglé à la souris', (
      tester,
    ) async {
      final container = await open(tester, ratio);
      // Le volet se déplace sans que ses lignes soient redessinées.
      container.read(calcPaneProvider.notifier).setHeight(150.37);
      await tester.pumpAndSettle();
      final first = tester.getRect(
        find.bySemanticsLabel(RegExp('^Case de calcul 1, colonne Tâche')),
      );
      await expectSharp(
        tester,
        Offset(first.left + 3, first.top + 2),
        Offset(first.left + 3, first.top + 90),
        atLeast: 2,
      );
    });

    testWidgets('$screen : une ligne change de hauteur', (tester) async {
      await open(tester, ratio);
      // Les lignes du dessous descendent sans être redessinées.
      await book.service.resizeRow((await book.rows())[0], 31.37);
      await tester.pumpAndSettle();
      final a2 = tester.getRect(cell('A2'));
      final a3 = tester.getRect(cell('A3'));
      await expectSharp(
        tester,
        Offset(a2.left + 3, a2.top + 4),
        Offset(a2.left + 3, a3.bottom + 2),
        atLeast: 2,
      );
    });

    testWidgets('$screen : une barre change de hauteur', (tester) async {
      await open(tester, ratio);
      // Fenêtre étroite : quand une cellule est choisie, les outils de style
      // passent sur plusieurs lignes et poussent la table vers le bas, sans
      // que ses lignes soient redessinées.
      tester.view.physicalSize = Size(620 * ratio, 1000 * ratio);
      await tester.pumpAndSettle();
      final before = tester.getRect(cell('A1')).top;
      await tester.tap(cell('A1'));
      await tester.pumpAndSettle();
      final a2 = tester.getRect(cell('A2'));
      final a3 = tester.getRect(cell('A3'));
      expect(tester.getRect(cell('A1')).top, isNot(before));
      await expectSharp(
        tester,
        Offset(a2.left + 3, a2.top + 4),
        Offset(a2.left + 3, a3.bottom + 2),
        atLeast: 2,
      );
    });

    testWidgets('$screen : séparateurs des barres', (tester) async {
      await open(tester, ratio);
      final separators = find.byType(VLine);
      expect(separators, findsWidgets);
      for (var i = 0; i < separators.evaluate().length; i++) {
        final rect = tester.getRect(separators.at(i));
        await expectSharp(
          tester,
          Offset(rect.left - 4, rect.center.dy),
          Offset(rect.right + 4, rect.center.dy),
        );
      }
    });

    testWidgets('$screen : bords de l\'onglet actif', (tester) async {
      await open(tester, ratio);
      final tabs = tester.getRect(find.byType(SheetTabs));
      final label = tester.getRect(
        find.descendant(
          of: find.byType(SheetTabs),
          matching: find.text('Tâches'),
        ),
      );
      await expectSharp(
        tester,
        Offset(label.left - 24, tabs.top + 5),
        Offset(label.right + 40, tabs.top + 5),
        atLeast: 2,
      );
    });

    testWidgets('$screen : calendrier', (tester) async {
      await open(tester, ratio);
      await tester.tap(find.textContaining('Affichage : '));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Calendrier'));
      await tester.pumpAndSettle();
      final view = tester.getRect(find.byType(CalendarView));
      // Dans la marge haute de la première semaine, sous les jours.
      final monday = tester.getRect(find.text('lun.'));
      await expectSharp(
        tester,
        Offset(view.left + 4, monday.bottom + 11),
        Offset(view.right - 4, monday.bottom + 11),
        atLeast: 8,
      );
      // Dans la marge gauche du lundi, de haut en bas.
      await expectSharp(
        tester,
        Offset(view.left + 20, monday.top - 12),
        Offset(view.left + 20, view.bottom - 4),
        atLeast: 5,
      );
    });
  }

  testWidgets('la fenêtre passe sur un écran d\'une autre échelle', (
    tester,
  ) async {
    for (var i = 0; i < 60; i++) {
      await book.service.addRow(book.tasks.id);
    }
    await open(tester, 1.5);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(cell('B3')),
        scrollDelta: const Offset(0, 22),
      ),
    );
    await tester.pumpAndSettle();
    for (final ratio in [1.25, 1.75, 1.0, 1.5]) {
      setScreen(tester, ratio);
      await tester.pumpAndSettle();
      final a5 = tester.getRect(cell('A5'));
      final a9 = tester.getRect(cell('A9'));
      await expectSharp(
        tester,
        Offset(a5.left + 3, a5.top - 2),
        Offset(a5.left + 3, a9.bottom),
        atLeast: 4,
      );
    }
  });

  testWidgets('un trait seul est redessiné quand l\'échelle change', (
    tester,
  ) async {
    setScreen(tester, 1);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: const ColoredBox(
          color: AppColors.surface,
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: EdgeInsets.all(10),
              // Rien d'autre ici ne demande à être redessiné.
              child: RepaintBoundary(
                child: Lined(
                  edges: [Edges.all(Line(AppColors.gridLine))],
                  child: SizedBox(width: 50, height: 50),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    setScreen(tester, 1.5);
    await tester.pump();
    await expectSharp(
      tester,
      const Offset(4, 35),
      const Offset(70, 35),
      atLeast: 2,
    );
  });

  group('défilement au pixel près', () {
    Future<PixelScrollController> pumpList(
      WidgetTester tester, {
      double scale = 1.5,
    }) async {
      final controller = PixelScrollController()..scale = scale;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ListView.builder(
            controller: controller,
            itemExtent: 28,
            itemCount: 100,
            itemBuilder: (context, index) => Text('$index'),
          ),
        ),
      );
      return controller;
    }

    Matcher onPixel(double scale) => predicate<double>(
      (offset) => (offset * scale - (offset * scale).round()).abs() < 1e-6,
      'tombe sur un pixel entier',
    );

    testWidgets('la molette s\'arrête sur un pixel', (tester) async {
      final controller = await pumpList(tester);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(ListView)),
          scrollDelta: const Offset(0, 10.4),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.offset, onPixel(1.5));
      expect(controller.offset, closeTo(10.4, 0.34));
    });

    testWidgets('les petits déplacements d\'un pavé tactile s\'ajoutent', (
      tester,
    ) async {
      final controller = await pumpList(tester, scale: 1);
      final at = tester.getCenter(find.byType(ListView));
      // Chacun fait moins d'un demi-pixel : arrondis un par un, ils ne
      // feraient jamais bouger la liste.
      for (var i = 0; i < 100; i++) {
        await tester.sendEventToBinding(
          PointerScrollEvent(position: at, scrollDelta: const Offset(0, 0.3)),
        );
      }
      await tester.pumpAndSettle();
      expect(controller.offset, onPixel(1));
      expect(controller.offset, closeTo(30, 1));
    });

    testWidgets('glisser lentement fait défiler de la même distance', (
      tester,
    ) async {
      final controller = await pumpList(tester, scale: 1);
      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await gesture.panZoomStart(tester.getCenter(find.byType(ListView)));
      var pan = 0.0;
      for (var i = 0; i < 200; i++) {
        pan -= 0.3;
        await gesture.panZoomUpdate(
          tester.getCenter(find.byType(ListView)),
          pan: Offset(0, pan),
          timeStamp: Duration(milliseconds: 16 * i),
        );
        await tester.pump(const Duration(milliseconds: 16));
        expect(controller.offset, onPixel(1));
      }
      await gesture.panZoomEnd();
      await tester.pumpAndSettle();
      // 60 points, moins le seuil qui déclenche le glissement.
      expect(controller.offset, greaterThan(35));
      expect(controller.offset, lessThanOrEqualTo(61));
    });

    testWidgets(
      'une position hors pixel est corrigée au changement d\'échelle',
      (tester) async {
        final controller = await pumpList(tester);
        controller.jumpTo(10);
        await tester.pumpAndSettle();
        controller.scale = 1.25;
        tester.view.physicalSize = const Size(900, 700);
        addTearDown(tester.view.reset);
        await tester.pumpAndSettle();
        expect(controller.offset, onPixel(1.25));
      },
    );
  });

  testWidgets('un fond reçoit les clics, un simple trait les laisse passer', (
    tester,
  ) async {
    Future<bool> tapThrough(Color? color) async {
      var behind = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => behind = true,
              ),
              Lined(
                color: color,
                edges: const [gridCellEdges],
                child: const SizedBox.expand(),
              ),
            ],
          ),
        ),
      );
      await tester.tapAt(const Offset(50, 50));
      return behind;
    }

    expect(await tapThrough(null), isTrue);
    expect(await tapThrough(const Color(0xFFFFFFFF)), isFalse);
  });
}
