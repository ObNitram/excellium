import 'package:excellium_app/app/excellium_app.dart';
import 'package:excellium_app/shared/controls.dart';
import 'package:excellium_app/shared/name_field.dart';
import 'package:excellium_app/shared/pixel_lines.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:excellium_core/memory.dart';
import 'package:excellium_formula/excellium_formula.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart'
    show barField, cellField, editReference, fixedClock, workbookFakes;

/// The interface is tested on the in-memory store: no screen depends on SQLite.
void main() {
  late InMemoryStore store;
  late Sheet sheet;
  late List<ColumnDef> columns;
  late List<SheetRow> rows;

  Future<void> reload() async {
    columns = await store.columns.getColumns(sheet.id);
    rows = await store.rows.getRows(sheet.id);
  }

  setUp(() async {
    store = InMemoryStore();
    sheet = await WorkbookService(store)
        .createSheet(name: 'Tâches', columnCount: 3, rowCount: 4);
    await reload();
  });

  tearDown(() => store.close());

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storeProvider.overrideWithValue(store),
          formulaEngineProvider.overrideWithValue(ExcelliumFormulaEngine()),
          fixedClock,
          ...workbookFakes(),
        ],
        child: const ExcelliumApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The accessibility label of a cell starts with "Cellule B2", followed by
  /// its content when it is not empty.
  Finder cell(String reference) =>
      find.bySemanticsLabel(RegExp('^Cellule $reference(\\n|\$)'));

  testWidgets('affiche les onglets, les en-têtes et les numéros de ligne', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.text('Tâches'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(find.text('C'), findsOneWidget);
    // The calc pane also numbers its lines: the numbers of the table are
    // targeted.
    expect(
      find.byTooltip('Clic droit : options de la ligne 1'),
      findsOneWidget,
    );
    expect(
      find.byTooltip('Clic droit : options de la ligne 4'),
      findsOneWidget,
    );
    expect(
      find.text('Sélectionnez une cellule pour la modifier.'),
      findsOneWidget,
    );
  });

  testWidgets('saisir un texte dans la barre d\'édition remplit la cellule', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(cell('B2'));
    await tester.pumpAndSettle();
    expect(editReference('B:2'), findsOneWidget);

    await tester.enterText(barField(), 'Import CSV');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await reload();
    expect(rows[1][columns[1].id], const TextValue('Import CSV'));
    expect(find.text('Import CSV'), findsWidgets);
  });

  testWidgets('Entrée valide puis passe à la ligne suivante, champ prêt', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(cell('A1'));
    await tester.pumpAndSettle();
    await tester.enterText(cellField('A1'), 'un');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    // The selection moved down to A2, whose cell took the input.
    expect(editReference('A:2'), findsOneWidget);
    expect(cellField('A1'), findsNothing);
    final field = tester.widget<TextField>(cellField('A2'));
    expect(field.focusNode?.hasFocus, isTrue);
    expect(field.controller?.text, '');

    await tester.enterText(cellField('A2'), 'deux');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await reload();
    expect(rows[0][columns[0].id], const TextValue('un'));
    expect(rows[1][columns[0].id], const TextValue('deux'));
  });

  testWidgets('sur la dernière ligne, Entrée valide sans changer de cellule', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(cell('A4'));
    await tester.pumpAndSettle();
    await tester.enterText(cellField('A4'), 'fin');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(editReference('A:4'), findsOneWidget);
    await reload();
    expect(rows[3][columns[0].id], const TextValue('fin'));
  });

  testWidgets('une saisie invalide affiche une erreur et ne change rien', (
    tester,
  ) async {
    await WorkbookService(store)
        .changeColumnType(columns[0], ColumnType.number);
    await pumpApp(tester);

    await tester.tap(cell('A1'));
    await tester.pumpAndSettle();
    await tester.enterText(cellField('A1'), 'douze');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('Saisissez un nombre, par exemple 12,5.'), findsOneWidget);
    // The cell to correct has a red frame, and keeps what was typed.
    final frame = tester.widget<Lined>(
      find.descendant(of: cell('A1'), matching: find.byType(Lined)).first,
    );
    expect(frame.edges, contains(refusedFrame));
    expect(tester.widget<TextField>(cellField('A1')).controller?.text, 'douze');
    // The selection stays on the cell to correct.
    expect(editReference('A:1'), findsOneWidget);
    await reload();
    expect(rows[0].isEmpty, isTrue);
  });

  testWidgets('un nombre est affiché avec ses séparateurs', (tester) async {
    await WorkbookService(store)
        .changeColumnType(columns[0], ColumnType.number);
    await reload();
    await store.rows.setCell(
      rows[0].id,
      columns[0].id,
      const NumberValue(1234.5),
    );
    await pumpApp(tester);

    expect(find.text('1 234,5'), findsOneWidget);
  });

  testWidgets('changer le type depuis le menu de la colonne', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Options de la colonne A'));
    await tester.pumpAndSettle();
    // The choice of the type is a folded section of the menu.
    expect(find.text('Booléen'), findsNothing);
    await tester.tap(find.text('Type : Texte'));
    await tester.pumpAndSettle();
    // The list of types is long: it is scrolled within the panel.
    await tester.ensureVisible(find.text('Booléen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Booléen'));
    await tester.pumpAndSettle();

    await reload();
    expect(columns[0].type, ColumnType.boolean);
    expect(find.byType(AppCheckbox), findsNWidgets(rows.length));
  });

  testWidgets('cocher une case enregistre un booléen', (tester) async {
    await WorkbookService(store)
        .changeColumnType(columns[0], ColumnType.boolean);
    await pumpApp(tester);

    await tester.tap(find.byType(AppCheckbox).first);
    await tester.pumpAndSettle();

    await reload();
    expect(rows[0][columns[0].id], const BoolValue(true));
  });

  testWidgets('renommer une colonne par double-clic sur son en-tête', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('B'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    // In the header itself, without a dialog.
    expect(find.byType(AlertDialog), findsNothing);

    await tester.enterText(find.byType(NameField), 'Budget');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await reload();
    expect(columns[1].name, 'Budget');
    // The name appears in the header, and in the bars since the first click
    // selected the column.
    expect(find.text('Budget'), findsWidgets);
  });

  testWidgets('deux clics espacés sur un en-tête ne la renomment pas', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.text('B'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();

    expect(find.byType(NameField), findsNothing);
  });

  testWidgets('ajouter une feuille l\'ouvre dans un nouvel onglet', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Ajouter une feuille'));
    await tester.pumpAndSettle();

    final sheets = await store.sheets.getSheets();
    expect(sheets.map((s) => s.name), ['Tâches', 'Feuille 2']);
    expect(find.text('Feuille 2'), findsOneWidget);
    // The new sheet has its default columns, hence a column F.
    expect(find.text('F'), findsOneWidget);
  });

  testWidgets('ajouter une colonne et une ligne', (tester) async {
    await pumpApp(tester);

    await tester.tap(find.byTooltip('Ajouter une colonne'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ajouter une ligne'));
    await tester.pumpAndSettle();

    await reload();
    expect(columns, hasLength(4));
    expect(rows, hasLength(5));
    expect(find.text('D'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('un classeur vide reçoit une première feuille', (tester) async {
    await store.close();
    store = InMemoryStore();
    await pumpApp(tester);

    expect(find.text('Feuille 1'), findsOneWidget);
    expect(await store.sheets.getSheets(), hasLength(1));
  });
}
