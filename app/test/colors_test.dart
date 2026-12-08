import 'package:excellium_app/features/editing/reference_picker.dart';
import 'package:excellium_app/features/styling/custom_color_panel.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/app/theme.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The colors made by the user, for the text, the fill and the pills, and the
/// colors of the pills of categories and references.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  Future<void> openTasks(WidgetTester tester) async {
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester tester, Finder target) async {
    await tester.tap(target, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
  }

  Finder codeField() => find.descendant(
    of: find.byType(CustomColorPanel),
    matching: find.byType(TextField),
  );

  bool applyEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Appliquer'))
          .onPressed !=
      null;

  /// That of the pill of [label] in the cell at [reference].
  int? pillColorIn(WidgetTester tester, String reference, String label) =>
      tester
          .widget<CategoryPill>(
            find.descendant(
              of: cell(reference),
              matching: find.widgetWithText(CategoryPill, label),
            ),
          )
          .color;

  group('code hexadécimal', () {
    test('avec ou sans #, en majuscules ou minuscules, ou en forme '
        'courte', () {
      expect(colorOfHexCode('#2E7D32'), 0xFF2E7D32);
      expect(colorOfHexCode(' 2e7d32 '), 0xFF2E7D32);
      expect(colorOfHexCode('#F80'), 0xFFFF8800);
    });

    test('tout autre texte n\'est pas une couleur', () {
      for (final code in ['', '#', '2E7D', '2E7D3', '2E7D320', 'GGGGGG']) {
        expect(colorOfHexCode(code), isNull, reason: code);
      }
      expect(colorOfHexCode('-12345'), isNull);
    });

    test('le code d\'une couleur, sans son alpha', () {
      expect(hexCodeOf(0xFF2E7D32), '2E7D32');
      expect(hexCodeOf(0x80000A0B), '000A0B');
    });
  });

  group('couleur personnalisée', () {
    testWidgets('un code tapé s\'applique au remplissage, puis la couleur est '
        'proposée sous « Personnalisées », pour le remplissage '
        'seulement', (tester) async {
      await openTasks(tester);
      await tap(tester, find.text('Tâche').first);
      await tap(tester, find.byTooltip('Couleur de remplissage'));
      expect(find.text('PERSONNALISÉES'), findsNothing);

      await tap(tester, find.byKey(const Key('custom-color')));
      // A pasted code loses its #, and is written in capitals.
      await tester.enterText(codeField(), '#2e7d32');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(codeField()).controller!.text, '2E7D32');
      await tap(tester, find.text('Appliquer'));

      expect((await book.column('Tâche')).style.fillColor, 0xFF2E7D32);
      expect(find.byType(CustomColorPanel), findsNothing);

      await tap(tester, find.byTooltip('Couleur de remplissage'));
      expect(find.text('PERSONNALISÉES'), findsOneWidget);
      expect(find.byTooltip('#2E7D32'), findsOneWidget);
      await tap(tester, find.byTooltip('Couleur de remplissage'));

      await tap(tester, find.byTooltip('Couleur du texte'));
      expect(find.byTooltip('#2E7D32'), findsNothing);
    });

    testWidgets('un code incomplet ne s\'applique pas, même avec '
        'Entrée', (tester) async {
      await openTasks(tester);
      await tap(tester, find.text('Tâche').first);
      await tap(tester, find.byTooltip('Couleur du texte'));
      await tap(tester, find.byKey(const Key('custom-color')));

      await tester.enterText(codeField(), '2E7D');
      await tester.pumpAndSettle();
      expect(applyEnabled(tester), isFalse);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.byType(CustomColorPanel), findsOneWidget);
      expect((await book.column('Tâche')).style.textColor, isNull);

      await tester.enterText(codeField(), '2E7D32');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect((await book.column('Tâche')).style.textColor, 0xFF2E7D32);
    });

    testWidgets('la teinte se prend sur la bande, la saturation et la '
        'luminosité sur le carré', (tester) async {
      await openTasks(tester);
      await tap(tester, find.text('Tâche').first);
      await tap(tester, find.byTooltip('Couleur de remplissage'));
      await tap(tester, find.byKey(const Key('custom-color')));

      // Dragged beyond their edges: to red, then to its full saturation and
      // brightness.
      await tester.drag(find.bySemanticsLabel('Teinte'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.drag(
        find.bySemanticsLabel('Saturation et luminosité'),
        const Offset(500, -500),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(codeField()).controller!.text, 'FF0000');

      await tester.drag(
        find.bySemanticsLabel('Saturation et luminosité'),
        const Offset(-500, -500),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(codeField()).controller!.text, 'FFFFFF');

      await tap(tester, find.text('Appliquer'));
      expect((await book.column('Tâche')).style.fillColor, 0xFFFFFFFF);
    });
  });

  group('couleur des puces', () {
    testWidgets('clic droit sur une catégorie de la barre d\'édition : sa '
        'couleur, puis de nouveau celle par défaut', (tester) async {
      await openTasks(tester);
      await tap(tester, cell('C1'));
      await rightClick(tester, find.byKey(const Key('category-En cours')));
      await tap(tester, find.byKey(const Key('pill-color')));
      await tap(tester, find.byTooltip('Orange moyen'));

      expect((await book.column('Statut')).pillColors, {
        'En cours': 0xFFF8C396,
      });
      expect(pillColorIn(tester, 'C1', 'En cours'), 0xFFF8C396);
      expect(find.byKey(const Key('pill-color')), findsNothing);

      await rightClick(tester, find.byKey(const Key('category-En cours')));
      await tap(tester, find.byKey(const Key('pill-color')));
      await tap(tester, inPanel('Couleur par défaut'));

      expect((await book.column('Statut')).pillColors, isEmpty);
      expect(pillColorIn(tester, 'C1', 'En cours'), isNull);
    });

    testWidgets('une référence de la barre d\'édition est une puce, dont le '
        'clic droit donne la couleur à la ligne qu\'elle référence', (
      tester,
    ) async {
      await openTasks(tester);
      await tap(tester, cell('I1'));
      final camille = (await book.cell(0, 'Responsable'))! as ReferenceValue;

      await rightClick(
        tester,
        find.descendant(
          of: find.byType(ReferencePicker),
          matching: find.text('Camille Martin'),
        ),
      );
      await tap(tester, find.byKey(const Key('pill-color')));
      await tap(tester, find.byTooltip('Vert clair'));

      expect((await book.column('Responsable')).pillColors, {
        camille.rowIds.single.value: 0xFFC9EACF,
      });
      expect(pillColorIn(tester, 'I1', 'Camille Martin'), 0xFFC9EACF);
      expect(pillColorIn(tester, 'I2', 'Hugo Petit'), isNull);
    });

    testWidgets('une couleur personnalisée d\'une puce est proposée aux autres '
        'puces de la colonne', (tester) async {
      await book.service.setPillColor(
        await book.column('Statut'),
        'À faire',
        0xFF2E7D32,
      );
      await openTasks(tester);
      await tap(tester, cell('C1'));
      await rightClick(tester, find.byKey(const Key('category-En cours')));
      await tap(tester, find.byKey(const Key('pill-color')));

      await tap(tester, find.byTooltip('#2E7D32'));

      expect((await book.column('Statut')).pillColors, {
        'À faire': 0xFF2E7D32,
        'En cours': 0xFF2E7D32,
      });
    });

    testWidgets('sur une couleur foncée, le texte de la puce est blanc', (
      tester,
    ) async {
      await book.service.setPillColor(
        await book.column('Statut'),
        'À faire',
        0xFF2E7D32,
      );
      await openTasks(tester);

      final text = tester.widget<Text>(
        find.descendant(
          of: find.widgetWithText(CategoryPill, 'À faire'),
          matching: find.text('À faire'),
        ),
      );
      expect(text.style?.color, AppColors.surface);
    });

    testWidgets('la couleur se voit dans la liste des choix et dans les étapes '
        'du Kanban', (tester) async {
      await book.service.setPillColor(
        await book.column('Statut'),
        'Terminé',
        0xFFF8C396,
      );
      await openTasks(tester);
      await tap(tester, cell('C1'));
      await tap(
        tester,
        find.descendant(
          of: cell('C1'),
          matching: find.bySemanticsLabel('Ouvrir la liste'),
        ),
      );

      final dots = find.descendant(
        of: find.byKey(const Key('cell-choices')),
        matching: find.byType(ColorDot),
      );
      expect(dots, findsOneWidget);
      expect(tester.widget<ColorDot>(dots).color, const Color(0xFFF8C396));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tap(tester, find.textContaining('Affichage : '));
      await tap(tester, inPanel('Kanban'));

      expect(find.byType(ColorDot), findsOneWidget);
      expect(
        tester.widget<ColorDot>(find.byType(ColorDot)).color,
        const Color(0xFFF8C396),
      );
    });
  });
}
