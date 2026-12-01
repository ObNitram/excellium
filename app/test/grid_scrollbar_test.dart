import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/grid/grid_scrollbar.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The table always shows a vertical and a horizontal scrollbar, in strips of
/// their own. The thumbs are painted, not built: they are read from the image.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  /// Too small for the nine columns of "Tâches", and for more than a few rows.
  const smallWindow = Size(900, 600);
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);

  /// Between a thumb and the ends of its track.
  const thumbInset = 1.0;

  /// A thumb whose end falls between two pixels is blurred over both.
  const blur = 1.5;

  Future<void> addRows(int count) async {
    for (var index = 0; index < count; index++) {
      await book.service.addRow(book.tasks.id);
    }
  }

  Future<void> openTasks(
    WidgetTester tester, {
    Size size = const Size(1600, 1000),
  }) async {
    await pumpApp(tester, book.store, size: size);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> openLongTable(WidgetTester tester) async {
    await addRows(40);
    await openTasks(tester, size: smallWindow);
  }

  /// In the widget tree, the horizontal bar of the table comes first, then its
  /// vertical bar, then that of the calc cells when they are unfolded.
  final horizontalBar = find.byType(GridScrollbar).first;
  final verticalBar = find.byType(GridScrollbar).at(1);
  final calcVerticalBar = find.byType(GridScrollbar).at(2);

  Rect horizontalTrack(WidgetTester tester) {
    final view = tester.getRect(horizontalBar);
    return Rect.fromLTRB(
      view.left,
      view.bottom - GridScrollbar.thickness,
      view.right - GridScrollbar.thickness,
      view.bottom,
    );
  }

  Rect verticalTrack(WidgetTester tester) {
    final table = tester.getRect(verticalBar);
    return Rect.fromLTRB(
      table.right - GridScrollbar.thickness,
      table.top + AppSizes.rowHeight,
      table.right,
      table.bottom,
    );
  }

  Rect calcVerticalTrack(WidgetTester tester) {
    final calcCells = tester.getRect(calcVerticalBar);
    return Rect.fromLTRB(
      calcCells.right - GridScrollbar.thickness,
      calcCells.top,
      calcCells.right,
      calcCells.bottom,
    );
  }

  final rowsView = find.byType(CustomScrollView).first;
  final calcRowsView = find.byType(CustomScrollView).at(1);

  ScrollPosition rows(WidgetTester tester) =>
      tester.widget<CustomScrollView>(rowsView).controller!.position;

  /// The rows scroll inside the view that scrolls the columns.
  ScrollPosition columnsAround(WidgetTester tester, Finder rowsView) => tester
      .widget<SingleChildScrollView>(
        find
            .ancestor(
              of: rowsView,
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      )
      .controller!
      .position;

  ScrollPosition columns(WidgetTester tester) =>
      columnsAround(tester, rowsView);

  Future<Color> pixel(WidgetTester tester, Offset at) async {
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final color = await tester.runAsync(() async {
      final image = await layer.toImage(
        Rect.fromLTWH(at.dx.floorToDouble(), at.dy.floorToDouble(), 1, 1),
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

  /// Where the thumb starts and ends along [track], read on a line of pixels
  /// through its middle. Null when the track is empty.
  Future<({double start, double end})?> drawnThumb(
    WidgetTester tester,
    Rect track, {
    Color color = AppColors.scrollbarThumb,
  }) async {
    final vertical = track.height > track.width;
    final line = vertical
        ? Rect.fromLTWH(
            track.center.dx.floorToDouble(),
            track.top,
            1,
            track.height,
          )
        : Rect.fromLTWH(
            track.left,
            track.center.dy.floorToDouble(),
            track.width,
            1,
          );
    final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
    final thumbPixels = await tester.runAsync(() async {
      final image = await layer.toImage(line);
      final bytes = (await image.toByteData())!;
      final length = vertical ? image.height : image.width;
      image.dispose();
      return [
        for (var index = 0; index < length; index++)
          if (Color.fromARGB(
                255,
                bytes.getUint8(index * 4),
                bytes.getUint8(index * 4 + 1),
                bytes.getUint8(index * 4 + 2),
              ) ==
              color)
            index,
      ];
    });
    if (thumbPixels!.isEmpty) return null;
    final origin = vertical ? track.top : track.left;
    return (
      start: origin + thumbPixels.first,
      end: origin + thumbPixels.last + 1,
    );
  }

  Offset middleOf(Rect track, ({double start, double end}) thumb) {
    final along = (thumb.start + thumb.end) / 2;
    return track.height > track.width
        ? Offset(track.center.dx, along)
        : Offset(along, track.center.dy);
  }

  Future<void> dragWithMouse(
    WidgetTester tester,
    Offset from,
    Offset by,
  ) async {
    final mouse = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(by);
    await mouse.up();
    await tester.pumpAndSettle();
  }

  Future<void> clickWithMouse(WidgetTester tester, Offset at) async {
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  group('les bandes', () {
    testWidgets('quand tout tient dans la fenêtre, elles sont là, vides', (
      tester,
    ) async {
      await openTasks(tester);

      expect(find.byType(GridScrollbar), findsNWidgets(2));
      final vertical = verticalTrack(tester);
      final horizontal = horizontalTrack(tester);
      expect(await drawnThumb(tester, vertical), isNull);
      expect(await drawnThumb(tester, horizontal), isNull);
      expect(await pixel(tester, vertical.center), AppColors.header);
      expect(await pixel(tester, horizontal.center), AppColors.header);
    });

    testWidgets('le tableau s\'arrête où elles commencent', (tester) async {
      await openLongTable(tester);

      final shownColumns = tester.getRect(
        find
            .ancestor(
              of: rowsView,
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(shownColumns.right, verticalTrack(tester).left);
      expect(tester.getRect(rowsView).bottom, verticalTrack(tester).bottom);
      // The calc bar lies between the rows and the horizontal strip.
      expect(
        verticalTrack(tester).bottom,
        lessThan(horizontalTrack(tester).top),
      );
    });

    testWidgets('la piste horizontale laisse libre le coin sous la barre '
        'verticale, même défilée au bout', (tester) async {
      await openLongTable(tester);
      columns(tester).jumpTo(columns(tester).maxScrollExtent);
      await tester.pump();

      final track = horizontalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;
      expect(thumb.end, closeTo(track.right - thumbInset, blur));
      final corner = Offset(
        track.right + GridScrollbar.thickness / 2,
        track.center.dy,
      );
      expect(await pixel(tester, corner), AppColors.header);
    });
  });

  group('barre verticale', () {
    testWidgets('un long tableau a son curseur en haut, sous les en-têtes', (
      tester,
    ) async {
      await openLongTable(tester);

      final track = verticalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;
      expect(thumb.start, closeTo(track.top + thumbInset, blur));
      // Next to the column headers, the strip stays empty.
      expect(
        await pixel(tester, Offset(track.center.dx, track.top - 10)),
        AppColors.header,
      );
    });

    testWidgets('la longueur du curseur dit quelle part des lignes est '
        'visible', (tester) async {
      await openLongTable(tester);

      final track = verticalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;
      final position = rows(tester);
      final visiblePart =
          position.viewportDimension /
          (position.viewportDimension + position.maxScrollExtent);
      expect(
        thumb.end - thumb.start,
        closeTo((track.height - 2 * thumbInset) * visiblePart, 2 * blur),
      );
    });

    testWidgets('tirer le curseur jusqu\'en bas montre la fin du tableau, le '
        'remonter revient au début', (tester) async {
      await openLongTable(tester);
      final track = verticalTrack(tester);

      var thumb = (await drawnThumb(tester, track))!;
      await dragWithMouse(
        tester,
        middleOf(track, thumb),
        Offset(0, track.height),
      );
      expect(rows(tester).pixels, rows(tester).maxScrollExtent);
      thumb = (await drawnThumb(tester, track))!;
      expect(thumb.end, closeTo(track.bottom - thumbInset, blur));

      await dragWithMouse(
        tester,
        middleOf(track, thumb),
        Offset(0, -track.height),
      );
      expect(rows(tester).pixels, 0);
    });

    testWidgets('tiré de la moitié de sa course, il fait défiler la moitié du '
        'tableau', (tester) async {
      await openLongTable(tester);
      final track = verticalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;
      final course = track.height - 2 * thumbInset - (thumb.end - thumb.start);

      await dragWithMouse(
        tester,
        middleOf(track, thumb),
        Offset(0, course / 2),
      );

      final position = rows(tester);
      expect(
        position.pixels,
        closeTo(
          position.maxScrollExtent / 2,
          // The length of the thumb is known within its blur.
          blur * position.maxScrollExtent / course,
        ),
      );
    });

    testWidgets('un clic dans la piste avance d\'un peu moins d\'un écran, un '
        'clic au-dessus du curseur recule d\'autant', (tester) async {
      await openLongTable(tester);
      final track = verticalTrack(tester);

      await clickWithMouse(tester, track.bottomCenter.translate(0, -3));
      final position = rows(tester);
      expect(position.pixels, closeTo(position.viewportDimension * 0.9, 1));

      await clickWithMouse(tester, track.topCenter.translate(0, 3));
      expect(position.pixels, 0);
    });

    testWidgets('le curseur suit un défilement fait autrement', (tester) async {
      await openLongTable(tester);
      final track = verticalTrack(tester);

      rows(tester).jumpTo(rows(tester).maxScrollExtent);
      await tester.pump();

      final thumb = (await drawnThumb(tester, track))!;
      expect(thumb.end, closeTo(track.bottom - thumbInset, blur));
    });

    testWidgets('des lignes ajoutées font apparaître le curseur', (
      tester,
    ) async {
      await openTasks(tester, size: smallWindow);
      final track = verticalTrack(tester);
      expect(await drawnThumb(tester, track), isNull);

      await addRows(40);
      await tester.pumpAndSettle();

      final thumb = (await drawnThumb(tester, track))!;
      expect(thumb.start, closeTo(track.top + thumbInset, blur));
    });

    testWidgets('survolé, le curseur fonce', (tester) async {
      await openLongTable(tester);
      final track = verticalTrack(tester);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: track.center);
      addTearDown(mouse.removePointer);
      await tester.pumpAndSettle();

      expect(await drawnThumb(tester, track), isNull);
      expect(
        await drawnThumb(tester, track, color: AppColors.fieldBorder),
        isNotNull,
      );
    });

    testWidgets('s\'en servir laisse en place la saisie en cours dans une '
        'cellule', (tester) async {
      await openLongTable(tester);
      await clickWithMouse(tester, tester.getCenter(cell('A1')));
      await tester.enterText(cellField('A1'), 'Refonte');
      final track = verticalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;

      await dragWithMouse(tester, middleOf(track, thumb), const Offset(0, 3));

      expect(rows(tester).pixels, greaterThan(0));
      final field = tester.widget<TextField>(cellField('A1'));
      expect(field.focusNode?.hasFocus, isTrue);
      expect(field.controller?.text, 'Refonte');
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
    }, variant: linux);
  });

  group('barre horizontale', () {
    testWidgets('un tableau plus large que la fenêtre a son curseur à gauche', (
      tester,
    ) async {
      await openLongTable(tester);

      final track = horizontalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;
      expect(thumb.start, closeTo(track.left + thumbInset, blur));
    });

    testWidgets('tirer le curseur jusqu\'à droite montre les dernières '
        'colonnes', (tester) async {
      await openLongTable(tester);
      final track = horizontalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;

      await dragWithMouse(
        tester,
        middleOf(track, thumb),
        Offset(track.width, 0),
      );

      expect(columns(tester).pixels, columns(tester).maxScrollExtent);
      expect(columns(tester).pixels, greaterThan(0));
    });

    testWidgets('elle fait défiler aussi les cases de calcul, qui ont leur '
        'propre barre verticale', (tester) async {
      await openLongTable(tester);
      await tester.tap(find.bySemanticsLabel('Déplier les cases de calcul'));
      await tester.pumpAndSettle();
      expect(find.byType(GridScrollbar), findsNWidgets(3));

      final calcColumns = columnsAround(tester, calcRowsView);
      // Same width on both sides: otherwise the calc cells would stop
      // following their columns at the end of the scrolling.
      expect(calcColumns.viewportDimension, columns(tester).viewportDimension);

      final track = horizontalTrack(tester);
      final thumb = (await drawnThumb(tester, track))!;
      await dragWithMouse(
        tester,
        middleOf(track, thumb),
        Offset(track.width, 0),
      );
      expect(columns(tester).pixels, columns(tester).maxScrollExtent);
      expect(calcColumns.pixels, columns(tester).pixels);

      final calcTrack = calcVerticalTrack(tester);
      final calcThumb = (await drawnThumb(tester, calcTrack))!;
      expect(calcThumb.start, closeTo(calcTrack.top + thumbInset, blur));
    });
  });
}
