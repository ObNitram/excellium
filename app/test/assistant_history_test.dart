import 'dart:async';

import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/assistant/api_key_store.dart';
import 'package:excellium_app/features/assistant/assistant_chat.dart';
import 'package:excellium_app/features/assistant/assistant_history.dart';
import 'package:excellium_app/features/assistant/assistant_panel.dart';
import 'package:excellium_app/features/assistant/chat_transcript.dart';
import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'assistant_support.dart';
import 'support.dart';

/// The conversations with the assistant are kept from one session to the next,
/// listed in the panel, and go on where they stopped.
void main() {
  late Workbook book;
  late ScriptedAssistantEngine engine;

  /// The conversations are sorted by the time of their last message: the time
  /// moves on by a minute each time the application reads it.
  var minutesElapsed = 0;
  DateTime clockMovingOn() => testNow.add(Duration(minutes: minutesElapsed++));

  setUp(() async {
    minutesElapsed = 0;
    book = await Workbook.create();
    engine = ScriptedAssistantEngine()
      ..reply = (turn) =>
          Stream.value(AssistantTextDelta('Réponse à ${turn.userText}'));
  });
  tearDown(() => book.store.close());

  /// On the "Tâches" sheet, with the panel open.
  Future<void> open(WidgetTester tester) async {
    await pumpApp(
      tester,
      book.store,
      assistantEngine: engine,
      apiKeyStore: InMemoryApiKeyStore('sk-ant-api03-clef-de-test'),
      clock: clockMovingOn,
    );
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await openAssistant(tester);
  }

  /// As a user who closes the application and comes back to it.
  Future<void> openInANewSession(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await open(tester);
  }

  Future<void> openHistory(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Historique des conversations'));
    await tester.pumpAndSettle();
  }

  Future<void> reopen(WidgetTester tester, String title) async {
    await openHistory(tester);
    await tester.tap(inPanel(title));
    await tester.pumpAndSettle();
  }

  Future<void> startNewConversation(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Nouvelle conversation'));
    await tester.pumpAndSettle();
  }

  Future<List<AssistantConversationSummary>> saved() =>
      book.store.assistantConversations.getConversations();

  /// From top to bottom.
  List<String> listedTitles(WidgetTester tester, List<String> titles) =>
      [...titles]..sort(
        (one, other) => tester
            .getTopLeft(inPanel(one))
            .dy
            .compareTo(tester.getTopLeft(inPanel(other)).dy),
      );

  group('liste', () {
    testWidgets('vide tant qu\'aucune réponse n\'a été donnée', (tester) async {
      await open(tester);
      await openHistory(tester);

      expect(inPanel('Conversations'.toUpperCase()), findsOneWidget);
      expect(inPanel('Aucune conversation pour l\'instant.'), findsOneWidget);
    });

    testWidgets('une conversation y entre à la fin de sa première réponse, '
        'sous sa première demande, avec sa date et son modèle', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Combien de tâches\nsont terminées ?');
      await askAndWait(tester, 'Et en cours ?');
      await openHistory(tester);

      expect(inPanel('Combien de tâches sont terminées ?'), findsOneWidget);
      expect(inPanel('Et en cours ?'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('popover-panel')),
          matching: find.textContaining(
            RegExp(r"^(Aujourd'hui|Hier), \d{1,2}:\d{2} · Claude Opus 5\.5$"),
          ),
        ),
        findsOneWidget,
      );
      final conversation = (await saved()).single;
      expect(conversation.title, 'Combien de tâches sont terminées ?');
      expect(conversation.modelId, ScriptedAssistantEngine.opus.id);
    });

    testWidgets('la conversation à l\'écran y est mise en avant, les autres '
        'non', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Première');
      await startNewConversation(tester);
      await askAndWait(tester, 'Seconde');
      await openHistory(tester);

      Color? colorOf(String title) =>
          tester.widget<Text>(inPanel(title)).style?.color;
      expect(colorOf('Seconde'), AppColors.accent);
      expect(colorOf('Première'), AppColors.text);
    });

    testWidgets('la dernière conversation utilisée vient en tête, sans '
        'doublon', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Première');
      await startNewConversation(tester);
      await askAndWait(tester, 'Seconde');
      await openHistory(tester);
      expect(listedTitles(tester, ['Première', 'Seconde']), [
        'Seconde',
        'Première',
      ]);

      await tester.tap(inPanel('Première'));
      await tester.pumpAndSettle();
      await askAndWait(tester, 'Suite de la première');
      await openHistory(tester);

      expect(listedTitles(tester, ['Première', 'Seconde']), [
        'Première',
        'Seconde',
      ]);
      expect(await saved(), hasLength(2));
    });

    testWidgets('annuler ce qu\'une réponse a changé ne retire pas sa '
        'conversation', (tester) async {
      engine.reply = (turn) async* {
        yield* turn.call('add_rows', {
          'sheet_id': await turn.sheetId('Tâches'),
          'column_ids': [await turn.columnId('Tâches', 'Tâche')],
          'rows': [
            ['Recette'],
          ],
        });
        yield const AssistantTextDelta('Ligne ajoutée.');
      };
      await open(tester);
      await askAndWait(tester, 'Ajoute une ligne');
      expect(await book.rows(), hasLength(4));

      await tester.tap(find.byTooltip('Annuler (Ctrl+Z)'));
      await tester.pumpAndSettle();

      expect(await book.rows(), hasLength(3));
      expect((await saved()).single.title, 'Ajoute une ligne');
    });
  });

  group('rouvrir', () {
    testWidgets('réaffiche les demandes, les réponses et les outils appelés', (
      tester,
    ) async {
      engine.reply = (turn) async* {
        yield* turn.call('get_workbook_structure');
        yield const AssistantTextDelta('Deux feuilles.');
      };
      await open(tester);
      await askAndWait(tester, 'De quoi est fait ce classeur ?');
      await startNewConversation(tester);
      expect(inAssistant('Deux feuilles.'), findsNothing);

      await reopen(tester, 'De quoi est fait ce classeur ?');

      expect(find.byKey(const Key('popover-panel')), findsNothing);
      expect(inAssistant('De quoi est fait ce classeur ?'), findsOneWidget);
      expect(inAssistant('Deux feuilles.'), findsOneWidget);
      expect(
        inAssistant(
          engine.turns.single.tools
              .firstWhere((tool) => tool.name == 'get_workbook_structure')
              .activityLabel,
        ),
        findsOneWidget,
      );
      expect(inAssistant('L\'assistant réfléchit…'), findsNothing);
    });

    testWidgets('le message suivant rend sa mémoire au modèle et le prévient '
        'que le classeur a pu changer, une seule fois', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Première');
      await startNewConversation(tester);
      await askAndWait(tester, 'Seconde');

      await reopen(tester, 'Première');
      await askAndWait(tester, 'Suite');
      await askAndWait(tester, 'Fin');

      final [first, second, next, last] = engine.turns;
      expect(first.resumesPastConversation, isFalse);
      expect(second.resumesPastConversation, isFalse);
      expect(next.userText, 'Suite');
      expect(next.rememberedBefore, ['Première']);
      expect(next.resumesPastConversation, isTrue);
      expect(last.conversationNumber, next.conversationNumber);
      expect(last.rememberedBefore, ['Première', 'Suite']);
      expect(last.resumesPastConversation, isFalse);
      expect(inAssistant('Réponse à Première'), findsOneWidget);
      expect(inAssistant('Réponse à Fin'), findsOneWidget);
    });

    testWidgets('remet le modèle de la conversation, sans en commencer une '
        'autre', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Avec Opus');
      await tester.tap(find.byTooltip('Modèle'));
      await tester.pumpAndSettle();
      await tester.tap(inPanel('Claude Sonnet 5.5'));
      await tester.pumpAndSettle();
      await askAndWait(tester, 'Avec Sonnet');

      await reopen(tester, 'Avec Opus');

      expect(inAssistant('Réponse à Avec Opus'), findsOneWidget);
      expect(inAssistant('Claude Opus 5.5'), findsOneWidget);
      await askAndWait(tester, 'Encore Opus');
      expect(engine.turns.last.model, ScriptedAssistantEngine.opus);
      expect(engine.turns.last.rememberedBefore, ['Avec Opus']);
    });

    testWidgets('choisir la conversation déjà à l\'écran la laisse telle '
        'quelle', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Première');

      await reopen(tester, 'Première');
      await askAndWait(tester, 'Suite');

      expect(engine.turns.map((turn) => turn.conversationNumber), [1, 1]);
      expect(engine.turns.last.resumesPastConversation, isFalse);
    });

    testWidgets('dans une nouvelle session, l\'historique est toujours là et '
        'la conversation reprend', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Première');

      await openInANewSession(tester);
      expect(inAssistant('Réponse à Première'), findsNothing);
      await reopen(tester, 'Première');
      expect(inAssistant('Réponse à Première'), findsOneWidget);

      await askAndWait(tester, 'Suite');
      expect(engine.turns.last.rememberedBefore, ['Première']);
      expect(engine.turns.last.resumesPastConversation, isTrue);
    });

    testWidgets('un modèle qui n\'est plus proposé : la conversation se relit, '
        'et continue sans mémoire avec le modèle choisi', (tester) async {
      await book.store.assistantConversations.saveConversation(
        SavedAssistantConversation(
          summary: AssistantConversationSummary(
            id: const AssistantConversationId('ancienne'),
            title: 'Avec un ancien modèle',
            lastMessageAt: DateTime(2026, 3, 14, 9, 5),
            modelId: 'claude-ancien',
          ),
          transcript: encodeChatTranscript(const [
            UserMessage('Avec un ancien modèle'),
            AssistantReply(parts: [ReplyText('C\'était moi.')]),
          ]),
          modelMemory: '["Avec un ancien modèle"]',
        ),
      );
      await open(tester);

      await openHistory(tester);
      expect(inPanel('14 mars · claude-ancien'), findsOneWidget);
      await tester.tap(inPanel('Avec un ancien modèle'));
      await tester.pumpAndSettle();
      expect(inAssistant('C\'était moi.'), findsOneWidget);

      await askAndWait(tester, 'Suite');
      expect(engine.turns.single.model, ScriptedAssistantEngine.opus);
      expect(engine.turns.single.rememberedBefore, isEmpty);
      expect(engine.turns.single.resumesPastConversation, isFalse);
      expect((await saved()).single.modelId, ScriptedAssistantEngine.opus.id);
    });
  });

  group('réponse interrompue', () {
    testWidgets('quitter une conversation pendant sa réponse garde ce qui en '
        'était écrit, sans que le modèle s\'en souvienne', (tester) async {
      final neverEnds = Completer<void>();
      engine.reply = (turn) async* {
        yield AssistantTextDelta('Début de réponse à ${turn.userText}');
        if (turn.userText == 'Longue demande') await neverEnds.future;
      };
      await open(tester);
      await ask(tester, 'Longue demande');
      await pumpUntilFound(
        tester,
        inAssistant('Début de réponse à Longue demande'),
      );

      await startNewConversation(tester);
      expect((await saved()).single.title, 'Longue demande');

      await reopen(tester, 'Longue demande');
      expect(inAssistant('Début de réponse à Longue demande'), findsOneWidget);
      expect(inAssistant('L\'assistant réfléchit…'), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);

      await askAndWait(tester, 'Suite');
      expect(engine.turns.last.rememberedBefore, isEmpty);
    });

    testWidgets('ouvrir une autre conversation pendant une réponse arrête '
        'celle-ci et garde les deux', (tester) async {
      final neverEnds = Completer<void>();
      engine.reply = (turn) async* {
        yield AssistantTextDelta('Réponse à ${turn.userText}');
        if (turn.userText == 'Seconde') await neverEnds.future;
      };
      await open(tester);
      await askAndWait(tester, 'Première');
      await startNewConversation(tester);
      await ask(tester, 'Seconde');
      await pumpUntilFound(tester, inAssistant('Réponse à Seconde'));

      await reopen(tester, 'Première');

      expect(inAssistant('Réponse à Première'), findsOneWidget);
      expect(inAssistant('Réponse à Seconde'), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);
      expect((await saved()).map((conversation) => conversation.title), [
        'Seconde',
        'Première',
      ]);
    });
  });

  group('réponse qui ne va pas à son terme', () {
    testWidgets('une réponse arrêtée entre dans l\'historique avec ce qui '
        'en était écrit', (tester) async {
      final neverEnds = Completer<void>();
      engine.reply = (turn) async* {
        yield const AssistantTextDelta('Je commence.');
        await neverEnds.future;
      };
      await open(tester);
      await ask(tester, 'Vas-y');
      await pumpUntilFound(tester, inAssistant('Je commence.'));

      await tester.tap(find.byTooltip('Arrêter la réponse'));
      await tester.pumpAndSettle();

      expect((await saved()).single.title, 'Vas-y');
      await startNewConversation(tester);
      await reopen(tester, 'Vas-y');
      expect(inAssistant('Je commence.'), findsOneWidget);
    });

    testWidgets('une réponse en échec entre dans l\'historique avec son '
        'message d\'erreur', (tester) async {
      engine.reply = (turn) async* {
        yield const AssistantTextDelta('Je commence.');
        throw const AssistantFailure(AssistantFailureKind.overloaded);
      };
      await open(tester);
      await askAndWait(tester, 'Vas-y');
      final failureMessage = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byType(AssistantPanel),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data)
          .whereType<String>()
          .toList();

      await startNewConversation(tester);
      await reopen(tester, 'Vas-y');

      expect(inAssistant('Je commence.'), findsOneWidget);
      expect(
        tester
            .widgetList<Text>(
              find.descendant(
                of: find.byType(AssistantPanel),
                matching: find.byType(Text),
              ),
            )
            .map((text) => text.data)
            .whereType<String>()
            .toList(),
        failureMessage,
      );
    });
  });

  group('supprimer', () {
    /// The bin on the line of the conversation named [title].
    Finder deleteButtonOf(String title) => find.descendant(
      of: find
          .ancestor(of: inPanel(title), matching: find.byType(Material))
          .first,
      matching: find.byTooltip('Supprimer la conversation'),
    );

    Future<void> askToDelete(WidgetTester tester, String title) async {
      await tester.tap(deleteButtonOf(title));
      await tester.pumpAndSettle();
    }

    Future<void> answer(WidgetTester tester, String buttonLabel) async {
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(buttonLabel),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<List<String>> savedTitles() async => [
      for (final conversation in await saved()) conversation.title,
    ];

    /// Two conversations; the second one is on screen.
    Future<void> openWithTwoConversations(WidgetTester tester) async {
      await open(tester);
      await askAndWait(tester, 'Première');
      await startNewConversation(tester);
      await askAndWait(tester, 'Seconde');
    }

    testWidgets('demande confirmation en annonçant que c\'est définitif, et '
        'ne supprime rien avant la réponse', (tester) async {
      await openWithTwoConversations(tester);
      await openHistory(tester);

      await askToDelete(tester, 'Première');

      expect(
        find.text('Supprimer la conversation « Première » ?'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Elle disparaîtra de l\'historique et ne pourra plus être reprise. '
          'Ctrl+Z ne la fera pas revenir : seul le classeur s\'annule.',
        ),
        findsOneWidget,
      );
      expect(await savedTitles(), ['Seconde', 'Première']);
    });

    testWidgets('« Annuler » la garde, et la liste reste ouverte', (
      tester,
    ) async {
      await openWithTwoConversations(tester);
      await openHistory(tester);
      await askToDelete(tester, 'Première');

      await answer(tester, 'Annuler');

      expect(find.byType(AlertDialog), findsNothing);
      expect(inPanel('Première'), findsOneWidget);
      expect(await savedTitles(), ['Seconde', 'Première']);
    });

    testWidgets('« Supprimer » la retire de la liste et de ce qui est gardé ; '
        'la liste reste ouverte pour en supprimer d\'autres', (tester) async {
      await openWithTwoConversations(tester);
      await openHistory(tester);
      await askToDelete(tester, 'Première');

      await answer(tester, 'Supprimer');

      expect(inPanel('Première'), findsNothing);
      expect(inPanel('Seconde'), findsOneWidget);
      expect(await savedTitles(), ['Seconde']);

      await askToDelete(tester, 'Seconde');
      await answer(tester, 'Supprimer');
      expect(inPanel('Aucune conversation pour l\'instant.'), findsOneWidget);
      expect(await saved(), isEmpty);
    });

    testWidgets('supprimer une autre conversation laisse celle à l\'écran se '
        'poursuivre', (tester) async {
      await openWithTwoConversations(tester);
      await openHistory(tester);
      await askToDelete(tester, 'Première');
      await answer(tester, 'Supprimer');
      await closePanel(tester);

      expect(inAssistant('Réponse à Seconde'), findsOneWidget);
      await askAndWait(tester, 'Suite');
      expect(engine.turns.last.conversationNumber, 2);
      expect(engine.turns.last.rememberedBefore, ['Seconde']);
    });

    testWidgets('supprimer la conversation à l\'écran repart sur une '
        'nouvelle conversation, sans souvenir', (tester) async {
      await openWithTwoConversations(tester);
      await openHistory(tester);
      await askToDelete(tester, 'Seconde');
      await answer(tester, 'Supprimer');
      await closePanel(tester);

      expect(inAssistant('Réponse à Seconde'), findsNothing);
      expect(
        inAssistant('De quoi est constitué ce classeur ?'),
        findsOneWidget,
      );
      await askAndWait(tester, 'Autre chose');
      expect(engine.turns.last.conversationNumber, 3);
      expect(engine.turns.last.rememberedBefore, isEmpty);
      expect(await savedTitles(), ['Autre chose', 'Première']);
    });

    testWidgets('supprimée pendant sa réponse, la conversation à l\'écran '
        's\'arrête et ne revient pas dans l\'historique', (tester) async {
      final mayGoOn = Completer<void>();
      engine.reply = (turn) async* {
        yield AssistantTextDelta('Réponse à ${turn.userText}');
        if (turn.userText == 'Suite') {
          await mayGoOn.future;
          yield const AssistantTextDelta(' Et je continue.');
        }
      };
      await open(tester);
      await askAndWait(tester, 'Première');
      await ask(tester, 'Suite');
      await pumpUntilFound(tester, inAssistant('Réponse à Suite'));

      await openHistory(tester);
      await askToDelete(tester, 'Première');
      await answer(tester, 'Supprimer');
      mayGoOn.complete();
      await tester.pumpAndSettle();

      expect(await saved(), isEmpty);
      expect(find.textContaining('Et je continue'), findsNothing);
      expect(find.byTooltip('Envoyer'), findsOneWidget);
    });

    testWidgets('une conversation supprimée ne revient pas dans une nouvelle '
        'session', (tester) async {
      await openWithTwoConversations(tester);
      await openHistory(tester);
      await askToDelete(tester, 'Première');
      await answer(tester, 'Supprimer');

      await openInANewSession(tester);
      await openHistory(tester);

      expect(inPanel('Première'), findsNothing);
      expect(inPanel('Seconde'), findsOneWidget);
    });

    testWidgets('un long titre est abrégé dans la question', (tester) async {
      await open(tester);
      await askAndWait(
        tester,
        'Ajoute une colonne Statut de type catégorie à cette feuille, puis '
        'trie les lignes par échéance.',
      );
      await openHistory(tester);

      await tester.tap(find.byTooltip('Supprimer la conversation'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Supprimer la conversation « Ajoute une colonne Statut de type '
          'catégorie à cette feuille,… » ?',
        ),
        findsOneWidget,
      );
    });
  });

  group('transcription', () {
    test('ce que le panneau montrait se relit à l\'identique', () {
      const entries = [
        UserMessage('Trie par échéance,\npuis filtre.'),
        AssistantReply(
          parts: [
            ReplyToolCall('Tri des lignes', ToolCallStatus.succeeded),
            ReplyToolCall('Filtrage des lignes', ToolCallStatus.failed),
            ReplyToolCall(
              'Suppression d\'une colonne',
              ToolCallStatus.declined,
            ),
            ReplyText('C\'est trié, mais pas filtré.'),
          ],
        ),
        UserMessage('Encore'),
        AssistantReply(
          parts: [ReplyText('Je commence')],
          failure: AssistantFailure(
            AssistantFailureKind.rateLimited,
            detail: 'Too many requests',
          ),
        ),
      ];

      final read = decodeChatTranscript(encodeChatTranscript(entries));

      expect(read, hasLength(4));
      expect((read[0] as UserMessage).text, 'Trie par échéance,\npuis filtre.');
      final reply = read[1] as AssistantReply;
      expect(reply.isInProgress, isFalse);
      expect(
        [
          for (final part in reply.parts)
            switch (part) {
              ReplyToolCall(:final activityLabel, :final status) =>
                '$activityLabel : ${status.name}',
              ReplyText(:final text) => text,
            },
        ],
        [
          'Tri des lignes : succeeded',
          'Filtrage des lignes : failed',
          'Suppression d\'une colonne : declined',
          'C\'est trié, mais pas filtré.',
        ],
      );
      final failed = read[3] as AssistantReply;
      expect((failed.parts.single as ReplyText).text, 'Je commence');
      expect(failed.failure?.kind, AssistantFailureKind.rateLimited);
      expect(failed.failure?.detail, 'Too many requests');
    });

    test('ce que la réponse a consommé, son effort et son arrêt se relisent à '
        'l\'identique', () {
      final requests = [
        AssistantRequestUsage(
          const AssistantTokenUsage(
            uncachedInputTokens: 3,
            cacheWriteTokens: 7000,
            outputTokens: 40,
            thinkingTokens: 12,
          ),
          isComplete: true,
          cacheExpiresAt: DateTime(2026, 12, 1, 14, 5, 6, 789),
        ),
        const AssistantRequestUsage(
          AssistantTokenUsage(cacheReadTokens: 7003, outputTokens: 1),
          isComplete: false,
        ),
      ];

      final read = decodeChatTranscript(
        encodeChatTranscript([
          const UserMessage('Vas-y'),
          AssistantReply(
            parts: const [ReplyText('Je commence')],
            requests: requests,
            effort: AssistantEffort.veryHigh,
            wasStopped: true,
          ),
          const AssistantReply(parts: [ReplyText('Sans décompte')]),
        ]),
      );

      final stopped = read[1] as AssistantReply;
      expect(stopped.requests, requests);
      expect(stopped.effort, AssistantEffort.veryHigh);
      expect(stopped.wasStopped, isTrue);
      final uncounted = read[2] as AssistantReply;
      expect(uncounted.requests, isEmpty);
      expect(uncounted.effort, isNull);
      expect(uncounted.wasStopped, isFalse);
    });

    test('une réponse enregistrée avant le décompte se relit sans '
        'consommation', () {
      final read = decodeChatTranscript('[{"reply": [{"text": "Salut"}]}]');

      final reply = read.single as AssistantReply;
      expect(reply.requests, isEmpty);
      expect(reply.tokens, const AssistantTokenUsage());
      expect(AssistantChatState(entries: read).cache, isNull);
    });

    test('une consommation illisible est laissée de côté, pas la réponse', () {
      const readable =
          '{"uncached_input": 1, "cache_write": 2, "cache_read": 3, '
          '"output": 4, "complete": true, "cache_expires_at": "demain", '
          '"thinking": "?"}';

      final read = decodeChatTranscript(
        '[{"reply": [{"text": "Salut"}], "effort": "inconnu", '
        '"stopped": "oui", '
        '"requests": [1, {"output": 5}, $readable]}, '
        '{"reply": [], "requests": "?"}]',
      );

      final reply = read.first as AssistantReply;
      expect((reply.parts.single as ReplyText).text, 'Salut');
      expect(reply.requests, const [
        AssistantRequestUsage(
          AssistantTokenUsage(
            uncachedInputTokens: 1,
            cacheWriteTokens: 2,
            cacheReadTokens: 3,
            outputTokens: 4,
          ),
          isComplete: true,
        ),
      ]);
      expect(reply.effort, isNull);
      expect(reply.wasStopped, isFalse);
      expect((read.last as AssistantReply).requests, isEmpty);
    });

    test('un outil encore en cours à l\'enregistrement se relit en échec', () {
      final read = decodeChatTranscript(
        encodeChatTranscript(const [
          AssistantReply(
            parts: [ReplyToolCall('Ajout de lignes', ToolCallStatus.running)],
            isInProgress: true,
          ),
        ]),
      );

      final reply = read.single as AssistantReply;
      expect(reply.isInProgress, isFalse);
      expect(
        (reply.parts.single as ReplyToolCall).status,
        ToolCallStatus.failed,
      );
    });

    test('ce qui est illisible est laissé de côté plutôt que refusé', () {
      expect(decodeChatTranscript('ceci n\'est pas du JSON'), isEmpty);
      expect(decodeChatTranscript('{"user": "pas une liste"}'), isEmpty);

      final read = decodeChatTranscript(
        '[{"user": "Bonjour"}, {"plus_tard": 1}, '
        '{"reply": [{"text": "Salut"}, {"image": "?"}, '
        '{"tool": "Outil", "status": "inconnu"}], '
        '"failure": {"kind": "inconnu", "detail": "?"}}]',
      );

      expect(read, hasLength(2));
      final reply = read[1] as AssistantReply;
      expect(reply.parts, hasLength(2));
      expect((reply.parts[1] as ReplyToolCall).status, ToolCallStatus.failed);
      expect(reply.failure?.kind, AssistantFailureKind.other);
    });
  });

  group('date d\'une conversation', () {
    final now = DateTime(2026, 12, 2, 10, 30);

    test('le jour même et la veille donnent l\'heure', () {
      expect(
        conversationDateLabel(DateTime(2026, 12, 2, 9, 5), now: now),
        'Aujourd\'hui, 9:05',
      );
      expect(
        conversationDateLabel(DateTime(2026, 12, 1, 23, 59), now: now),
        'Hier, 23:59',
      );
    });

    test('la veille d\'un premier du mois est bien hier', () {
      expect(
        conversationDateLabel(
          DateTime(2026, 11, 30, 18),
          now: DateTime(2026, 12, 1, 8),
        ),
        'Hier, 18:00',
      );
    });

    test('plus tôt dans l\'année : le jour et le mois', () {
      expect(
        conversationDateLabel(DateTime(2026, 11, 28, 14), now: now),
        '28 nov.',
      );
      expect(conversationDateLabel(DateTime(2026, 3, 1), now: now), '1 mars');
    });

    test('une autre année est précisée', () {
      expect(
        conversationDateLabel(DateTime(2025, 12, 3, 14), now: now),
        '3 déc. 2025',
      );
    });
  });
}
