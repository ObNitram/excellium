import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/assistant/api_key_store.dart';
import 'package:excellium_app/features/assistant/assistant_panel.dart';
import 'package:excellium_app/features/editing/edit_bar.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/schema/schema_diagram.dart';
import 'package:excellium_app/features/schema/schema_links.dart';
import 'package:excellium_app/features/schema/schema_providers.dart';
import 'package:excellium_app/features/styling/style_bar.dart';
import 'package:excellium_app/features/views/view_bar.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/features/workbook/sheet_tabs.dart';
import 'package:excellium_app/features/workbook/workbook_providers.dart';
import 'package:excellium_app/shared/popover.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'assistant_support.dart';
import 'support.dart';

void main() {
  late Workbook book;

  setUp(() async => book = await Workbook.create());
  tearDown(() => book.store.close());

  const openTooltip = 'Afficher le schéma du classeur';

  /// With the diagram of the sample workbook on screen: "Tâches", whose
  /// Responsable column is linked to "Équipe".
  Future<ProviderContainer> open(
    WidgetTester tester, {
    Size size = const Size(1600, 1000),
  }) async {
    final container = await pumpApp(tester, book.store, size: size);
    await tester.tap(find.byTooltip(openTooltip));
    await tester.pumpAndSettle();
    return container;
  }

  /// The box of a table. Its accessibility label starts with its name.
  Finder table(String name) => find.bySemanticsLabel(RegExp('^Table $name'));

  Finder inTable(String name, String text) =>
      find.descendant(of: table(name), matching: find.text(text));

  Rect frameOf(WidgetTester tester, String name) => tester.getRect(table(name));

  /// Where a table is grabbed to move it: its name.
  Offset handleOf(WidgetTester tester, String name) =>
      frameOf(tester, name).topCenter.translate(0, 17);

  /// The field that replaces a name while it is typed.
  Finder nameField() => find.descendant(
    of: find.byType(SchemaDiagram),
    matching: find.byType(TextField),
  );

  String zoomShown(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.byType(SchemaDiagram),
          matching: find.textContaining(RegExp(r'^\d+ %$')),
        ),
      )
      .data!;

  Future<void> doubleClick(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> typeName(WidgetTester tester, String name) async {
    await tester.enterText(nameField(), name);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  Future<void> pressWithControl(
    WidgetTester tester,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
  }

  Future<void> chooseInMenu(
    WidgetTester tester,
    String menu,
    String entry,
  ) async {
    await tester.tap(find.text(menu));
    await tester.pumpAndSettle();
    await tester.tap(inPanel(entry));
    await tester.pumpAndSettle();
  }

  Finder inDialog(String text) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

  Finder links() => find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is SchemaLinksPainter,
  );

  group('affichage', () {
    testWidgets('le bouton de la barre de titre remplace les feuilles et '
        'leurs barres par le schéma, puis y ramène', (tester) async {
      await pumpApp(tester, book.store);
      expect(find.byType(SchemaDiagram), findsNothing);

      await tester.tap(find.byTooltip(openTooltip));
      await tester.pumpAndSettle();
      expect(find.byType(SchemaDiagram), findsOneWidget);
      expect(find.byType(StyleBar), findsNothing);
      expect(find.byType(EditBar), findsNothing);
      expect(find.byType(ViewBar), findsNothing);
      expect(cell('A1'), findsNothing);

      // The same button, whose tooltip now says where it leads.
      await tester.tap(find.byTooltip('Revenir aux feuilles'));
      await tester.pumpAndSettle();
      expect(find.byType(SchemaDiagram), findsNothing);
      expect(find.byType(EditBar), findsOneWidget);
      expect(cell('A1'), findsOneWidget);
    });

    testWidgets('le menu Affichage l\'ouvre et le coche, à la place de '
        'l\'affichage de la feuille', (tester) async {
      await pumpApp(tester, book.store);

      await chooseInMenu(tester, 'Affichage', 'Schéma du classeur');
      expect(find.byType(SchemaDiagram), findsOneWidget);

      await tester.tap(find.text('Affichage'));
      await tester.pumpAndSettle();
      bool isChecked(String entry) => tester
          .widget<PanelItem>(find.widgetWithText(PanelItem, entry))
          .selected;
      expect(isChecked('Schéma du classeur'), isTrue);
      expect(isChecked('Grille'), isFalse);

      await tester.tap(inPanel('Schéma du classeur'));
      await tester.pumpAndSettle();
      expect(find.byType(SchemaDiagram), findsNothing);
    });

    testWidgets('le bouton de la barre du schéma ramène aux feuilles', (
      tester,
    ) async {
      await open(tester);

      await tester.tap(find.text('Revenir aux feuilles'));
      await tester.pumpAndSettle();

      expect(find.byType(SchemaDiagram), findsNothing);
    });

    testWidgets('aucun onglet n\'est actif pendant le schéma ; en choisir un '
        'ramène à sa feuille', (tester) async {
      final container = await open(tester);
      // The name of the active tab is written in the accent color.
      Color? colorOfTab(String name) => tester
          .widget<Text>(
            find.descendant(
              of: find.byType(SheetTabs),
              matching: find.text(name),
            ),
          )
          .style
          ?.color;
      expect(colorOfTab('Équipe'), isNot(AppColors.accent));
      expect(colorOfTab('Tâches'), isNot(AppColors.accent));

      await tester.tap(find.text('Tâches').last);
      await tester.pumpAndSettle();

      expect(find.byType(SchemaDiagram), findsNothing);
      expect(container.read(activeSheetProvider)!.name, 'Tâches');
      expect(colorOfTab('Tâches'), AppColors.accent);
      expect(colorOfTab('Équipe'), isNot(AppColors.accent));
    });

    testWidgets('l\'onglet déjà actif y ramène aussi', (tester) async {
      await open(tester);

      await tester.tap(find.text('Équipe').last);
      await tester.pumpAndSettle();

      expect(find.byType(SchemaDiagram), findsNothing);
      expect(cell('A1'), findsOneWidget);
    });

    testWidgets('choisir un affichage de feuille dans le menu ramène à la '
        'feuille, dans cet affichage', (tester) async {
      final container = await open(tester);

      await chooseInMenu(tester, 'Affichage', 'Kanban');

      expect(find.byType(SchemaDiagram), findsNothing);
      expect(
        container.read(viewSpecProvider(book.team.id)).layout.kind,
        LayoutKind.kanban,
      );
    });

    testWidgets('ouvrir le schéma désélectionne ce qui l\'était dans la '
        'feuille', (tester) async {
      final container = await pumpApp(tester, book.store);
      await tester.tap(cell('A1'));
      await tester.pumpAndSettle();
      expect(container.read(selectionProvider), isNotNull);

      await tester.tap(find.byTooltip(openTooltip));
      await tester.pumpAndSettle();

      expect(container.read(selectionProvider), isNull);
    });

    testWidgets('dans une fenêtre étroite, rien ne déborde et le bouton ne '
        'garde que son pictogramme', (tester) async {
      await open(tester, size: const Size(700, 900));

      expect(tester.takeException(), isNull);
      expect(find.byType(SchemaDiagram), findsOneWidget);
      expect(find.text('Schéma'), findsNothing);
    });

    testWidgets('le schéma et l\'assistant tiennent côte à côte', (
      tester,
    ) async {
      await pumpApp(
        tester,
        book.store,
        assistantEngine: ScriptedAssistantEngine(),
        apiKeyStore: InMemoryApiKeyStore('sk-ant-api03-clef'),
      );
      await tester.tap(find.byTooltip(openTooltip));
      await tester.pumpAndSettle();
      await openAssistant(tester);

      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byType(SchemaDiagram)).right,
        tester.getRect(find.byType(AssistantPanel)).left,
      );
    });
  });

  group('tables ajoutées, renommées et supprimées depuis les onglets', () {
    /// Where the diagram is drawn, below its bar.
    Rect diagramWindow(WidgetTester tester) =>
        tester.getRect(find.byType(InteractiveViewer));

    bool isWhollyIn(Rect window, Rect frame) =>
        window.contains(frame.topLeft) && window.contains(frame.bottomRight);

    Future<List<String>> sheetNames() async => [
      for (final sheet in await book.store.sheets.getSheets()) sheet.name,
    ];

    Finder tabNameField() => find.descendant(
      of: find.byType(SheetTabs),
      matching: find.byType(TextField),
    );

    Future<void> chooseInTabMenu(
      WidgetTester tester,
      String sheetName,
      String entry,
    ) async {
      await tester.tap(find.byTooltip('Options de la feuille $sheetName'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel(entry));
      await tester.pumpAndSettle();
    }

    testWidgets('ajouter une feuille, par le bouton des onglets ou par les '
        'menus, garde le schéma et y montre la nouvelle table', (tester) async {
      final container = await open(tester);

      await tester.tap(find.byTooltip('Ajouter une feuille'));
      await tester.pumpAndSettle();
      expect(find.byType(SchemaDiagram), findsOneWidget);
      expect(table('Feuille 3'), findsOneWidget);

      await chooseInMenu(tester, 'Fichier', 'Nouvelle feuille');
      expect(find.byType(SchemaDiagram), findsOneWidget);
      expect(table('Feuille 4'), findsOneWidget);

      await chooseInMenu(tester, 'Insertion', 'Feuille');
      expect(find.byType(SchemaDiagram), findsOneWidget);
      expect(table('Feuille 5'), findsOneWidget);

      // The last sheet added is the one found when leaving the diagram.
      expect(container.read(activeSheetProvider)!.name, 'Feuille 5');
      await tester.tap(find.text('Revenir aux feuilles'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Options de la feuille Feuille 5'), findsOneWidget);
    });

    testWidgets('les tables déjà là restent à l\'écran pendant que la '
        'nouvelle arrive', (tester) async {
      await open(tester);

      await tester.tap(find.byTooltip('Ajouter une feuille'));
      for (
        var image = 1;
        image <= 20 && table('Feuille 3').evaluate().isEmpty;
        image++
      ) {
        await tester.pump();
        expect(table('Tâches'), findsOneWidget, reason: 'image $image');
        expect(table('Équipe'), findsOneWidget, reason: 'image $image');
      }
      expect(table('Feuille 3'), findsOneWidget);
    });

    testWidgets('une table ajoutée hors de la fenêtre y est amenée, sans '
        'changer le zoom', (tester) async {
      await open(tester);
      for (var step = 0; step < 4; step++) {
        await chooseInMenu(tester, 'Affichage', 'Zoom avant');
      }
      final zoom = zoomShown(tester);

      await tester.tap(find.byTooltip('Ajouter une feuille'));
      await tester.pumpAndSettle();

      expect(
        isWhollyIn(diagramWindow(tester), frameOf(tester, 'Feuille 3')),
        isTrue,
        reason: '${frameOf(tester, 'Feuille 3')} dans ${diagramWindow(tester)}',
      );
      expect(zoomShown(tester), zoom);
    });

    testWidgets('une table ajoutée dans la fenêtre laisse le schéma où il '
        'est', (tester) async {
      await open(tester);
      // Moving a table makes every table keep its place.
      await tester.dragFrom(
        handleOf(tester, 'Équipe'),
        const Offset(0, 40),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final tasks = frameOf(tester, 'Tâches');
      final team = frameOf(tester, 'Équipe');

      await tester.tap(find.byTooltip('Ajouter une feuille'));
      await tester.pumpAndSettle();

      expect(
        isWhollyIn(diagramWindow(tester), frameOf(tester, 'Feuille 3')),
        isTrue,
      );
      expect(frameOf(tester, 'Tâches'), tasks);
      expect(frameOf(tester, 'Équipe'), team);
    });

    testWidgets('chaque onglet y offre son menu', (tester) async {
      await open(tester);

      expect(find.byTooltip('Options de la feuille Équipe'), findsOneWidget);
      expect(find.byTooltip('Options de la feuille Tâches'), findsOneWidget);
    });

    testWidgets('un clic droit sur un onglet y ouvre aussi son menu, sans '
        'quitter le schéma', (tester) async {
      await open(tester);

      await tester.tap(
        find.descendant(
          of: find.byType(SheetTabs),
          matching: find.text('Tâches'),
        ),
        buttons: kSecondaryButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(inPanel('Renommer'), findsOneWidget);
      expect(inPanel('Supprimer la feuille'), findsOneWidget);
      expect(find.byType(SchemaDiagram), findsOneWidget);
    });

    testWidgets('renommer depuis le menu d\'un onglet se fait dans '
        'l\'onglet, sans quitter le schéma', (tester) async {
      await open(tester);

      await chooseInTabMenu(tester, 'Tâches', 'Renommer');
      expect(tabNameField(), findsOneWidget);
      await tester.enterText(tabNameField(), 'Projets');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await sheetNames(), ['Équipe', 'Projets']);
      expect(find.byType(SchemaDiagram), findsOneWidget);
      expect(table('Projets'), findsOneWidget);
      expect(table('Tâches'), findsNothing);
    });

    testWidgets('supprimer depuis le menu d\'un onglet demande confirmation, '
        'puis retire la table du schéma', (tester) async {
      await open(tester);

      await chooseInTabMenu(tester, 'Équipe', 'Supprimer la feuille');
      expect(inDialog('Supprimer la feuille « Équipe » ?'), findsOneWidget);
      expect(await sheetNames(), ['Équipe', 'Tâches']);

      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();

      expect(await sheetNames(), ['Tâches']);
      expect(find.byType(SchemaDiagram), findsOneWidget);
      expect(table('Équipe'), findsNothing);
      expect(table('Tâches'), findsOneWidget);
    });

    testWidgets('une table supprimée revient dans la fenêtre avec Ctrl+Z', (
      tester,
    ) async {
      await open(tester);
      await chooseInTabMenu(tester, 'Équipe', 'Supprimer la feuille');
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();

      await pressWithControl(tester, LogicalKeyboardKey.keyZ);

      expect(await sheetNames(), ['Équipe', 'Tâches']);
      expect(
        isWhollyIn(diagramWindow(tester), frameOf(tester, 'Équipe')),
        isTrue,
      );
    });

    testWidgets('la dernière table ne se supprime pas', (tester) async {
      await book.service.deleteSheet(book.team.id);
      await open(tester);

      await tester.tap(find.byTooltip('Options de la feuille Tâches'));
      await tester.pumpAndSettle();

      expect(
        inPanel('Un classeur garde toujours au moins une feuille.'),
        findsOneWidget,
      );
      await tester.tap(inPanel('Supprimer la feuille'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(await sheetNames(), ['Tâches']);
    });
  });

  group('contenu', () {
    testWidgets('la barre compte les feuilles et les liens, et dit comment '
        'modifier', (tester) async {
      await open(tester);

      expect(find.text('Schéma du classeur'), findsOneWidget);
      expect(find.textContaining('2 feuilles · 1 lien —'), findsOneWidget);
      expect(
        find.textContaining('double-clic sur un nom pour le renommer'),
        findsOneWidget,
      );
    });

    testWidgets('les nombres s\'accordent', (tester) async {
      final created = await book.service.createSheet(
        name: 'Clients',
        columnCount: 1,
        rowCount: 1,
      );
      final column = (await book.store.columns.getColumns(created.id)).single;
      await book.service.changeColumnType(column, ColumnType.reference);
      await book.service.configureReference(
        column,
        ReferenceConfig(targetSheetId: book.team.id),
      );

      await open(tester);

      expect(find.textContaining('3 feuilles · 2 liens —'), findsOneWidget);
    });

    testWidgets('une table par feuille, avec ses colonnes et leur type', (
      tester,
    ) async {
      await open(tester);

      expect(table('Équipe'), findsOneWidget);
      expect(table('Tâches'), findsOneWidget);
      // A column called like its type shows the word twice.
      const nameThatIsAlsoAType = 'Durée';
      for (final name in Workbook.titles) {
        expect(
          inTable('Tâches', name),
          name == nameThatIsAlsoAType ? findsNWidgets(2) : findsOneWidget,
        );
      }
      for (final type in [
        'Texte',
        'Nombre',
        'Catégorie unique',
        'Catégorie multiple',
        'Booléen',
        'Date',
        'Pourcentage',
      ]) {
        expect(inTable('Tâches', type), findsOneWidget);
      }
      expect(inTable('Équipe', 'Nom'), findsOneWidget);
      expect(inTable('Équipe', 'Texte'), findsNWidgets(2));
    });

    testWidgets('une table est assez large pour que rien n\'y soit '
        'coupé', (tester) async {
      await open(tester);

      final texts = find.descendant(
        of: find.byType(SchemaDiagram),
        matching: find.byType(RichText),
      );
      for (final text in tester.renderObjectList<RenderParagraph>(texts)) {
        expect(
          text.didExceedMaxLines,
          isFalse,
          reason: text.text.toPlainText(),
        );
      }
    });

    testWidgets('dans une table à sa largeur maximale, un nom trop long est '
        'coupé sans déborder', (tester) async {
      await book.service.renameColumn(
        await book.column('Budget'),
        'Budget prévisionnel révisé après le comité de pilotage de décembre',
      );

      await open(tester);

      expect(tester.takeException(), isNull);
      expect(frameOf(tester, 'Tâches').width, SchemaTableMetrics.widestWidth);
      // Its type stays whole next to it.
      expect(
        tester
            .renderObject<RenderParagraph>(
              find.descendant(
                of: inTable('Tâches', 'Nombre'),
                matching: find.byType(RichText),
              ),
            )
            .didExceedMaxLines,
        isFalse,
      );
    });

    testWidgets('une colonne Référence a pour type la table liée et sa '
        'multiplicité', (tester) async {
      await open(tester);
      expect(inTable('Tâches', 'Équipe [0..1]'), findsOneWidget);

      await book.service.configureReference(
        await book.column('Responsable'),
        ReferenceConfig(
          targetSheetId: book.team.id,
          cardinality: Cardinality.many,
        ),
      );
      await tester.pumpAndSettle();
      expect(inTable('Tâches', 'Équipe [*]'), findsOneWidget);
    });

    testWidgets('une colonne Référence sans feuille liée le dit, et n\'a pas '
        'de lien', (tester) async {
      await book.service.configureReference(
        await book.column('Responsable'),
        const ReferenceConfig(),
      );

      await open(tester);

      expect(inTable('Tâches', 'Référence (non liée)'), findsOneWidget);
      expect(find.textContaining('2 feuilles · 0 lien —'), findsOneWidget);
      expect(links(), paintsNothing);
    });

    testWidgets('une colonne sans nom porte sa lettre', (tester) async {
      await book.service.addColumn(book.team.id);

      await open(tester);

      expect(inTable('Équipe', 'C'), findsOneWidget);
    });

    testWidgets('chaque lien est tracé, avec sa flèche', (tester) async {
      await open(tester);

      expect(
        links(),
        paints
          ..path()
          ..path(),
      );
    });

    testWidgets('le schéma suit le classeur pendant qu\'il est affiché', (
      tester,
    ) async {
      await open(tester);

      await book.service.renameColumn(await book.column('Budget'), 'Coût');
      await book.service.createSheet(name: 'Clients', columnCount: 2);
      await tester.pumpAndSettle();

      expect(inTable('Tâches', 'Coût'), findsOneWidget);
      expect(inTable('Tâches', 'Budget'), findsNothing);
      expect(table('Clients'), findsOneWidget);
      expect(find.textContaining('3 feuilles · 1 lien —'), findsOneWidget);
    });

    testWidgets('ce que l\'assistant change apparaît dans le schéma', (
      tester,
    ) async {
      final engine = ScriptedAssistantEngine();
      engine.reply = (turn) async* {
        yield* turn.call('add_column', {
          'sheet_id': book.team.id.value,
          'name': 'Tâche principale',
          'type': 'reference',
        });
        yield* turn.call('set_column_reference', {
          'column_id': turn.lastOutput['column_id'],
          'linked_sheet_id': book.tasks.id.value,
        });
      };
      await pumpApp(
        tester,
        book.store,
        assistantEngine: engine,
        apiKeyStore: InMemoryApiKeyStore('sk-ant-api03-clef'),
      );
      await tester.tap(find.byTooltip(openTooltip));
      await tester.pumpAndSettle();
      await openAssistant(tester);

      await askAndWait(tester, 'Lie l\'équipe à ses tâches');

      expect(inTable('Équipe', 'Tâches [0..1]'), findsOneWidget);
      expect(find.textContaining('2 feuilles · 2 liens —'), findsOneWidget);
    });
  });

  group('disposition', () {
    testWidgets('au départ, une table est à gauche de celle qu\'elle '
        'référence, et le tout est centré', (tester) async {
      await open(tester);

      final tasks = frameOf(tester, 'Tâches');
      final team = frameOf(tester, 'Équipe');
      expect(tasks.right, lessThan(team.left));
      final diagram = tester.getRect(find.byType(SchemaDiagram));
      final middle = tasks.expandToInclude(team).center;
      expect(middle.dx, moreOrLessEquals(diagram.center.dx, epsilon: 1));
    });

    testWidgets('une table suit le pointeur qui la fait glisser ; les autres '
        'et le schéma ne bougent pas', (tester) async {
      final container = await open(tester);
      final team = frameOf(tester, 'Équipe');
      final tasks = frameOf(tester, 'Tâches');
      expect(container.read(schemaTablePositionsProvider), isEmpty);

      await tester.dragFrom(
        handleOf(tester, 'Équipe'),
        const Offset(-120, 200),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(frameOf(tester, 'Équipe'), team.shift(const Offset(-120, 200)));
      expect(frameOf(tester, 'Tâches'), tasks);
      // Every table keeps its place from then on, not only the moved one.
      expect(container.read(schemaTablePositionsProvider), hasLength(2));
    });

    testWidgets('des mouvements plus rapides que l\'affichage ne font pas '
        'perdre de chemin à la table', (tester) async {
      await open(tester);
      final team = frameOf(tester, 'Équipe');

      final gesture = await tester.startGesture(
        handleOf(tester, 'Équipe'),
        kind: PointerDeviceKind.mouse,
      );
      // No frame is drawn between these moves.
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(30, 10));
      await gesture.moveBy(const Offset(-10, 40));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(frameOf(tester, 'Équipe'), team.shift(const Offset(50, 50)));
    });

    testWidgets('on peut aussi saisir une table par une de ses colonnes', (
      tester,
    ) async {
      await open(tester);
      final tasks = frameOf(tester, 'Tâches');

      await tester.dragFrom(
        tester.getCenter(inTable('Tâches', 'Statut')),
        const Offset(0, -80),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(frameOf(tester, 'Tâches'), tasks.shift(const Offset(0, -80)));
    });

    testWidgets('faire glisser le fond déplace tout le schéma, sans rien '
        'figer', (tester) async {
      final container = await open(tester);
      final team = frameOf(tester, 'Équipe');
      final tasks = frameOf(tester, 'Tâches');

      await tester.dragFrom(
        const Offset(200, 800),
        const Offset(80, -60),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(frameOf(tester, 'Équipe'), team.shift(const Offset(80, -60)));
      expect(frameOf(tester, 'Tâches'), tasks.shift(const Offset(80, -60)));
      expect(container.read(schemaTablePositionsProvider), isEmpty);
    });

    testWidgets('une table suit aussi le pointeur quand le schéma est '
        'zoomé', (tester) async {
      await open(tester);
      await tester.tap(find.byTooltip('Réduire le schéma'));
      await tester.tap(find.byTooltip('Réduire le schéma'));
      await tester.pumpAndSettle();
      expect(zoomShown(tester), '64 %');
      final team = frameOf(tester, 'Équipe');

      await tester.dragFrom(
        handleOf(tester, 'Équipe'),
        const Offset(100, 50),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      final moved = frameOf(tester, 'Équipe');
      expect(moved.left, moreOrLessEquals(team.left + 100, epsilon: 0.01));
      expect(moved.top, moreOrLessEquals(team.top + 50, epsilon: 0.01));
    });

    testWidgets('« Disposition automatique » n\'apparaît qu\'après un '
        'déplacement, et remet les tables à leur place', (tester) async {
      final container = await open(tester);
      final team = frameOf(tester, 'Équipe');
      final tasks = frameOf(tester, 'Tâches');
      expect(find.text('Disposition automatique'), findsNothing);

      await tester.dragFrom(
        handleOf(tester, 'Équipe'),
        const Offset(-300, 250),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('Disposition automatique'), findsOneWidget);

      await tester.tap(find.text('Disposition automatique'));
      await tester.pumpAndSettle();

      expect(container.read(schemaTablePositionsProvider), isEmpty);
      expect(find.text('Disposition automatique'), findsNothing);
      expect(frameOf(tester, 'Équipe'), team);
      expect(frameOf(tester, 'Tâches'), tasks);
    });

    testWidgets('une feuille ajoutée après un déplacement se range à droite '
        'des autres, sans les bouger', (tester) async {
      final container = await open(tester);
      await tester.dragFrom(
        handleOf(tester, 'Équipe'),
        const Offset(0, 150),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final team = frameOf(tester, 'Équipe');
      final tasks = frameOf(tester, 'Tâches');

      await book.service.createSheet(name: 'Clients', columnCount: 2);
      await tester.pumpAndSettle();

      final clients = frameOf(tester, 'Clients');
      expect(clients.left, greaterThan(team.right));
      expect(clients.left, greaterThan(tasks.right));
      expect(frameOf(tester, 'Équipe'), team);
      expect(frameOf(tester, 'Tâches'), tasks);
      // It keeps that place in turn.
      expect(container.read(schemaTablePositionsProvider), hasLength(3));
      await tester.dragFrom(
        handleOf(tester, 'Tâches'),
        const Offset(-50, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(frameOf(tester, 'Clients'), clients);
    });

    testWidgets('une feuille supprimée quitte le schéma sans déranger les '
        'autres', (tester) async {
      await open(tester);
      await tester.dragFrom(
        handleOf(tester, 'Tâches'),
        const Offset(0, 100),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final tasks = frameOf(tester, 'Tâches');

      await book.service.deleteSheet(book.team.id);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(table('Équipe'), findsNothing);
      // It only widens: its Responsable column is no longer linked, which
      // takes more room to say.
      expect(frameOf(tester, 'Tâches').topLeft, tasks.topLeft);
      expect(inTable('Tâches', 'Référence (non liée)'), findsOneWidget);
      expect(find.textContaining('1 feuille · 0 lien —'), findsOneWidget);
    });

    testWidgets('la disposition choisie est retrouvée en revenant au '
        'schéma', (tester) async {
      final container = await open(tester);
      await tester.dragFrom(
        handleOf(tester, 'Équipe'),
        const Offset(-200, 180),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final kept = container.read(schemaTablePositionsProvider);
      final gap =
          frameOf(tester, 'Équipe').topLeft - frameOf(tester, 'Tâches').topLeft;

      await tester.tap(find.text('Revenir aux feuilles'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(openTooltip));
      await tester.pumpAndSettle();

      expect(container.read(schemaTablePositionsProvider), kept);
      expect(
        frameOf(tester, 'Équipe').topLeft - frameOf(tester, 'Tâches').topLeft,
        gap,
      );
    });
  });

  group('zoom', () {
    testWidgets('le schéma s\'ouvre entier, à sa taille réelle s\'il '
        'tient', (tester) async {
      await open(tester);

      expect(zoomShown(tester), '100 %');
      final diagram = tester.getRect(find.byType(SchemaDiagram));
      expect(diagram.contains(frameOf(tester, 'Tâches').topLeft), isTrue);
      expect(diagram.contains(frameOf(tester, 'Équipe').bottomRight), isTrue);
    });

    testWidgets('dans une petite fenêtre, il est réduit pour tenir', (
      tester,
    ) async {
      await open(tester, size: const Size(700, 420));

      expect(int.parse(zoomShown(tester).split(' ').first), lessThan(100));
      final diagram = tester.getRect(find.byType(SchemaDiagram));
      expect(diagram.contains(frameOf(tester, 'Tâches').topLeft), isTrue);
      expect(diagram.contains(frameOf(tester, 'Équipe').bottomRight), isTrue);
    });

    testWidgets('les boutons agrandissent et réduisent d\'un pas, autour du '
        'milieu de la fenêtre', (tester) async {
      await open(tester);
      final team = frameOf(tester, 'Équipe');

      await tester.tap(find.byTooltip('Agrandir le schéma'));
      await tester.pumpAndSettle();
      expect(zoomShown(tester), '125 %');
      expect(frameOf(tester, 'Équipe').width, team.width * 1.25);

      await tester.tap(find.byTooltip('Réduire le schéma'));
      await tester.pumpAndSettle();
      expect(zoomShown(tester), '100 %');
      expect(frameOf(tester, 'Équipe').left, moreOrLessEquals(team.left));

      await tester.tap(find.byTooltip('Réduire le schéma'));
      await tester.pumpAndSettle();
      expect(zoomShown(tester), '80 %');
      expect(
        frameOf(tester, 'Équipe').width,
        moreOrLessEquals(team.width * 0.8),
      );
    });

    testWidgets('le zoom s\'arrête à ses bornes', (tester) async {
      await open(tester);

      for (var press = 0; press < 12; press++) {
        await tester.tap(find.byTooltip('Agrandir le schéma'));
      }
      await tester.pumpAndSettle();
      expect(zoomShown(tester), '250 %');

      for (var press = 0; press < 30; press++) {
        await tester.tap(find.byTooltip('Réduire le schéma'));
      }
      await tester.pumpAndSettle();
      expect(zoomShown(tester), '20 %');
    });

    testWidgets('« Ajuster » ramène tout le schéma dans la fenêtre', (
      tester,
    ) async {
      await open(tester);
      final team = frameOf(tester, 'Équipe');
      await tester.tap(find.byTooltip('Agrandir le schéma'));
      await tester.dragFrom(
        const Offset(200, 800),
        const Offset(400, 300),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(frameOf(tester, 'Équipe'), isNot(team));

      await tester.tap(find.byTooltip('Ajuster le schéma à la fenêtre'));
      await tester.pumpAndSettle();

      expect(zoomShown(tester), '100 %');
      expect(frameOf(tester, 'Équipe').left, moreOrLessEquals(team.left));
      expect(frameOf(tester, 'Équipe').top, moreOrLessEquals(team.top));
    });

    testWidgets('« Ajuster » tient compte des tables déplacées', (
      tester,
    ) async {
      await open(tester);
      await tester.dragFrom(
        handleOf(tester, 'Équipe'),
        const Offset(500, 300),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Ajuster le schéma à la fenêtre'));
      await tester.pumpAndSettle();

      final diagram = tester.getRect(find.byType(SchemaDiagram));
      final all = frameOf(
        tester,
        'Équipe',
      ).expandToInclude(frameOf(tester, 'Tâches'));
      expect(diagram.expandToInclude(all), diagram);
      expect(all.center.dx, moreOrLessEquals(diagram.center.dx, epsilon: 1));
    });

    testWidgets('la molette zoome d\'un pas mesuré, dans les deux sens', (
      tester,
    ) async {
      await open(tester);
      final pointer = TestPointer(1, PointerDeviceKind.mouse)
        ..hover(const Offset(600, 500));

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pumpAndSettle();
      final zoomedIn = int.parse(zoomShown(tester).split(' ').first);
      expect(zoomedIn, inInclusiveRange(115, 130));

      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 200)));
      await tester.pumpAndSettle();
      expect(int.parse(zoomShown(tester).split(' ').first), lessThan(100));
    });

    testWidgets('Ctrl++, Ctrl+- et Ctrl+0 zooment le schéma, pas la feuille '
        'qu\'il cache', (tester) async {
      final container = await open(tester);

      await pressWithControl(tester, LogicalKeyboardKey.equal);
      expect(zoomShown(tester), '125 %');
      await pressWithControl(tester, LogicalKeyboardKey.minus);
      await pressWithControl(tester, LogicalKeyboardKey.minus);
      expect(zoomShown(tester), '80 %');
      await pressWithControl(tester, LogicalKeyboardKey.digit0);
      expect(zoomShown(tester), '100 %');

      expect(container.read(zoomProvider), 1);
    });

    testWidgets('les commandes de zoom du menu Affichage agissent sur le '
        'schéma', (tester) async {
      final container = await open(tester);

      await chooseInMenu(tester, 'Affichage', 'Zoom arrière');
      await chooseInMenu(tester, 'Affichage', 'Zoom arrière');
      expect(zoomShown(tester), '64 %');
      await chooseInMenu(tester, 'Affichage', 'Zoom avant');
      expect(zoomShown(tester), '80 %');
      await chooseInMenu(tester, 'Affichage', 'Taille réelle');
      expect(zoomShown(tester), '100 %');

      expect(container.read(zoomProvider), 1);
    });

    testWidgets('schéma fermé, les mêmes commandes zooment la feuille', (
      tester,
    ) async {
      final container = await pumpApp(tester, book.store);

      await pressWithControl(tester, LogicalKeyboardKey.equal);
      expect(container.read(zoomProvider), 1.25);
      await chooseInMenu(tester, 'Affichage', 'Zoom arrière');
      expect(container.read(zoomProvider), 1);
      await pressWithControl(tester, LogicalKeyboardKey.minus);
      await pressWithControl(tester, LogicalKeyboardKey.digit0);
      expect(container.read(zoomProvider), 1);
    });
  });

  group('modifications', () {
    testWidgets('un double-clic sur le nom d\'une table renomme la '
        'feuille', (tester) async {
      await open(tester);

      await doubleClick(tester, inTable('Tâches', 'Tâches'));
      expect(nameField(), findsOneWidget);
      expect(tester.widget<TextField>(nameField()).controller!.text, 'Tâches');
      await typeName(tester, 'Projets');

      expect(nameField(), findsNothing);
      expect((await book.store.sheets.getSheets()).last.name, 'Projets');
      expect(table('Projets'), findsOneWidget);
      // The tab follows.
      expect(find.text('Projets'), findsNWidgets(2));
    });

    testWidgets('Échap abandonne le nouveau nom', (tester) async {
      await open(tester);
      await doubleClick(tester, inTable('Tâches', 'Tâches'));

      await tester.enterText(nameField(), 'Projets');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(nameField(), findsNothing);
      expect((await book.store.sheets.getSheets()).last.name, 'Tâches');
    });

    testWidgets('un nom de feuille vide est refusé', (tester) async {
      await open(tester);
      await doubleClick(tester, inTable('Tâches', 'Tâches'));

      await typeName(tester, '  ');

      expect((await book.store.sheets.getSheets()).last.name, 'Tâches');
      expect(table('Tâches'), findsOneWidget);
    });

    testWidgets('cliquer ailleurs enregistre le nom en cours', (tester) async {
      await open(tester);
      await doubleClick(tester, inTable('Équipe', 'Équipe'));

      await tester.enterText(nameField(), 'Collègues');
      await tester.tapAt(const Offset(200, 800));
      await tester.pumpAndSettle();

      expect(nameField(), findsNothing);
      expect((await book.store.sheets.getSheets()).first.name, 'Collègues');
    });

    testWidgets('un double-clic sur le nom d\'une colonne la renomme', (
      tester,
    ) async {
      await open(tester);

      await doubleClick(tester, inTable('Tâches', 'Budget'));
      expect(tester.widget<TextField>(nameField()).controller!.text, 'Budget');
      await typeName(tester, 'Coût');

      expect((await book.columns())[1].name, 'Coût');
      expect(inTable('Tâches', 'Coût'), findsOneWidget);
      // Its type is back next to it.
      expect(inTable('Tâches', 'Nombre'), findsOneWidget);
    });

    testWidgets('un nom de colonne vide lui rend sa lettre', (tester) async {
      await open(tester);
      await doubleClick(tester, inTable('Tâches', 'Budget'));

      await typeName(tester, '');

      expect((await book.columns())[1].name, '');
      expect(inTable('Tâches', 'B'), findsOneWidget);
    });

    testWidgets('une colonne sans nom se nomme depuis un champ vide', (
      tester,
    ) async {
      await book.service.addColumn(book.team.id);
      await open(tester);

      await doubleClick(tester, inTable('Équipe', 'C'));
      expect(tester.widget<TextField>(nameField()).controller!.text, isEmpty);
      await typeName(tester, 'Ville');

      expect((await book.columns(book.team)).last.name, 'Ville');
    });

    testWidgets('un seul clic ne renomme pas, ni deux clics sur deux noms '
        'différents', (tester) async {
      await open(tester);

      await tester.tap(inTable('Tâches', 'Budget'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(nameField(), findsNothing);

      await tester.tap(inTable('Tâches', 'Budget'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(inTable('Tâches', 'Statut'));
      await tester.pumpAndSettle();
      expect(nameField(), findsNothing);
    });

    testWidgets('pendant qu\'un nom est tapé, sa table ne se déplace pas '
        'seule', (tester) async {
      final container = await open(tester);
      await doubleClick(tester, inTable('Tâches', 'Budget'));
      final gap =
          frameOf(tester, 'Équipe').topLeft - frameOf(tester, 'Tâches').topLeft;

      await tester.dragFrom(
        tester.getCenter(inTable('Tâches', 'Statut')),
        const Offset(0, 90),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();

      expect(container.read(schemaTablePositionsProvider), isEmpty);
      expect(
        frameOf(tester, 'Équipe').topLeft - frameOf(tester, 'Tâches').topLeft,
        gap,
      );
    });

    testWidgets('un clic sur un type ouvre le choix des types et applique '
        'celui choisi', (tester) async {
      await open(tester);

      await tester.tap(inTable('Tâches', 'Nombre'));
      await tester.pumpAndSettle();
      expect(inDialog('Type de la colonne « Budget »'), findsOneWidget);
      expect(
        tester
            .widget<PanelItem>(
              find.descendant(
                of: find.byType(AlertDialog),
                matching: find.widgetWithText(PanelItem, 'Nombre'),
              ),
            )
            .selected,
        isTrue,
      );

      await tester.tap(inDialog('Texte'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect((await book.column('Budget')).type, ColumnType.text);
      // Values are converted as they are from the grid.
      expect(await book.cell(0, 'Budget'), const TextValue('1200'));
      expect(inTable('Tâches', 'Nombre'), findsNothing);
    });

    testWidgets('« Fermer » laisse le type comme il était', (tester) async {
      await open(tester);
      await tester.tap(inTable('Tâches', 'Nombre'));
      await tester.pumpAndSettle();

      await tester.tap(inDialog('Fermer'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect((await book.column('Budget')).type, ColumnType.number);
    });

    testWidgets('un type qui effacerait des valeurs demande confirmation ; '
        '« Annuler » revient au choix des types', (tester) async {
      await open(tester);

      await tester.tap(inTable('Tâches', 'Texte'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Nombre'));
      await tester.pumpAndSettle();
      expect(
        find.text('Changer le type de « Tâche » en Nombre ?'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Aucune des 3 valeurs de la colonne ne peut être convertie en '
          'Nombre : elles seront effacées. Ctrl+Z annule le changement.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(inDialog('Type de la colonne « Tâche »'), findsOneWidget);
      expect((await book.column('Tâche')).type, ColumnType.text);
      expect(await book.cell(0, 'Tâche'), const TextValue('Maquette'));
      expect(inTable('Tâches', 'Texte'), findsOneWidget);
    });

    testWidgets('choisir Référence ouvre la liaison à côté, la colonne le '
        'devient avec sa feuille liée, et le lien apparaît', (tester) async {
      await open(tester);

      await tester.tap(inTable('Équipe', 'Texte').last);
      await tester.pumpAndSettle();
      expect(inDialog('Type de la colonne « Pôle »'), findsOneWidget);
      await tester.tap(inDialog('Référence'));
      await tester.pumpAndSettle();
      expect(inPanel('Feuille liée'), findsOneWidget);
      expect((await book.column('Pôle', book.team)).type, ColumnType.text);

      await tester.tap(inPanel('n – n'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Tâches'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Changer le type'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(inPanel('Feuille liée'), findsOneWidget);

      // The panel covers the bottom of the dialog: a click on its title
      // closes the panel alone.
      await tester.tap(inDialog('Type de la colonne « Pôle »'));
      await tester.pumpAndSettle();
      expect(inPanel('Feuille liée'), findsNothing);
      await tester.tap(inDialog('Fermer'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(
        (await book.column('Pôle', book.team)).reference,
        ReferenceConfig(
          targetSheetId: book.tasks.id,
          cardinality: Cardinality.many,
        ),
      );
      expect(inTable('Équipe', 'Tâches [*]'), findsOneWidget);
      expect(find.textContaining('2 feuilles · 2 liens —'), findsOneWidget);
    });

    testWidgets('une colonne devenue Formule ne laisse rien de sélectionné '
        'dans la feuille cachée', (tester) async {
      final container = await open(tester);

      await tester.tap(inTable('Tâches', 'Nombre'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Formule'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Changer le type'));
      await tester.pumpAndSettle();

      expect((await book.column('Budget')).type, ColumnType.formula);
      expect(inTable('Tâches', 'Formule'), findsOneWidget);
      expect(container.read(selectionProvider), isNull);
    });

    testWidgets('Ctrl+Z annule ce qui a été modifié depuis le schéma', (
      tester,
    ) async {
      await open(tester);
      await doubleClick(tester, inTable('Tâches', 'Budget'));
      await typeName(tester, 'Coût');
      await tester.tap(inTable('Tâches', 'Nombre'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Texte'));
      await tester.pumpAndSettle();

      await pressWithControl(tester, LogicalKeyboardKey.keyZ);
      expect((await book.columns())[1].type, ColumnType.number);
      expect(inTable('Tâches', 'Nombre'), findsOneWidget);

      await pressWithControl(tester, LogicalKeyboardKey.keyZ);
      expect((await book.columns())[1].name, 'Budget');
      expect(inTable('Tâches', 'Budget'), findsOneWidget);
    });
  });
}
