import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/workbook/workbook_providers.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/popover.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Whole style bar (undo, zoom, formats, font, colors, borders, functions) and
/// menus of the title bar.
void main() {
  late Workbook book;
  late ProviderContainer container;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> openTasks(WidgetTester tester) async {
    container = await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> selectColumn(WidgetTester tester, String name) =>
      tap(tester, find.text(name).first);

  Future<void> selectCell(WidgetTester tester, String reference) =>
      tap(tester, cell(reference));

  bool enabled(WidgetTester tester, String tooltip) =>
      tester
          .widget<IconBtn>(
            find.ancestor(
              of: find.byTooltip(tooltip),
              matching: find.byType(IconBtn),
            ),
          )
          .onPressed !=
      null;

  Finder textIn(String reference, String text) =>
      find.descendant(of: cell(reference), matching: find.text(text));

  Future<CellStyle> columnStyle(String name) async =>
      (await book.column(name)).style;

  group('survol', () {
    /// The displayed color, read from the image: a hover effect painted under
    /// an opaque background exists, but cannot be seen.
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

    /// Expects that hovering the button [tooltip] changes its background from
    /// [rest] to [hover], without covering its bottom line, [line]. The
    /// background is read near the left edge, where there is neither text nor
    /// icon.
    Future<void> expectHover(
      WidgetTester tester,
      String tooltip, {
      Color rest = AppColors.surface,
      Color hover = AppColors.hover,
      Color? line,
    }) async {
      final target = find.byTooltip(tooltip);
      final rect = tester.getRect(target);
      final background = rect.centerLeft + const Offset(4, 0);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await tester.pumpAndSettle();
      expect(
        await pixel(tester, background),
        rest,
        reason: '« $tooltip » au repos',
      );

      await mouse.moveTo(rect.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        await pixel(tester, background),
        isSameColorAs(hover, threshold: 2 / 255),
        reason: '« $tooltip » survolé',
      );
      if (line != null) {
        expect(
          await pixel(tester, rect.bottomCenter - const Offset(0, 1)),
          line,
          reason: 'trait de « $tooltip » survolé',
        );
      }
      await mouse.removePointer();
      await tester.pumpAndSettle();
    }

    testWidgets('les menus de la barre de style prennent le même fond que '
        'ses boutons', (tester) async {
      await openTasks(tester);
      await selectColumn(tester, 'Budget');

      for (final tooltip in const [
        'Gras',
        'Zoom',
        'Police',
        'Taille de police',
        'Autres formats de nombre',
      ]) {
        await expectHover(tester, tooltip);
      }
    });

    testWidgets('la loupe d\'une référence aussi', (tester) async {
      await openTasks(tester);
      await selectCell(tester, '${(await book.column('Responsable')).letter}1');

      await expectHover(tester, 'Paramétrer la recherche');
    });

    testWidgets('la flèche d\'une colonne et le numéro d\'une ligne '
        's\'assombrissent, teintés ou non', (tester) async {
      Color over(Color color) => Color.alphaBlend(AppColors.hoverOnTint, color);

      await openTasks(tester);
      await selectCell(tester, 'A1');

      // The column and the row of the selected cell are tinted.
      await expectHover(
        tester,
        'Options de la colonne Tâche',
        rest: AppColors.accentTint,
        hover: over(AppColors.accentTint),
        line: AppColors.accent,
      );
      await expectHover(
        tester,
        'Clic droit : options de la ligne 1',
        rest: AppColors.accentTint,
        hover: over(AppColors.accentTint),
        line: AppColors.headerLine,
      );
      await expectHover(
        tester,
        'Options de la colonne Budget',
        rest: AppColors.header,
        hover: over(AppColors.header),
        line: AppColors.headerLine,
      );
      await expectHover(
        tester,
        'Clic droit : options de la ligne 2',
        rest: AppColors.header,
        hover: over(AppColors.header),
        line: AppColors.headerLine,
      );
    });

    testWidgets('la flèche de l\'onglet actif prend le fond des boutons', (
      tester,
    ) async {
      await openTasks(tester);

      await expectHover(
        tester,
        'Options de la feuille Tâches',
        line: AppColors.accent,
      );
    });
  });

  group('annuler et rétablir', () {
    testWidgets('les boutons annulent et rétablissent une saisie', (
      tester,
    ) async {
      await openTasks(tester);
      expect(enabled(tester, 'Annuler (Ctrl+Z)'), isFalse);
      expect(enabled(tester, 'Rétablir (Ctrl+Y)'), isFalse);

      await selectCell(tester, 'A1');
      await enterInEditBar(tester, 'Refonte');
      expect(await book.cell(0, 'Tâche'), const TextValue('Refonte'));
      expect(enabled(tester, 'Annuler (Ctrl+Z)'), isTrue);

      await tap(tester, find.byTooltip('Annuler (Ctrl+Z)'));
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
      expect(enabled(tester, 'Rétablir (Ctrl+Y)'), isTrue);

      await tap(tester, find.byTooltip('Rétablir (Ctrl+Y)'));
      expect(await book.cell(0, 'Tâche'), const TextValue('Refonte'));
    });

    testWidgets('Ctrl+Z annule dans le classeur quand aucune saisie n\'est '
        'en cours, et la frappe sinon', (tester) async {
      await openTasks(tester);
      await tester.tap(cell('A1'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Refonte');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      // The field moved to the next row, without any input in progress.
      expect(editReference('Tâche:2'), findsOneWidget);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(await book.cell(0, 'Tâche'), const TextValue('Refonte'));

      // Input in progress: Ctrl+Z does not touch the workbook.
      tester.testTextInput.enterText('Brouillon');
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(await book.cell(0, 'Tâche'), const TextValue('Refonte'));
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('une colonne supprimée revient avec ses valeurs', (
      tester,
    ) async {
      await openTasks(tester);
      await openColumnMenu(tester, 'Budget');
      await tap(tester, inPanel('Supprimer la colonne'));
      expect(find.textContaining('Ctrl+Z annule la suppression'), findsOne);
      await tap(tester, find.widgetWithText(FilledButton, 'Supprimer'));
      expect(find.text('Budget'), findsNothing);

      await tap(tester, find.byTooltip('Annuler (Ctrl+Z)'));
      expect(find.text('Budget'), findsWidgets);
      expect(await book.cell(0, 'Budget'), const NumberValue(1200));
    });
  });

  group('zoom', () {
    testWidgets('le menu du zoom agrandit la feuille', (tester) async {
      await openTasks(tester);
      final normal = tester.getRect(cell('A1')).size;

      await tap(tester, find.byTooltip('Zoom'));
      await tap(tester, inPanel('150 %'));

      expect(container.read(zoomProvider), 1.5);
      expect(tester.getRect(cell('A1')).size, normal * 1.5);
      // The cells can still be clicked at the right place.
      await selectCell(tester, 'B2');
      expect(editReference('Budget:2'), findsOneWidget);
    });

    testWidgets('Ctrl+- et Ctrl+0 règlent le zoom', (tester) async {
      await openTasks(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.minus);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(container.read(zoomProvider), 0.9);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(container.read(zoomProvider), 1);
    });
  });

  group('police et taille', () {
    testWidgets('trois polices au choix, appliquées aux cellules', (
      tester,
    ) async {
      await openTasks(tester);
      await selectColumn(tester, 'Tâche');

      await tap(tester, find.byTooltip('Police'));
      expect(inPanel('Inter'), findsOneWidget);
      expect(inPanel('Liberation Serif'), findsOneWidget);
      expect(inPanel('JetBrains Mono'), findsOneWidget);
      await tap(tester, inPanel('JetBrains Mono'));

      expect((await columnStyle('Tâche')).font, CellFont.mono);
      final text = tester.widget<Text>(textIn('A1', 'Maquette'));
      expect(text.style?.fontFamily, 'JetBrains Mono');
    });

    testWidgets('la taille se choisit en points', (tester) async {
      await openTasks(tester);
      await selectCell(tester, 'A2');

      await tap(tester, find.byTooltip('Taille de police'));
      await tap(tester, inPanel('14'));

      final rows = await book.rows();
      final tache = await book.column('Tâche');
      expect(rows[1].styles[tache.id]?.fontSize, 14);
      // The selected cell is an input field, which follows the style.
      final field = tester.widget<EditableText>(
        find.descendant(of: cell('A2'), matching: find.byType(EditableText)),
      );
      expect(field.style.fontSize, closeTo(18.2, 0.01));
      // Once the cell is left, so does the displayed text.
      await selectCell(tester, 'A1');
      final text = tester.widget<Text>(textIn('A2', 'Import CSV'));
      expect(text.style?.fontSize, closeTo(18.2, 0.01));
    });
  });

  group('couleurs et bordures', () {
    testWidgets('couleur du texte, remplissage, puis retour au défaut', (
      tester,
    ) async {
      await openTasks(tester);
      await selectColumn(tester, 'Tâche');

      await tap(tester, find.byTooltip('Couleur du texte'));
      await tap(tester, find.byTooltip('Rouge'));
      expect((await columnStyle('Tâche')).textColor, 0xFFB3261E);
      final text = tester.widget<Text>(textIn('A1', 'Maquette'));
      expect(text.style?.color, const Color(0xFFB3261E));

      await tap(tester, find.byTooltip('Couleur de remplissage'));
      await tap(tester, find.byTooltip('Jaune très clair'));
      expect((await columnStyle('Tâche')).fillColor, 0xFFFFF8D6);

      await tap(tester, find.byTooltip('Couleur de remplissage'));
      await tap(tester, inPanel('Aucun remplissage'));
      expect((await columnStyle('Tâche')).fillColor, 0);
    });

    testWidgets('le nom d\'une couleur s\'affiche au survol, dans son '
        'panneau', (tester) async {
      await openTasks(tester);
      await selectColumn(tester, 'Tâche');
      await tap(tester, find.byTooltip('Couleur du texte'));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byTooltip('Rouge')));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(find.text('Rouge'), findsOne);
    });

    testWidgets('encadrer une cellule', (tester) async {
      await openTasks(tester);
      await selectCell(tester, 'A1');
      await tap(tester, find.byTooltip('Bordures'));
      await tap(tester, inPanel('Encadrer'));

      final rows = await book.rows();
      final tache = await book.column('Tâche');
      expect(rows[0].styles[tache.id]?.border, CellBorder.box);
    });

    testWidgets('retour à la ligne pour une colonne Texte', (tester) async {
      await openTasks(tester);
      await selectColumn(tester, 'Tâche');
      await tap(tester, find.byTooltip('Retour à la ligne automatique'));

      expect((await columnStyle('Tâche')).wrap, isTrue);
      final text = tester.widget<Text>(textIn('A1', 'Maquette'));
      expect(text.maxLines, isNull);
    });
  });

  group('format des nombres', () {
    testWidgets('décimales et symbole €', (tester) async {
      await openTasks(tester);
      await selectColumn(tester, 'Budget');

      await tap(tester, find.byTooltip('Ajouter des décimales'));
      await tap(tester, find.byTooltip('Ajouter des décimales'));
      expect((await columnStyle('Budget')).decimals, 2);
      expect(textIn('B1', '1 200,00'), findsOneWidget);

      await tap(tester, find.byTooltip('Format monétaire'));
      expect(textIn('B1', '1 200,00 €'), findsOneWidget);

      await tap(tester, find.byTooltip('Réduire les décimales'));
      expect(textIn('B1', '1 200,0 €'), findsOneWidget);
    });

    testWidgets('« 123 » propose les formats, % change le type', (
      tester,
    ) async {
      await openTasks(tester);
      await selectColumn(tester, 'Budget');

      await tap(tester, find.byTooltip('Autres formats de nombre'));
      await tap(tester, inPanel('Nombre'));
      expect(textIn('B2', '850,00'), findsOneWidget);

      await tap(tester, find.byTooltip('Autres formats de nombre'));
      await tap(tester, inPanel('Automatique'));
      expect(textIn('B2', '850'), findsOneWidget);

      await tap(
        tester,
        find.byTooltip('Format pourcentage (toute la colonne)'),
      );
      expect((await book.column('Budget')).type, ColumnType.percent);
    });

    testWidgets('Σ écrit le calcul sous la colonne', (tester) async {
      await openTasks(tester);
      await selectColumn(tester, 'Budget');

      await tap(tester, find.byTooltip('Fonctions'));
      await tap(tester, inPanel('Somme'));

      expect((await book.column('Budget')).calcCells, {0: '=Somme(Budget)'});
      expect(editReference('Calcul 1 · Budget'), findsOneWidget);
      expect(
        find.descendant(
          of: find.bySemanticsLabel(
            RegExp('^Case de calcul 1, colonne Budget'),
          ),
          matching: find.text('2 650'),
        ),
        findsOneWidget,
      );
    });
  });

  group('menus', () {
    Future<void> menu(WidgetTester tester, String name, String entry) async {
      await tap(tester, find.text(name));
      await tap(tester, inPanel(entry));
    }

    testWidgets('Fichier › Nouvelle feuille', (tester) async {
      await openTasks(tester);
      await menu(tester, 'Fichier', 'Nouvelle feuille');

      final sheets = await book.store.sheets.getSheets();
      expect(sheets, hasLength(3));
      expect(container.read(activeSheetProvider)?.id, sheets.last.id);
    });

    testWidgets('Édition › Annuler, Insertion › Ligne', (tester) async {
      await openTasks(tester);
      final before = (await book.rows()).length;

      await menu(tester, 'Insertion', 'Ligne');
      expect(await book.rows(), hasLength(before + 1));

      await menu(tester, 'Édition', 'Annuler');
      expect(await book.rows(), hasLength(before));
    });

    testWidgets('Affichage › Kanban, puis Grille', (tester) async {
      await openTasks(tester);
      await menu(tester, 'Affichage', 'Kanban');
      expect(find.text('Ajouter une étape'), findsOneWidget);

      await menu(tester, 'Affichage', 'Grille');
      expect(cell('A1'), findsOneWidget);
    });

    testWidgets('Données › Trier sur la colonne sélectionnée', (tester) async {
      await openTasks(tester);
      await selectColumn(tester, 'Budget');
      await menu(tester, 'Données', 'Trier par ordre croissant');

      expect(find.text('Trié par Budget, croissant'), findsOneWidget);
    });

    testWidgets('sans sélection, les entrées qui en ont besoin sont '
        'inactives', (tester) async {
      await openTasks(tester);
      await tap(tester, find.text('Format'));
      final gras = tester.widget<PanelItem>(
        find.ancestor(of: inPanel('Gras'), matching: find.byType(PanelItem)),
      );
      expect(gras.onTap, isNull);
    });
  });
}
