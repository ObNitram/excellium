import 'dart:async';

import 'package:excellium_app/features/assistant/api_key_store.dart';
import 'package:excellium_app/features/assistant/assistant_chat.dart';
import 'package:excellium_app/features/assistant/assistant_failure_text.dart';
import 'package:excellium_app/features/assistant/assistant_panel.dart';
import 'package:excellium_app/features/grid/grid_providers.dart';
import 'package:excellium_app/features/views/view_providers.dart';
import 'package:excellium_app/features/workbook/workbook_providers.dart';
import 'package:excellium_app/shared/providers.dart';
import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'assistant_support.dart';
import 'support.dart';

void main() {
  late Workbook book;
  late ScriptedAssistantEngine engine;
  late InMemoryApiKeyStore keys;

  setUp(() async {
    book = await Workbook.create();
    engine = ScriptedAssistantEngine();
    keys = InMemoryApiKeyStore('sk-ant-api03-clef-de-test');
  });
  tearDown(() => book.store.close());

  /// On the "Tâches" sheet, with the panel open.
  Future<ProviderContainer> open(
    WidgetTester tester, {
    Size size = const Size(1600, 1000),
    ApiKeyStore? apiKeyStore,
  }) async {
    final container = await pumpApp(
      tester,
      book.store,
      size: size,
      assistantEngine: engine,
      apiKeyStore: apiKeyStore ?? keys,
    );
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await openAssistant(tester);
    return container;
  }

  Stream<AssistantEvent> says(String text) =>
      Stream.value(AssistantTextDelta(text));

  group('panneau', () {
    testWidgets('fermé au départ ; le bouton de la barre de titre l\'ouvre et '
        'le referme', (tester) async {
      await pumpApp(tester, book.store, assistantEngine: engine);
      expect(find.byType(AssistantPanel), findsNothing);

      await tester.tap(find.byTooltip('Ouvrir l\'assistant'));
      await tester.pumpAndSettle();
      expect(find.byType(AssistantPanel), findsOneWidget);

      await tester.tap(assistantButton());
      await tester.pumpAndSettle();
      expect(find.byType(AssistantPanel), findsNothing);
    });

    testWidgets('le menu Assistant l\'ouvre, et la croix du panneau le '
        'ferme', (tester) async {
      await pumpApp(tester, book.store, assistantEngine: engine);

      await tester.tap(find.text('Assistant').first);
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Afficher l\'assistant'));
      await tester.pumpAndSettle();
      expect(find.byType(AssistantPanel), findsOneWidget);

      await tester.tap(find.byTooltip('Fermer l\'assistant'));
      await tester.pumpAndSettle();
      expect(find.byType(AssistantPanel), findsNothing);
    });

    testWidgets('prend toute la hauteur sous la barre de titre, à droite du '
        'classeur', (tester) async {
      await open(tester);

      final panel = tester.getRect(find.byType(AssistantPanel));
      expect(panel.right, 1600);
      expect(panel.width, 380);
      expect(panel.bottom, 1000);
      expect(panel.top, lessThan(60));
      expect(tester.getRect(cell('A1')).right, lessThan(panel.left));
    });

    testWidgets('dans une fenêtre étroite, il laisse plus de la moitié au '
        'classeur et rien ne déborde', (tester) async {
      await open(tester, size: const Size(700, 900));

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(AssistantPanel)).width, 315);
      // The button of the title bar keeps only its icon.
      expect(
        find.descendant(
          of: assistantButton(),
          matching: find.text('Assistant'),
        ),
        findsNothing,
      );
    });
  });

  group('largeur du panneau', () {
    final linux = TargetPlatformVariant.only(TargetPlatform.linux);

    Rect panel(WidgetTester tester) =>
        tester.getRect(find.byType(AssistantPanel));

    /// Where the left edge of the panel is grabbed.
    Offset edge(WidgetTester tester) =>
        panel(tester).centerLeft.translate(2, 0);

    /// Negative to the left, which widens the panel.
    Future<void> dragEdge(WidgetTester tester, double dx) async {
      final mouse = await tester.startGesture(
        edge(tester),
        kind: PointerDeviceKind.mouse,
      );
      await mouse.moveBy(Offset(dx, 0));
      await mouse.up();
      await tester.pumpAndSettle();
    }

    testWidgets('glisser son bord gauche vers la gauche l\'élargit, vers la '
        'droite le rétrécit ; le classeur prend le reste', (tester) async {
      await open(tester);
      expect(panel(tester).width, 380);

      await dragEdge(tester, -200);
      expect(panel(tester).width, 580);
      expect(panel(tester).right, 1600);
      expect(tester.getRect(cell('A1')).right, lessThan(panel(tester).left));

      await dragEdge(tester, 100);
      expect(panel(tester).width, 480);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pas plus de 70 % de la fenêtre, pas moins de 280 px, et rien '
        'ne déborde à ces largeurs', (tester) async {
      await open(tester);

      await dragEdge(tester, -5000);
      expect(panel(tester).width, 1120);
      expect(tester.takeException(), isNull);

      await dragEdge(tester, 5000);
      expect(panel(tester).width, 280);
      expect(tester.takeException(), isNull);
    });

    testWidgets('le bord suit le pointeur, même revenu d\'au-delà d\'une '
        'limite', (tester) async {
      await open(tester);
      final mouse = await tester.startGesture(
        edge(tester),
        kind: PointerDeviceKind.mouse,
      );

      await mouse.moveBy(const Offset(-2000, 0));
      await tester.pump();
      expect(panel(tester).width, 1120);

      await mouse.moveBy(const Offset(1900, 0));
      await tester.pump();
      expect(panel(tester).width, 480);

      await mouse.up();
      await tester.pumpAndSettle();
      expect(panel(tester).width, 480);
    });

    testWidgets('un double-clic sur le bord rétablit la largeur par défaut', (
      tester,
    ) async {
      await open(tester);
      await dragEdge(tester, -200);

      await tester.tapAt(edge(tester), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(edge(tester), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();

      expect(panel(tester).width, 380);
    });

    testWidgets('la largeur choisie est gardée quand le panneau se referme '
        'puis se rouvre', (tester) async {
      await open(tester);
      await dragEdge(tester, -200);

      await tester.tap(find.byTooltip('Fermer l\'assistant'));
      await tester.pumpAndSettle();
      await openAssistant(tester);

      expect(panel(tester).width, 580);
    });

    testWidgets('dans une fenêtre qui rétrécit, elle se limite à ce que la '
        'fenêtre permet, et revient quand la fenêtre s\'agrandit', (
      tester,
    ) async {
      await open(tester);
      await dragEdge(tester, -600);
      expect(panel(tester).width, 980);

      tester.view.physicalSize = const Size(1000, 900);
      await tester.pumpAndSettle();
      expect(panel(tester).width, 700);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(1600, 1000);
      await tester.pumpAndSettle();
      expect(panel(tester).width, 980);
    });

    testWidgets('régler la largeur laisse en place le message en cours de '
        'frappe', (tester) async {
      await open(tester);
      await tester.enterText(messageField(), 'Bonjour');
      await tester.pump();

      await dragEdge(tester, -100);

      final field = tester.widget<TextField>(messageField());
      expect(field.focusNode?.hasFocus, isTrue);
      expect(field.controller?.text, 'Bonjour');
      expect(panel(tester).width, 480);
    }, variant: linux);

    testWidgets('au survol du bord, le curseur annonce le '
        'redimensionnement', (tester) async {
      await open(tester);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: edge(tester));
      addTearDown(mouse.removePointer);
      await tester.pump();

      expect(
        // Device 1 is the mouse.
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
        SystemMouseCursors.resizeColumn,
      );
    });
  });

  group('clé API', () {
    testWidgets('sans clé, le panneau la demande au lieu du champ de '
        'message', (tester) async {
      await open(tester, apiKeyStore: InMemoryApiKeyStore());

      expect(find.text('Saisir la clé API…'), findsOneWidget);
      expect(messageField(), findsNothing);
    });

    testWidgets('la clé saisie est enregistrée et ouvre la '
        'conversation', (tester) async {
      final store = InMemoryApiKeyStore();
      await open(tester, apiKeyStore: store);

      await tester.tap(find.text('Saisir la clé API…'));
      await tester.pumpAndSettle();
      await tester.enterText(apiKeyField(), '  sk-ant-api03-nouvelle  ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      expect(await store.read(), 'sk-ant-api03-nouvelle');
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Saisir la clé API…'), findsNothing);
      expect(messageField(), findsOneWidget);
    });

    testWidgets('le champ masque la clé, et Entrée l\'enregistre', (
      tester,
    ) async {
      final store = InMemoryApiKeyStore();
      await open(tester, apiKeyStore: store);
      await tester.tap(find.text('Saisir la clé API…'));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(apiKeyField()).obscureText, isTrue);
      await tester.enterText(apiKeyField(), 'sk-ant-api03-entree');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await store.read(), 'sk-ant-api03-entree');
    });

    testWidgets('sans rien saisir, Enregistrer est inactif', (tester) async {
      await open(tester, apiKeyStore: InMemoryApiKeyStore());
      await tester.tap(find.text('Saisir la clé API…'));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Enregistrer'),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('le menu montre la clé enregistrée en la masquant, et permet '
        'de la remplacer', (tester) async {
      await open(tester);

      await tester.tap(find.text('Assistant').first);
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Clé API Anthropic…'));
      await tester.pumpAndSettle();

      expect(find.text('Clé enregistrée : sk-ant-…test'), findsOneWidget);
      expect(find.textContaining('clef-de-test'), findsNothing);

      await tester.enterText(apiKeyField(), 'sk-ant-api03-remplacee');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(await keys.read(), 'sk-ant-api03-remplacee');
    });

    testWidgets('supprimer la clé ramène le panneau à sa demande', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Assistant').first);
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Clé API Anthropic…'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Supprimer la clé'));
      await tester.pumpAndSettle();

      expect(await keys.read(), isNull);
      expect(find.text('Saisir la clé API…'), findsOneWidget);
      expect(messageField(), findsNothing);
    });

    testWidgets('un trousseau illisible est signalé, avec de quoi saisir une '
        'clé', (tester) async {
      await open(tester, apiKeyStore: _BrokenApiKeyStore());

      expect(
        find.textContaining('La clé API enregistrée n\'a pas pu être lue'),
        findsOneWidget,
      );
      expect(find.text('Saisir la clé API…'), findsOneWidget);
    });

    testWidgets('si l\'enregistrement échoue, la boîte reste ouverte et le '
        'dit', (tester) async {
      await open(tester, apiKeyStore: _ReadOnlyApiKeyStore());
      await tester.tap(find.text('Saisir la clé API…'));
      await tester.pumpAndSettle();

      await tester.enterText(apiKeyField(), 'sk-ant-api03-perdue');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.textContaining('La clé n\'a pas pu être enregistrée'),
        findsOneWidget,
      );
    });

    test('une clé masquée garde son début et sa fin', () {
      expect(maskedApiKey('sk-ant-api03-abcdefghij'), 'sk-ant-…ghij');
      expect(maskedApiKey('courte'), '…');
    });
  });

  test('sans surcharge au démarrage, le moteur et le rangement de la clé le '
      'signalent', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      () => container.read(assistantEngineProvider),
      throwsA(
        isA<Object>().having(
          (error) => '$error',
          'message',
          contains('assistantEngineProvider doit être surchargé'),
        ),
      ),
    );
    expect(
      () => container.read(apiKeyStoreProvider),
      throwsA(
        isA<Object>().having(
          (error) => '$error',
          'message',
          contains('apiKeyStoreProvider doit être surchargé'),
        ),
      ),
    );
  });

  group('conversation', () {
    testWidgets('Entrée envoie le message, qui apparaît avec la '
        'réponse', (tester) async {
      engine.reply = (turn) => says('Deux feuilles : Équipe et Tâches.');
      await open(tester);

      await askAndWait(tester, 'De quoi est constitué mon classeur ?');

      expect(
        engine.turns.single.userText,
        'De quoi est constitué mon classeur ?',
      );
      expect(engine.turns.single.apiKey, 'sk-ant-api03-clef-de-test');
      expect(
        inAssistant('De quoi est constitué mon classeur ?'),
        findsOneWidget,
      );
      expect(inAssistant('Deux feuilles : Équipe et Tâches.'), findsOneWidget);
      expect(
        tester.widget<TextField>(messageField()).controller!.text,
        isEmpty,
      );
    });

    testWidgets('le modèle reçoit ses consignes et tous les outils', (
      tester,
    ) async {
      await open(tester);

      await askAndWait(tester, 'Bonjour');

      expect(engine.turns.single.model, ScriptedAssistantEngine.opus);
      expect(engine.turns.single.tools.map((tool) => tool.name), [
        for (final tool in workbookTools(
          ProviderScope.containerOf(tester.element(find.byType(AssistantPanel)))
              .read(workbookToolContextProvider),
        ))
          tool.name,
      ]);
    });

    testWidgets('les morceaux du texte se suivent sans rupture', (
      tester,
    ) async {
      engine.reply = (turn) => Stream.fromIterable(const [
        AssistantTextDelta('Deux '),
        AssistantTextDelta('feuilles.'),
      ]);
      await open(tester);

      await askAndWait(tester, 'Bonjour');

      expect(inAssistant('Deux feuilles.'), findsOneWidget);
    });

    testWidgets('Maj+Entrée n\'envoie pas', (tester) async {
      await open(tester);

      await tester.enterText(messageField(), 'Première ligne');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();

      expect(engine.turns, isEmpty);
      expect(
        tester.widget<TextField>(messageField()).controller!.text,
        'Première ligne',
      );
    });

    testWidgets('le bouton Envoyer attend un texte', (tester) async {
      engine.reply = (turn) => says('Bonjour.');
      await open(tester);

      await tester.tap(find.byTooltip('Envoyer'));
      await tester.pumpAndSettle();
      expect(engine.turns, isEmpty);

      await tester.enterText(messageField(), '  ');
      await tester.pump();
      await tester.tap(find.byTooltip('Envoyer'));
      await tester.pumpAndSettle();
      expect(engine.turns, isEmpty);

      await tester.enterText(messageField(), 'Bonjour');
      await tester.pump();
      await tester.tap(find.byTooltip('Envoyer'));
      await tester.pumpAndSettle();
      expect(engine.turns.single.userText, 'Bonjour');
    });

    testWidgets('une suggestion envoie sa demande', (tester) async {
      engine.reply = (turn) => says('Deux feuilles.');
      await open(tester);

      await tester.tap(inAssistant('De quoi est constitué ce classeur ?'));
      await tester.pumpAndSettle();

      expect(
        engine.turns.single.userText,
        'De quoi est constitué ce classeur ?',
      );
      expect(inAssistant('Deux feuilles.'), findsOneWidget);
    });

    testWidgets('les outils appelés s\'affichent avec leur issue, et '
        'modifient le classeur', (tester) async {
      engine.reply = (turn) async* {
        yield const AssistantTextDelta('Je regarde.');
        yield* turn.call('get_workbook_structure');
        final tasks = await turn.sheetId('Tâches');
        final columns = [
          await turn.columnId('Tâches', 'Tâche'),
          await turn.columnId('Tâches', 'Budget'),
        ];
        yield* turn.call('add_rows', {
          'sheet_id': tasks,
          'column_ids': columns,
          'rows': [
            ['Recette', 'beaucoup'],
          ],
        });
        yield* turn.call('add_rows', {
          'sheet_id': tasks,
          'column_ids': columns,
          'rows': [
            ['Recette', 400],
          ],
        });
        yield const AssistantTextDelta('J\'ai ajouté la tâche Recette.');
      };
      await open(tester);

      await askAndWait(tester, 'Ajoute une tâche Recette à 400 €.');

      expect(inAssistant('Je regarde.'), findsOneWidget);
      expect(
        inAssistant('Lecture de la structure du classeur'),
        findsOneWidget,
      );
      expect(inAssistant('Ajout de lignes (échec)'), findsOneWidget);
      expect(inAssistant('Ajout de lignes'), findsOneWidget);
      expect(inAssistant('J\'ai ajouté la tâche Recette.'), findsOneWidget);
      expect(await book.rows(), hasLength(4));
      expect(cell('A4'), findsOneWidget);
      expect(find.text('Recette'), findsOneWidget);
    });

    testWidgets('pendant la réponse, le panneau dit que l\'assistant '
        'réfléchit et n\'envoie rien d\'autre', (tester) async {
      final mayAnswer = Completer<void>();
      engine.reply = (turn) async* {
        await mayAnswer.future;
        yield const AssistantTextDelta('Voilà.');
      };
      await open(tester);

      await ask(tester, 'Une question');
      await tester.pump(const Duration(milliseconds: 50));

      expect(inAssistant('L\'assistant réfléchit…'), findsOneWidget);
      expect(find.byTooltip('Arrêter la réponse'), findsOneWidget);
      expect(find.byTooltip('Envoyer'), findsNothing);

      await ask(tester, 'Une autre');
      expect(engine.turns, hasLength(1));

      mayAnswer.complete();
      await tester.pumpAndSettle();
      expect(inAssistant('Voilà.'), findsOneWidget);
      expect(inAssistant('L\'assistant réfléchit…'), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);
    });

    testWidgets('Arrêter interrompt la réponse : ce qui suit n\'est pas '
        'affiché', (tester) async {
      final mayGoOn = Completer<void>();
      engine.reply = (turn) async* {
        yield const AssistantTextDelta('Je commence.');
        await mayGoOn.future;
        yield const AssistantTextDelta(' Et je continue.');
      };
      await open(tester);
      await ask(tester, 'Vas-y');
      await pumpUntilFound(tester, inAssistant('Je commence.'));

      await tester.tap(find.byTooltip('Arrêter la réponse'));
      await tester.pumpAndSettle();
      mayGoOn.complete();
      await tester.pumpAndSettle();

      expect(inAssistant('Je commence.'), findsOneWidget);
      expect(find.textContaining('Et je continue'), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);
    });

    testWidgets('Nouvelle conversation vide le panneau et repart de '
        'zéro', (tester) async {
      engine.reply = (turn) => says('Bonjour.');
      await open(tester);
      await askAndWait(tester, 'Bonjour');

      await tester.tap(find.byTooltip('Nouvelle conversation'));
      await tester.pumpAndSettle();
      expect(inAssistant('Bonjour.'), findsNothing);
      expect(
        inAssistant('De quoi est constitué ce classeur ?'),
        findsOneWidget,
      );

      await askAndWait(tester, 'Rebonjour');
      expect(engine.turns.map((turn) => turn.conversationNumber), [1, 2]);
    });

    testWidgets('le menu Assistant commence aussi une nouvelle '
        'conversation', (tester) async {
      engine.reply = (turn) => says('Bonjour.');
      await open(tester);
      await askAndWait(tester, 'Bonjour');

      await tester.tap(find.text('Assistant').first);
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Nouvelle conversation'));
      await tester.pumpAndSettle();

      expect(inAssistant('Bonjour.'), findsNothing);
      await askAndWait(tester, 'Rebonjour');
      expect(engine.turns.last.conversationNumber, 2);
    });

    testWidgets('deux messages de suite restent dans la même '
        'conversation', (tester) async {
      engine.reply = (turn) => says('Réponse à ${turn.userText}');
      await open(tester);

      await askAndWait(tester, 'un');
      await askAndWait(tester, 'deux');

      expect(engine.turns.map((turn) => turn.conversationNumber), [1, 1]);
      expect(inAssistant('Réponse à un'), findsOneWidget);
      expect(inAssistant('Réponse à deux'), findsOneWidget);
    });

    testWidgets('changer de modèle commence une conversation avec ce '
        'modèle', (tester) async {
      engine.reply = (turn) => says('Bonjour.');
      await open(tester);
      await askAndWait(tester, 'Bonjour');

      await tester.tap(find.byTooltip('Modèle'));
      await tester.pumpAndSettle();
      expect(
        inPanel('Changer de modèle commence une nouvelle conversation.'),
        findsOneWidget,
      );
      await tester.tap(inPanel('Claude Sonnet 5.5'));
      await tester.pumpAndSettle();
      expect(inAssistant('Bonjour.'), findsNothing);

      await askAndWait(tester, 'Rebonjour');
      expect(engine.turns.last.model, ScriptedAssistantEngine.sonnet);
      expect(engine.turns.last.conversationNumber, 2);
    });

    testWidgets('un seul Ctrl+Z annule tout ce qu\'une réponse a '
        'changé', (tester) async {
      engine.reply = (turn) async* {
        final tasks = await turn.sheetId('Tâches');
        yield* turn.call('add_column', {'sheet_id': tasks, 'name': 'Priorité'});
        yield* turn.call('add_rows', {
          'sheet_id': tasks,
          'column_ids': [await turn.columnId('Tâches', 'Tâche')],
          'rows': [
            ['Recette'],
            ['Mise en ligne'],
          ],
        });
        yield* turn.call('rename_sheet', {'sheet_id': tasks, 'name': 'Projet'});
      };
      final container = await open(tester);
      await askAndWait(tester, 'Prépare la suite');
      expect(await book.rows(), hasLength(5));
      expect((await book.columns()).last.name, 'Priorité');
      expect(find.text('Projet'), findsOneWidget);
      final history = container.read(workbookServiceProvider).history;
      expect(history.done.single.label, 'Assistant : « Prépare la suite »');

      await tester.tap(cell('A1'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(3));
      expect(await book.columns(), hasLength(9));
      expect(find.text('Tâches'), findsOneWidget);
      expect(container.read(workbookServiceProvider).history.canUndo, isFalse);
    });

    testWidgets('une question sans modification laisse l\'historique '
        'intact', (tester) async {
      engine.reply = (turn) async* {
        yield* turn.call('get_workbook_structure');
        yield const AssistantTextDelta('Deux feuilles.');
      };
      final container = await open(tester);

      await askAndWait(tester, 'De quoi est constitué mon classeur ?');

      expect(container.read(workbookServiceProvider).history.canUndo, isFalse);
    });
  });

  group('échec', () {
    testWidgets('une clé refusée propose de la modifier, puis la conversation '
        'reprend avec la nouvelle', (tester) async {
      engine.reply = (turn) => turn.apiKey == 'sk-ant-api03-bonne'
          ? says('Bonjour.')
          : Stream.error(
              const AssistantFailure(AssistantFailureKind.invalidApiKey),
            );
      await open(tester);

      await askAndWait(tester, 'Bonjour');
      expect(
        find.textContaining('Anthropic ne reconnaît pas cette clé API'),
        findsOneWidget,
      );

      await tester.tap(find.text('Modifier la clé API…'));
      await tester.pumpAndSettle();
      await tester.enterText(apiKeyField(), 'sk-ant-api03-bonne');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      // What was said stays on screen.
      expect(inAssistant('Bonjour'), findsOneWidget);
      await askAndWait(tester, 'Bonjour encore');
      expect(inAssistant('Bonjour.'), findsOneWidget);
      expect(engine.turns.map((turn) => turn.conversationNumber), [1, 1]);
    });

    testWidgets('un échec en cours de réponse garde ce qui a été dit et '
        'fait', (tester) async {
      engine.reply = (turn) async* {
        yield const AssistantTextDelta('Je commence.');
        yield* turn.call('get_workbook_structure');
        throw const AssistantFailure(
          AssistantFailureKind.other,
          detail: 'Your credit balance is too low',
        );
      };
      await open(tester);

      await askAndWait(tester, 'Vas-y');

      expect(inAssistant('Je commence.'), findsOneWidget);
      expect(
        inAssistant('Lecture de la structure du classeur'),
        findsOneWidget,
      );
      expect(
        inAssistant('La demande a échoué : Your credit balance is too low'),
        findsOneWidget,
      );
      expect(find.text('Modifier la clé API…'), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);
    });

    testWidgets('une panne du moteur qui n\'est pas un échec prévu est '
        'montrée telle quelle', (tester) async {
      engine.reply = (turn) => Stream.error(StateError('moteur en panne'));
      await open(tester);

      await askAndWait(tester, 'Bonjour');

      expect(
        find.textContaining('La demande a échoué : Bad state: moteur en panne'),
        findsOneWidget,
      );
      expect(find.byTooltip('Envoyer'), findsOneWidget);
    });

    test('chaque sorte d\'échec a son message', () {
      const model = ScriptedAssistantEngine.sonnet;
      String message(AssistantFailureKind kind, [String detail = '']) =>
          assistantFailureMessage(
            AssistantFailure(kind, detail: detail),
            model,
          );

      expect(
        message(AssistantFailureKind.invalidApiKey),
        contains('ne reconnaît pas cette clé API'),
      );
      expect(
        message(AssistantFailureKind.accessDenied),
        contains('ne donne pas accès au modèle Claude Sonnet 5.5'),
      );
      expect(
        message(AssistantFailureKind.rateLimited),
        contains('Trop de demandes'),
      );
      expect(message(AssistantFailureKind.overloaded), contains('surchargé'));
      expect(
        message(AssistantFailureKind.unreachable),
        contains('injoignable'),
      );
      expect(message(AssistantFailureKind.refused), contains('a refusé'));
      expect(message(AssistantFailureKind.truncated), contains('coupée'));
      expect(
        message(AssistantFailureKind.tooManySteps),
        allOf(contains('trop grand nombre d\'étapes'), contains('Ctrl+Z')),
      );
      expect(message(AssistantFailureKind.other), 'La demande a échoué.');
      expect(
        message(AssistantFailureKind.other, ' détail '),
        'La demande a échoué : détail',
      );
    });
  });

  group('confirmation', () {
    Stream<AssistantEvent> deletingFirstRow(ScriptedTurn turn) async* {
      yield* turn.call('delete_rows', {
        'sheet_id': await turn.sheetId('Tâches'),
        'rows': [1],
      });
      yield AssistantTextDelta(
        turn.lastOutput.containsKey('error')
            ? 'Je n\'y touche pas.'
            : 'Supprimée.',
      );
    }

    const question = 'Supprimer la ligne 1 de la feuille « Tâches » ?';

    testWidgets('une suppression attend l\'accord de l\'utilisateur', (
      tester,
    ) async {
      engine.reply = deletingFirstRow;
      await open(tester);

      await ask(tester, 'Supprime la première tâche');
      await pumpUntilFound(tester, inAssistant(question));

      expect(
        inAssistant(
          '9 valeurs seront supprimées. Ctrl+Z annule la suppression.',
        ),
        findsOneWidget,
      );
      expect(inAssistant('Suppression de lignes…'), findsOneWidget);
      expect(await book.rows(), hasLength(3));
      expect(find.byTooltip('Arrêter la réponse'), findsOneWidget);
    });

    testWidgets('Supprimer laisse l\'outil faire, puis la réponse '
        'continue', (tester) async {
      engine.reply = deletingFirstRow;
      await open(tester);
      await ask(tester, 'Supprime la première tâche');
      await pumpUntilFound(tester, inAssistant(question));

      await tester.tap(
        find.descendant(
          of: find.byType(AssistantPanel),
          matching: find.widgetWithText(FilledButton, 'Supprimer'),
        ),
      );
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(2));
      expect(await book.cell(0, 'Tâche'), const TextValue('Import CSV'));
      expect(inAssistant(question), findsNothing);
      expect(inAssistant('Suppression de lignes'), findsOneWidget);
      expect(inAssistant('Supprimée.'), findsOneWidget);
    });

    testWidgets('Annuler empêche la suppression, et le modèle '
        'l\'apprend', (tester) async {
      engine.reply = deletingFirstRow;
      final container = await open(tester);
      await ask(tester, 'Supprime la première tâche');
      await pumpUntilFound(tester, inAssistant(question));

      await tester.tap(
        find.descendant(
          of: find.byType(AssistantPanel),
          matching: find.widgetWithText(TextButton, 'Annuler'),
        ),
      );
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(3));
      expect(inAssistant(question), findsNothing);
      expect(
        inAssistant('Suppression de lignes (vous avez annulé)'),
        findsOneWidget,
      );
      expect(engine.turns.single.lastOutput['error'], contains('declined'));
      expect(inAssistant('Je n\'y touche pas.'), findsOneWidget);
      expect(container.read(workbookServiceProvider).history.canUndo, isFalse);
    });

    testWidgets('Arrêter pendant la question retire la question sans rien '
        'supprimer', (tester) async {
      engine.reply = deletingFirstRow;
      await open(tester);
      await ask(tester, 'Supprime la première tâche');
      await pumpUntilFound(tester, inAssistant(question));

      await tester.tap(find.byTooltip('Arrêter la réponse'));
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(3));
      expect(inAssistant(question), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);
    });

    testWidgets('une suppression acceptée s\'annule avec le reste de la '
        'réponse', (tester) async {
      engine.reply = (turn) async* {
        final tasks = await turn.sheetId('Tâches');
        yield* turn.call('rename_sheet', {'sheet_id': tasks, 'name': 'Projet'});
        yield* turn.call('delete_column', {
          'column_id': await turn.columnId('Projet', 'Budget'),
        });
      };
      final container = await open(tester);
      await ask(tester, 'Renomme et supprime');
      await pumpUntilFound(
        tester,
        inAssistant(
          'Supprimer la colonne « Budget » de la feuille « Projet » ?',
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AssistantPanel),
          matching: find.widgetWithText(FilledButton, 'Supprimer'),
        ),
      );
      await tester.pumpAndSettle();
      expect(await book.columns(), hasLength(8));

      final service = container.read(workbookServiceProvider);
      expect(await service.undo(), isTrue);
      await tester.pumpAndSettle();

      expect(await book.columns(), hasLength(9));
      expect(find.text('Tâches'), findsOneWidget);
      expect(service.history.canUndo, isFalse);
    });
  });

  group('contexte', () {
    testWidgets('le modèle reçoit la feuille montrée, la cellule sélectionnée '
        'et la vue', (tester) async {
      final container = await open(tester);
      final budget = await book.column('Budget');
      await tester.tap(cell('B2'));
      await tester.pumpAndSettle();
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .toggleSort(budget.id, ascending: false);
      await tester.pumpAndSettle();

      await askAndWait(tester, 'Mets cette cellule à 900');

      expect(engine.turns.single.userText, 'Mets cette cellule à 900');
      expect(engine.turns.single.userView, {
        'shown_sheet': {'id': book.tasks.id.value, 'name': 'Tâches'},
        'selection': {
          'kind': 'cell',
          'column_id': budget.id.value,
          'column_name': 'Budget',
          'row': 2,
        },
        'view': {
          'layout': 'grid',
          'sort': {'column_id': budget.id.value, 'descending': true},
          'filters': <Object?>[],
          'group_by_column_id': null,
          'hidden_column_ids': <Object?>[],
        },
      });
      // The user only sees what they typed.
      expect(find.textContaining('user_view'), findsNothing);
    });

    testWidgets('une colonne entière sélectionnée est transmise comme '
        'telle', (tester) async {
      final container = await open(tester);
      final statut = await book.column('Statut');
      container.read(selectionProvider.notifier).selectColumn(statut.id);
      await tester.pumpAndSettle();

      await askAndWait(tester, 'Trie par cette colonne');

      expect(engine.turns.single.userView['selection'], {
        'kind': 'column',
        'column_id': statut.id.value,
        'column_name': 'Statut',
      });
    });

    testWidgets('le contexte suit l\'onglet affiché au moment de chaque '
        'message', (tester) async {
      await open(tester);

      await askAndWait(tester, 'un');
      await tester.tap(find.text('Équipe'));
      await tester.pumpAndSettle();
      await askAndWait(tester, 'deux');

      expect(
        [
          for (final turn in engine.turns)
            (turn.userView['shown_sheet']! as Map)['name'],
        ],
        ['Tâches', 'Équipe'],
      );
      expect(engine.turns.last.userView['selection'], isNull);
    });
  });

  group('effets sur l\'affichage', () {
    testWidgets('trier et filtrer changent la vue de la grille, pas le '
        'classeur', (tester) async {
      engine.reply = (turn) async* {
        final tasks = await turn.sheetId('Tâches');
        final budget = await turn.columnId('Tâches', 'Budget');
        yield* turn.call('sort_rows', {
          'sheet_id': tasks,
          'column_id': budget,
          'descending': true,
        });
        yield* turn.call('filter_rows', {
          'sheet_id': tasks,
          'column_id': budget,
          'max': 1000,
        });
      };
      final container = await open(tester);

      await askAndWait(
        tester,
        'Montre les petits budgets, du plus gros au plus petit',
      );

      expect(
        [
          for (final row in container.read(visibleRowsProvider(book.tasks.id)))
            row.position + 1,
        ],
        [2, 3],
      );
      expect(inAssistant('Tri des lignes'), findsOneWidget);
      expect(inAssistant('Filtrage des lignes'), findsOneWidget);
      expect(await book.rows(), hasLength(3));
      expect(container.read(workbookServiceProvider).history.canUndo, isFalse);
    });

    testWidgets('écrire une case de calcul ouvre le volet des calculs', (
      tester,
    ) async {
      final container = await open(tester);
      final budget = await book.column('Budget');
      engine.reply = (turn) => turn.call('set_calc_cell', {
        'column_id': budget.id.value,
        'line': 1,
        'content': '=Somme(Budget)',
      });
      expect(container.read(calcPaneProvider).hidden, isTrue);

      await askAndWait(tester, 'Fais le total du budget');

      expect(container.read(calcPaneProvider).hidden, isFalse);
      expect(engine.turns.single.lastOutput['result'], 2650);
      expect((await book.column('Budget')).calcCells, {0: '=Somme(Budget)'});
    });

    testWidgets('une feuille créée passe au premier plan', (tester) async {
      engine.reply = (turn) => turn.call('create_sheet', {
        'name': 'Clients',
        'columns': [
          {'name': 'Nom'},
          {'name': 'Ville'},
        ],
      });
      final container = await open(tester);

      await askAndWait(tester, 'Crée une feuille Clients');

      expect(container.read(activeSheetProvider)!.name, 'Clients');
      expect(find.text('Ville'), findsOneWidget);
    });

    testWidgets('une colonne Référence créée, liée puis remplie montre la '
        'ligne liée dans la grille', (tester) async {
      engine.reply = (turn) async* {
        yield* turn.call('add_column', {
          'sheet_id': book.team.id.value,
          'name': 'Tâche principale',
          'type': 'reference',
        });
        final columnId = turn.lastOutput['column_id'];
        yield* turn.call('set_column_reference', {
          'column_id': columnId,
          'linked_sheet_id': book.tasks.id.value,
        });
        yield* turn.call('set_cells', {
          'sheet_id': book.team.id.value,
          'cells': [
            {'row': 2, 'column_id': columnId, 'value': 1},
          ],
        });
      };
      await open(tester);
      await tester.tap(find.text('Équipe'));
      await tester.pumpAndSettle();
      expect(find.text('Maquette'), findsNothing);

      await askAndWait(tester, 'Indique la tâche principale de Hugo');

      expect(
        inAssistant('Liaison d\'une colonne à une feuille'),
        findsOneWidget,
      );
      expect(find.text('Tâche principale'), findsOneWidget);
      expect(find.text('Maquette'), findsOneWidget);
      final added = (await book.columns(book.team)).last;
      expect(added.reference?.targetSheetId, book.tasks.id);
      expect(
        (await book.rows(book.team))[1][added.id],
        ReferenceValue([(await book.rows()).first.id]),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('supprimer une colonne triée retire aussi le tri de la '
        'vue', (tester) async {
      engine.reply = (turn) async* {
        yield* turn.call('delete_column', {
          'column_id': await turn.columnId('Tâches', 'Budget'),
        });
      };
      final container = await open(tester);
      final budget = await book.column('Budget');
      container
          .read(viewSpecProvider(book.tasks.id).notifier)
          .toggleSort(budget.id, ascending: true);
      await tester.pumpAndSettle();

      await ask(tester, 'Supprime le budget');
      await pumpUntilFound(
        tester,
        find.descendant(
          of: find.byType(AssistantPanel),
          matching: find.widgetWithText(FilledButton, 'Supprimer'),
        ),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AssistantPanel),
          matching: find.widgetWithText(FilledButton, 'Supprimer'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        container.read(viewSpecProvider(book.tasks.id)).query.sort,
        isNull,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

final class _BrokenApiKeyStore implements ApiKeyStore {
  @override
  Future<String?> read() async => throw StateError('trousseau verrouillé');

  @override
  Future<void> write(String apiKey) async {}

  @override
  Future<void> delete() async {}
}

final class _ReadOnlyApiKeyStore implements ApiKeyStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String apiKey) async =>
      throw StateError('trousseau verrouillé');

  @override
  Future<void> delete() async {}
}
