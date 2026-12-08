import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// The panel of the history, from the style bar: the steps, going back to one
/// of them, and undoing one alone.
void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  const firstInput = 'Saisie dans « Tâche », ligne 1';
  const secondInput = 'Saisie dans « Tâche », ligne 2';
  const thirdInput = 'Saisie dans « Tâche », ligne 3';
  const historyStart = 'Début de l\'historique';

  Future<void> openTasks(WidgetTester tester) async {
    await pumpApp(tester, book.store);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String reference, String text) async {
    await tester.tap(cell(reference), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText(text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> openHistory(WidgetTester tester) =>
      tap(tester, find.byTooltip('Historique des modifications'));

  /// The line of the panel that shows the step named [label].
  Finder step(String label) =>
      find.ancestor(of: inPanel(label), matching: find.byType(Row)).first;

  Finder detailOf(String label, String detail) =>
      find.descendant(of: step(label), matching: find.text(detail));

  Finder revertButtonOf(String label) => find.descendant(
    of: step(label),
    matching: find.byTooltip('Annuler seulement cette modification'),
  );

  double topOf(WidgetTester tester, String label) =>
      tester.getTopLeft(inPanel(label)).dy;

  TextStyle labelStyle(WidgetTester tester, String label) =>
      tester.widget<Text>(inPanel(label)).style!;

  Future<List<String?>> taskNames() async => [
    for (var index = 0; index < 3; index++)
      switch (await book.cell(index, 'Tâche')) {
        TextValue(:final text) => text,
        _ => null,
      },
  ];

  testWidgets('sans modification, le panneau le dit', (tester) async {
    await openTasks(tester);
    await openHistory(tester);

    expect(inPanel('HISTORIQUE'), findsOneWidget);
    expect(inPanel('Aucune modification pour l\'instant.'), findsOneWidget);
    expect(inPanel(historyStart), findsNothing);
  });

  testWidgets('les étapes s\'affichent de la plus récente à la plus '
      'ancienne, la dernière mise en avant', (tester) async {
    await openTasks(tester);
    await type(tester, 'A1', 'Refonte');
    await type(tester, 'A2', 'Export');
    await openHistory(tester);

    expect(topOf(tester, secondInput), lessThan(topOf(tester, firstInput)));
    expect(topOf(tester, firstInput), lessThan(topOf(tester, historyStart)));
    expect(detailOf(secondInput, '10:00'), findsOneWidget);
    expect(detailOf(historyStart, 'Avant ces modifications'), findsOneWidget);
    expect(labelStyle(tester, secondInput).fontWeight, FontWeight.w600);
    expect(labelStyle(tester, firstInput).fontWeight, FontWeight.w400);
  });

  testWidgets('un clic ramène le classeur juste après l\'étape choisie, '
      'en avant comme en arrière', (tester) async {
    await openTasks(tester);
    await type(tester, 'A1', 'Refonte');
    await type(tester, 'A2', 'Export');
    await type(tester, 'A3', 'Recette');
    await openHistory(tester);

    await tap(tester, inPanel(firstInput));
    expect(await taskNames(), ['Refonte', 'Import CSV', 'Atelier client']);
    expect(detailOf(secondInput, '10:00 · à rétablir'), findsOneWidget);
    expect(detailOf(thirdInput, '10:00 · à rétablir'), findsOneWidget);
    expect(detailOf(firstInput, '10:00'), findsOneWidget);
    expect(labelStyle(tester, firstInput).fontWeight, FontWeight.w600);

    await tap(tester, inPanel(thirdInput));
    expect(await taskNames(), ['Refonte', 'Export', 'Recette']);
    expect(find.textContaining('à rétablir'), findsNothing);

    await tap(tester, inPanel(historyStart));
    expect(await taskNames(), ['Maquette', 'Import CSV', 'Atelier client']);
    expect(detailOf(firstInput, '10:00 · à rétablir'), findsOneWidget);
    expect(labelStyle(tester, historyStart).fontWeight, FontWeight.w600);
  });

  testWidgets('le bouton d\'une étape l\'annule seule, et cette annulation '
      'devient une étape que Ctrl+Z défait', (tester) async {
    await openTasks(tester);
    await type(tester, 'A1', 'Refonte');
    await type(tester, 'A2', 'Export');
    await openHistory(tester);

    await tap(tester, revertButtonOf(firstInput));
    expect(await taskNames(), ['Maquette', 'Export', 'Atelier client']);

    const revertOfFirstInput = 'Annulation : $firstInput';
    expect(
      topOf(tester, revertOfFirstInput),
      lessThan(topOf(tester, secondInput)),
    );
    expect(labelStyle(tester, revertOfFirstInput).fontWeight, FontWeight.w600);
    expect(detailOf(firstInput, '10:00 · annulée'), findsOneWidget);
    expect(
      labelStyle(tester, firstInput).decoration,
      TextDecoration.lineThrough,
    );
    expect(revertButtonOf(firstInput), findsNothing);
    expect(revertButtonOf(secondInput), findsOneWidget);
    expect(revertButtonOf(revertOfFirstInput), findsOneWidget);

    await closePanel(tester);
    await tester.tap(cell('B1'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(await taskNames(), ['Refonte', 'Export', 'Atelier client']);

    await openHistory(tester);
    expect(detailOf(revertOfFirstInput, '10:00 · à rétablir'), findsOneWidget);
    expect(detailOf(firstInput, '10:00'), findsOneWidget);
    expect(labelStyle(tester, firstInput).decoration, isNull);
    expect(revertButtonOf(firstInput), findsOneWidget);
  });
}
