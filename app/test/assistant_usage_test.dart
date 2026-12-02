import 'dart:async';
import 'dart:math' as math;

import 'package:excellium_app/app/theme.dart';
import 'package:excellium_app/features/assistant/api_key_store.dart';
import 'package:excellium_app/features/assistant/assistant_cache_timer.dart';
import 'package:excellium_app/features/assistant/assistant_chat.dart';
import 'package:excellium_app/features/assistant/chat_transcript.dart';
import 'package:excellium_app/shared/app_icons.dart';
import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_core/excellium_core.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'assistant_support.dart';
import 'support.dart';

/// What the panel says of the model's work, under the message field: its
/// effort, the cache of the conversation, and the tokens it consumed.
void main() {
  final noon = DateTime(2026, 12, 1, 12);

  late Workbook book;
  late ScriptedAssistantEngine engine;
  late DateTime now;

  setUp(() async {
    book = await Workbook.create();
    engine = ScriptedAssistantEngine();
    now = noon;
  });
  tearDown(() => book.store.close());

  /// On the "Tâches" sheet, with the panel open.
  Future<ProviderContainer> open(
    WidgetTester tester, {
    Size size = const Size(1600, 1000),
  }) async {
    final container = await pumpApp(
      tester,
      book.store,
      size: size,
      assistantEngine: engine,
      apiKeyStore: InMemoryApiKeyStore('sk-ant-api03-clef-de-test'),
      clock: () => now,
    );
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    await openAssistant(tester);
    return container;
  }

  /// As a user who closes the application and comes back to it.
  Future<void> openInANewSession(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await open(tester);
  }

  Future<void> reopen(WidgetTester tester, String title) async {
    await tester.tap(find.byTooltip('Historique des conversations'));
    await tester.pumpAndSettle();
    await tester.tap(inPanel(title));
    await tester.pumpAndSettle();
  }

  Future<void> startNewConversation(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Nouvelle conversation'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseModel(WidgetTester tester, AssistantModel model) async {
    await tester.tap(find.byTooltip('Modèle'));
    await tester.pumpAndSettle();
    await tester.tap(inPanel(model.label));
    await tester.pumpAndSettle();
  }

  Future<void> toggleEffortMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Effort'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseEffort(WidgetTester tester, String label) async {
    await toggleEffortMenu(tester);
    await tester.tap(inPanel(label));
    await tester.pumpAndSettle();
  }

  final tokenButton = find.byTooltip('Tokens utilisés par la conversation');

  const panelKey = Key('popover-panel');

  /// The panels opened from a panel are its descendants.
  Element? nearestPanelOf(Element element) {
    Element? nearest;
    element.visitAncestorElements((ancestor) {
      if (ancestor.widget.key == panelKey) nearest = ancestor;
      return nearest == null;
    });
    return nearest;
  }

  Finder panelTitled(String title) => find.byElementPredicate(
    (element) =>
        element.widget.key == panelKey &&
        find
            .text(title)
            .evaluate()
            .any((text) => nearestPanelOf(text) == element),
  );
  final totalsPanel = panelTitled('TOKENS DE LA CONVERSATION');
  final detailPanel = panelTitled('DÉTAIL PAR RÉPONSE');

  Future<void> toggleTokenPanel(WidgetTester tester) async {
    await tester.tap(tokenButton);
    await tester.pumpAndSettle();
  }

  /// Numbers are grouped with a space that does not break, unlike those typed
  /// in the tests.
  String withPlainSpaces(String text) =>
      text.replaceAll(RegExp('[\u00a0\u202f]'), ' ');

  String shownOn(WidgetTester tester, Finder button) => withPlainSpaces(
    tester
        .widget<Text>(find.descendant(of: button, matching: find.byType(Text)))
        .data!,
  );

  /// What a request consumed, as the engine tells it.
  AssistantUsageUpdated usage(
    int requestIndex, {
    int input = 0,
    int written = 0,
    int read = 0,
    int output = 0,
    int? thinking,
    bool isComplete = true,
    DateTime? cacheExpiresAt,
  }) => AssistantUsageUpdated(
    requestIndex,
    AssistantRequestUsage(
      AssistantTokenUsage(
        uncachedInputTokens: input,
        cacheWriteTokens: written,
        cacheReadTokens: read,
        outputTokens: output,
        thinkingTokens: thinking,
      ),
      isComplete: isComplete,
      cacheExpiresAt: cacheExpiresAt,
    ),
  );

  group('effort', () {
    testWidgets('chaque modèle commence sur son effort par défaut, annoncé '
        'dans le menu', (tester) async {
      await open(tester);
      expect(shownOn(tester, find.byTooltip('Effort')), 'Effort : moyen');

      await toggleEffortMenu(tester);
      for (final label in [
        'Faible',
        'Moyen (par défaut)',
        'Élevé',
        'Très élevé',
        'Maximal',
      ]) {
        expect(inPanel(label), findsOneWidget, reason: label);
      }
      await toggleEffortMenu(tester);

      await chooseModel(tester, ScriptedAssistantEngine.sonnet);
      expect(shownOn(tester, find.byTooltip('Effort')), 'Effort : élevé');
      await toggleEffortMenu(tester);
      expect(inPanel('Moyen'), findsOneWidget);
      expect(inPanel('Élevé (par défaut)'), findsOneWidget);
    });

    testWidgets('sans y toucher, le message part avec l\'effort par '
        'défaut', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Bonjour');

      expect(engine.turns.single.effort, AssistantEffort.medium);
    });

    for (final (label, effort) in [
      ('Faible', AssistantEffort.low),
      ('Élevé', AssistantEffort.high),
      ('Très élevé', AssistantEffort.veryHigh),
      ('Maximal', AssistantEffort.maximum),
    ]) {
      testWidgets('« $label » accompagne les messages suivants', (
        tester,
      ) async {
        await open(tester);
        await chooseEffort(tester, label);
        expect(
          shownOn(tester, find.byTooltip('Effort')),
          'Effort : ${label.toLowerCase()}',
        );
        expect(find.byKey(const Key('popover-panel')), findsNothing);

        await askAndWait(tester, 'Un');
        await askAndWait(tester, 'Deux');

        expect(engine.turns.map((turn) => turn.effort), [effort, effort]);
      });
    }

    testWidgets('en changer garde la même conversation', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      await chooseEffort(tester, 'Faible');
      await askAndWait(tester, 'Deux');

      expect(engine.conversationCount, 1);
      expect(engine.turns.map((turn) => turn.effort), [
        AssistantEffort.medium,
        AssistantEffort.low,
      ]);
      expect(inAssistant('Un'), findsOneWidget);
    });

    testWidgets('en changer pendant une réponse ne vaut que pour le message '
        'suivant', (tester) async {
      final mayEnd = Completer<void>();
      engine.reply = (turn) async* {
        yield const AssistantTextDelta('Je commence.');
        if (turn.userText == 'Un') await mayEnd.future;
      };
      await open(tester);
      await ask(tester, 'Un');
      await pumpUntilFound(tester, inAssistant('Je commence.'));
      await tester.tap(find.byTooltip('Effort'));
      await tester.pump();
      await tester.tap(inPanel('Maximal'));
      await tester.pump();
      mayEnd.complete();
      await tester.pumpAndSettle();
      await askAndWait(tester, 'Deux');

      expect(engine.turns.map((turn) => turn.effort), [
        AssistantEffort.medium,
        AssistantEffort.maximum,
      ]);
    });

    testWidgets('changer de modèle revient à l\'effort par défaut du nouveau '
        'modèle', (tester) async {
      await open(tester);
      await chooseEffort(tester, 'Maximal');
      await chooseModel(tester, ScriptedAssistantEngine.sonnet);
      await askAndWait(tester, 'Bonjour');

      expect(engine.turns.single.effort, AssistantEffort.high);
    });

    testWidgets('une nouvelle conversation garde l\'effort choisi', (
      tester,
    ) async {
      await open(tester);
      await chooseEffort(tester, 'Faible');
      await askAndWait(tester, 'Un');
      await startNewConversation(tester);
      await askAndWait(tester, 'Deux');

      expect(engine.turns.last.effort, AssistantEffort.low);
    });

    group('dans une nouvelle session', () {
      String shownModel(WidgetTester tester) =>
          shownOn(tester, find.byTooltip('Modèle'));
      String shownEffort(WidgetTester tester) =>
          shownOn(tester, find.byTooltip('Effort'));

      testWidgets('l\'assistant reprend le dernier modèle et le dernier effort '
          'choisis, et le message suivant part avec', (tester) async {
        await open(tester);
        await chooseModel(tester, ScriptedAssistantEngine.sonnet);
        await chooseEffort(tester, 'Faible');

        await openInANewSession(tester);
        expect(shownModel(tester), 'Claude Sonnet 5.5');
        expect(shownEffort(tester), 'Effort : faible');
        await askAndWait(tester, 'Bonjour');

        expect(engine.turns.single.model, ScriptedAssistantEngine.sonnet);
        expect(engine.turns.single.effort, AssistantEffort.low);
      });

      testWidgets('un modèle choisi de nouveau repart de son effort par '
          'défaut, comme tout autre', (tester) async {
        await open(tester);
        await chooseModel(tester, ScriptedAssistantEngine.sonnet);
        await chooseEffort(tester, 'Faible');
        await chooseModel(tester, ScriptedAssistantEngine.opus);
        expect(shownEffort(tester), 'Effort : moyen');
        await chooseModel(tester, ScriptedAssistantEngine.sonnet);
        expect(shownEffort(tester), 'Effort : élevé');

        await openInANewSession(tester);
        expect(shownModel(tester), 'Claude Sonnet 5.5');
        expect(shownEffort(tester), 'Effort : élevé');
      });

      testWidgets('rouvrir une conversation en fait le dernier choix', (
        tester,
      ) async {
        await open(tester);
        await chooseModel(tester, ScriptedAssistantEngine.sonnet);
        await chooseEffort(tester, 'Faible');
        await askAndWait(tester, 'Avec Sonnet');
        await chooseModel(tester, ScriptedAssistantEngine.opus);
        await chooseEffort(tester, 'Très élevé');
        await reopen(tester, 'Avec Sonnet');

        await openInANewSession(tester);
        expect(shownModel(tester), 'Claude Sonnet 5.5');
        expect(shownEffort(tester), 'Effort : faible');
      });

      testWidgets('un modèle qui n\'est plus proposé laisse place au modèle '
          'par défaut', (tester) async {
        await book.store.assistantChoice.saveChoice(
          const AssistantChoice(modelId: 'claude-ancien', effort: 'low'),
        );
        await open(tester);

        expect(shownModel(tester), 'Claude Opus 5.5');
        expect(shownEffort(tester), 'Effort : moyen');
      });

      testWidgets('un effort que le modèle ne propose plus laisse place à son '
          'effort par défaut', (tester) async {
        engine.models = const [
          ScriptedAssistantEngine.opus,
          AssistantModel(
            id: 'sonnet',
            label: 'Claude Sonnet 5.5',
            efforts: [
              AssistantEffort.low,
              AssistantEffort.medium,
              AssistantEffort.high,
              AssistantEffort.veryHigh,
            ],
            defaultEffort: AssistantEffort.high,
          ),
        ];
        await book.store.assistantChoice.saveChoice(
          const AssistantChoice(modelId: 'sonnet', effort: 'maximum'),
        );
        await open(tester);

        expect(shownModel(tester), 'Claude Sonnet 5.5');
        expect(shownEffort(tester), 'Effort : élevé');
      });
    });

    group('rouvrir une conversation', () {
      String shownEffort(WidgetTester tester) =>
          shownOn(tester, find.byTooltip('Effort'));

      /// As saved by a past session.
      Future<void> save(
        String title, {
        required AssistantReply reply,
        String modelId = 'opus',
      }) => book.store.assistantConversations.saveConversation(
        SavedAssistantConversation(
          summary: AssistantConversationSummary(
            id: AssistantConversationId(title),
            title: title,
            lastMessageAt: noon,
            modelId: modelId,
          ),
          transcript: encodeChatTranscript([UserMessage(title), reply]),
          modelMemory: '[]',
        ),
      );

      testWidgets('rétablit l\'effort de son dernier message, et le suivant '
          'part avec', (tester) async {
        await open(tester);
        await chooseEffort(tester, 'Faible');
        await askAndWait(tester, 'Un');
        await chooseEffort(tester, 'Maximal');
        await askAndWait(tester, 'Deux');
        await startNewConversation(tester);
        await chooseEffort(tester, 'Élevé');
        await askAndWait(tester, 'Ailleurs');

        await reopen(tester, 'Un');
        expect(shownEffort(tester), 'Effort : maximal');
        await askAndWait(tester, 'Trois');
        expect(engine.turns.last.effort, AssistantEffort.maximum);

        await reopen(tester, 'Ailleurs');
        expect(shownEffort(tester), 'Effort : élevé');
      });

      testWidgets('dans une nouvelle session aussi, ce qui garde son cache', (
        tester,
      ) async {
        engine.reply = (turn) => Stream.value(
          usage(
            0,
            written: 7000,
            cacheExpiresAt: noon.add(const Duration(minutes: 4, seconds: 30)),
          ),
        );
        await open(tester);
        await chooseEffort(tester, 'Maximal');
        await askAndWait(tester, 'Un');
        await startNewConversation(tester);
        await chooseEffort(tester, 'Faible');

        await openInANewSession(tester);
        expect(shownEffort(tester), 'Effort : faible');
        await reopen(tester, 'Un');

        expect(shownEffort(tester), 'Effort : maximal');
        expect(
          find.descendant(
            of: find.byType(AssistantCacheTimer),
            matching: find.text('4m'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('rétablit l\'effort avec le modèle, même différents tous les '
          'deux de ce qui est choisi', (tester) async {
        await open(tester);
        await chooseModel(tester, ScriptedAssistantEngine.sonnet);
        await chooseEffort(tester, 'Faible');
        await askAndWait(tester, 'Avec Sonnet');
        await chooseModel(tester, ScriptedAssistantEngine.opus);
        await chooseEffort(tester, 'Très élevé');

        await reopen(tester, 'Avec Sonnet');
        expect(shownOn(tester, find.byTooltip('Modèle')), 'Claude Sonnet 5.5');
        expect(shownEffort(tester), 'Effort : faible');
        await askAndWait(tester, 'Suite');

        expect(engine.turns.last.model, ScriptedAssistantEngine.sonnet);
        expect(engine.turns.last.effort, AssistantEffort.low);
      });

      testWidgets('une réponse en échec compte : c\'est le dernier effort '
          'choisi', (tester) async {
        engine.reply = (turn) => turn.userText == 'Un'
            ? const Stream.empty()
            : Stream.error(
                const AssistantFailure(AssistantFailureKind.unreachable),
              );
        await open(tester);
        await askAndWait(tester, 'Un');
        await chooseEffort(tester, 'Faible');
        await askAndWait(tester, 'Deux');
        await startNewConversation(tester);
        await chooseEffort(tester, 'Maximal');

        await reopen(tester, 'Un');

        expect(shownEffort(tester), 'Effort : faible');
      });

      testWidgets('sans effort enregistré, celui qui est choisi reste', (
        tester,
      ) async {
        await save(
          'Ancienne',
          reply: const AssistantReply(parts: [ReplyText('Bonjour.')]),
        );
        await open(tester);
        await chooseEffort(tester, 'Faible');

        await reopen(tester, 'Ancienne');

        expect(shownEffort(tester), 'Effort : faible');
      });

      testWidgets('un effort que le modèle ne propose plus laisse celui qui '
          'est choisi', (tester) async {
        engine.models = const [
          AssistantModel(
            id: 'opus',
            label: 'Claude Opus 5.5',
            efforts: [AssistantEffort.low, AssistantEffort.medium],
            defaultEffort: AssistantEffort.medium,
          ),
        ];
        await save(
          'Ancienne',
          reply: const AssistantReply(effort: AssistantEffort.maximum),
        );
        await open(tester);

        await reopen(tester, 'Ancienne');

        expect(shownEffort(tester), 'Effort : moyen');
      });

      testWidgets('un modèle qui n\'est plus proposé laisse le modèle et '
          'l\'effort choisis', (tester) async {
        await save(
          'Ancienne',
          modelId: 'claude-ancien',
          reply: const AssistantReply(effort: AssistantEffort.maximum),
        );
        await open(tester);
        await chooseEffort(tester, 'Faible');

        await reopen(tester, 'Ancienne');

        expect(shownEffort(tester), 'Effort : faible');
      });

      testWidgets('choisir celle déjà à l\'écran ne touche pas à l\'effort', (
        tester,
      ) async {
        await open(tester);
        await askAndWait(tester, 'Un');
        await chooseEffort(tester, 'Maximal');

        await tester.tap(find.byTooltip('Historique des conversations'));
        await tester.pumpAndSettle();
        await tester.tap(inPanel('Un'));
        await tester.pumpAndSettle();

        expect(shownEffort(tester), 'Effort : maximal');
      });
    });

    testWidgets('un modèle dont l\'effort ne se règle pas n\'a pas de bouton, '
        'et décide seul', (tester) async {
      engine.models = const [AssistantModel(id: 'simple', label: 'Simple')];
      await open(tester);
      expect(find.byTooltip('Effort'), findsNothing);
      expect(tokenButton, findsOneWidget);

      await askAndWait(tester, 'Bonjour');
      expect(engine.turns.single.effort, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('le menu prévient du coût d\'un changement, seulement une fois '
        'la conversation commencée', (tester) async {
      const warning =
          'En cours de conversation, changer d\'effort fait relire '
          'l\'historique hors cache au prochain message.';
      await open(tester);
      await toggleEffortMenu(tester);
      expect(inPanel(warning), findsNothing);
      await toggleEffortMenu(tester);

      await askAndWait(tester, 'Bonjour');
      await toggleEffortMenu(tester);
      expect(inPanel(warning), findsOneWidget);
    });
  });

  group('tokens', () {
    /// The lines of [panel], from top to bottom, each from left to right.
    List<String> panelLines(WidgetTester tester, Finder panel) {
      final panelElement = panel.evaluate().single;
      final texts = find
          .descendant(of: panel, matching: find.byType(Text))
          .evaluate()
          .where((text) => nearestPanelOf(text) == panelElement);
      final lines = <double, List<(double, String)>>{};
      for (final element in texts) {
        final box = element.renderObject! as RenderBox;
        final center = box.localToGlobal(box.size.center(Offset.zero));
        final line = lines.keys
            .where((y) => (y - center.dy).abs() < 4)
            .firstOrNull;
        final text = element.widget as Text;
        (lines[line ?? center.dy] ??= []).add((
          center.dx,
          withPlainSpaces(text.data ?? text.textSpan!.toPlainText()),
        ));
      }
      final sorted = lines.entries.toList()
        ..sort((one, other) => one.key.compareTo(other.key));
      return [
        for (final MapEntry(value: cells) in sorted)
          (cells..sort((one, other) => one.$1.compareTo(other.$1)))
              .map((cell) => cell.$2)
              .join(' | '),
      ];
    }

    const tableHeader = 'Requête | Hors cache | Écrit | Lu | Sortie | Total';

    final detailButton = inPanel('Détail par réponse');

    Future<void> toggleDetail(WidgetTester tester) async {
      await tester.tap(detailButton);
      await tester.pumpAndSettle();
    }

    testWidgets('rien de compté avant la première réponse', (tester) async {
      await open(tester);
      expect(shownOn(tester, tokenButton), '0 token');

      await toggleTokenPanel(tester);
      expect(panelLines(tester, totalsPanel), [
        'TOKENS DE LA CONVERSATION',
        'Aucun token compté pour l\'instant.',
      ]);
    });

    testWidgets('le panneau donne les totaux de la conversation ; le détail de '
        'chaque requête de chaque réponse s\'ouvre sur sa gauche', (
      tester,
    ) async {
      engine.reply = (turn) => Stream.fromIterable([
        if (turn.userText == 'Un') ...[
          usage(0, input: 3, written: 7000, output: 40, thinking: 10),
          usage(1, input: 4, written: 800, read: 7003, output: 60, thinking: 5),
        ] else
          usage(0, input: 5, written: 100, read: 7807, output: 20),
      ]);
      await open(tester);
      await askAndWait(tester, 'Un');
      await askAndWait(tester, 'Deux\n  lignes');
      expect(shownOn(tester, tokenButton), '22 k tokens');

      await toggleTokenPanel(tester);
      expect(panelLines(tester, totalsPanel), [
        'TOKENS DE LA CONVERSATION',
        'Entrée | 22 722',
        'hors cache | 12',
        'écrite dans le cache | 7 900',
        'lue dans le cache | 14 810 (65 %)',
        'Sortie | 120',
        'dont réflexion | 15',
        'Total (3 requêtes) | 22 842',
        'Détail par réponse',
      ]);
      expect(detailPanel, findsNothing);

      await toggleDetail(tester);
      final totals = tester.getRect(totalsPanel);
      final detail = tester.getRect(detailPanel);
      expect(detail.right, moreOrLessEquals(totals.left - 4));
      expect(detail.bottom, moreOrLessEquals(totals.bottom));
      expect(panelLines(tester, detailPanel), [
        'DÉTAIL PAR RÉPONSE',
        '1. Un',
        tableHeader,
        '1 | 3 | 7 000 | 0 | 40 | 7 043',
        '2 | 4 | 800 | 7 003 | 60 | 7 867',
        'Total | 7 | 7 800 | 7 003 | 100 | 14 910',
        '2. Deux lignes',
        tableHeader,
        '1 | 5 | 100 | 7 807 | 20 | 7 932',
      ]);

      await toggleDetail(tester);
      expect(detailPanel, findsNothing);
      expect(totalsPanel, findsOneWidget);
    });

    testWidgets('Échap ferme le détail, puis les totaux', (tester) async {
      engine.reply = (turn) => Stream.value(usage(0, input: 3, output: 40));
      await open(tester);
      await askAndWait(tester, 'Un');
      await toggleTokenPanel(tester);
      await toggleDetail(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(detailPanel, findsNothing);
      expect(totalsPanel, findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(totalsPanel, findsNothing);
    });

    testWidgets('sans réflexion annoncée par le fournisseur, elle n\'est pas '
        'montrée à zéro', (tester) async {
      engine.reply = (turn) => Stream.value(usage(0, input: 3, output: 40));
      await open(tester);
      await askAndWait(tester, 'Un');
      await toggleTokenPanel(tester);

      expect(inPanel('dont réflexion'), findsNothing);
      expect(inPanel('Total (1 requête)'), findsOneWidget);
    });

    testWidgets('une requête en cours est mise à jour sur place, panneau '
        'ouvert', (tester) async {
      final mayEnd = Completer<void>();
      engine.reply = (turn) async* {
        yield usage(0, input: 1000, output: 1, isComplete: false);
        await mayEnd.future;
        yield usage(0, input: 1000, output: 50);
      };
      await open(tester);
      await ask(tester, 'Un');
      await tester.pump();
      await tester.tap(tokenButton);
      await tester.pump();
      await tester.tap(detailButton);
      await tester.pump();
      expect(inPanel('Total (1 requête)'), findsOneWidget);
      expect(
        panelLines(tester, detailPanel),
        contains('1 | 1 000 | 0 | 0 | ≥ 1 | ≥ 1 001'),
      );
      expect(
        inPanel(
          '≥ : requête en cours ou interrompue, dont la sortie n\'est pas '
          'entièrement comptée.',
        ),
        findsOneWidget,
      );

      mayEnd.complete();
      await tester.pumpAndSettle();
      expect(
        panelLines(tester, detailPanel),
        contains('1 | 1 000 | 0 | 0 | 50 | 1 050'),
      );
      expect(find.textContaining('≥'), findsNothing);
      expect(shownOn(tester, tokenButton), '1 050 tokens');
    });

    testWidgets('une réponse arrêtée garde son décompte, marqué « ≥ »', (
      tester,
    ) async {
      final neverEnds = Completer<void>();
      engine.reply = (turn) async* {
        yield usage(0, input: 100, output: 10);
        yield usage(1, input: 200, output: 1, isComplete: false);
        yield const AssistantTextDelta('Je commence.');
        await neverEnds.future;
      };
      await open(tester);
      await ask(tester, 'Un');
      await pumpUntilFound(tester, inAssistant('Je commence.'));
      await tester.tap(find.byTooltip('Arrêter la réponse'));
      await tester.pumpAndSettle();
      await toggleTokenPanel(tester);
      await toggleDetail(tester);

      expect(
        panelLines(tester, totalsPanel),
        contains('Total (2 requêtes) | ≥ 311'),
      );
      expect(
        panelLines(tester, detailPanel),
        containsAllInOrder([
          '1 | 100 | 0 | 0 | 10 | 110',
          '2 | 200 | 0 | 0 | ≥ 1 | ≥ 201',
          'Total | 300 | 0 | 0 | ≥ 11 | ≥ 311',
        ]),
      );
    });

    testWidgets('une réponse en échec garde ce qu\'elle a consommé', (
      tester,
    ) async {
      engine.reply = (turn) async* {
        yield usage(0, input: 100, output: 10);
        throw const AssistantFailure(AssistantFailureKind.overloaded);
      };
      await open(tester);
      await askAndWait(tester, 'Un');

      expect(shownOn(tester, tokenButton), '110 tokens');
    });

    testWidgets('une réponse sans décompte est signalée, et garde son '
        'numéro', (tester) async {
      engine.reply = (turn) => turn.userText == 'Un'
          ? Stream.error(
              const AssistantFailure(AssistantFailureKind.unreachable),
            )
          : Stream.value(usage(0, input: 100, output: 10));
      await open(tester);
      await askAndWait(tester, 'Un');
      await askAndWait(tester, 'Deux');
      await toggleTokenPanel(tester);
      await toggleDetail(tester);

      expect(inPanel('1. Un'), findsNothing);
      expect(inPanel('2. Deux'), findsOneWidget);
      expect(
        inPanel(
          'Les réponses sans décompte (antérieures au suivi des tokens, ou en '
          'échec avant d\'avoir commencé) ne sont pas incluses.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('une nouvelle conversation repart de zéro, et l\'ancienne '
        'retrouve son décompte', (tester) async {
      engine.reply = (turn) =>
          Stream.value(usage(0, input: 100, output: 10, thinking: 4));
      await open(tester);
      await askAndWait(tester, 'Un');
      await startNewConversation(tester);
      expect(shownOn(tester, tokenButton), '0 token');

      await reopen(tester, 'Un');
      expect(shownOn(tester, tokenButton), '110 tokens');
    });

    testWidgets('dans une nouvelle session, le décompte est toujours là et '
        'continue', (tester) async {
      engine.reply = (turn) =>
          Stream.value(usage(0, input: 100, output: 10, thinking: 4));
      await open(tester);
      await askAndWait(tester, 'Un');

      await openInANewSession(tester);
      await reopen(tester, 'Un');
      await askAndWait(tester, 'Deux');

      expect(shownOn(tester, tokenButton), '220 tokens');
      await toggleTokenPanel(tester);
      await toggleDetail(tester);
      expect(
        panelLines(tester, detailPanel),
        containsAllInOrder(['1. Un', '2. Deux']),
      );
      expect(inPanel('dont réflexion'), findsOneWidget);
    });

    for (final (count, label) in [
      (1, '1 token'),
      (2, '2 tokens'),
      (9999, '9 999 tokens'),
      (10000, '10 k tokens'),
      (642171, '642 k tokens'),
      (999999, '999 k tokens'),
      (1000000, '1,00 M tokens'),
      (1139999, '1,13 M tokens'),
      (12345678, '12,34 M tokens'),
    ]) {
      testWidgets('$count s\'abrège en « $label »', (tester) async {
        engine.reply = (turn) => Stream.value(usage(0, input: count));
        await open(tester);
        await askAndWait(tester, 'Un');

        expect(shownOn(tester, tokenButton), label);
      });
    }
  });

  group('horloge du cache', () {
    final clock = find.descendant(
      of: find.byType(AssistantCacheTimer),
      matching: find.byType(AppIcon),
    );

    String? minutes(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: find.byType(AssistantCacheTimer),
            matching: find.byType(Text),
          ),
        )
        .firstOrNull
        ?.data;

    String tooltip(WidgetTester tester) => tester
        .widget<Tooltip>(
          find.descendant(
            of: find.byType(AssistantCacheTimer),
            matching: find.byType(Tooltip),
          ),
        )
        .message!;

    Color? color(WidgetTester tester) => tester.widget<AppIcon>(clock).color;

    const expired =
        'Cache expiré : le prochain message renverra la conversation hors '
        'cache.';
    const effortChanged =
        'Effort modifié : le prochain message renverra la conversation hors '
        'cache.';

    /// Time goes by, for the clock and for the timers.
    Future<void> wait(WidgetTester tester, Duration duration) async {
      for (
        var left = duration;
        left > Duration.zero;
        left -= const Duration(seconds: 1)
      ) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
    }

    /// A reply of one request, sent now.
    Stream<AssistantEvent> cachedReply() => Stream.value(
      usage(
        0,
        written: 7000,
        output: 10,
        cacheExpiresAt: now.add(const Duration(minutes: 5)),
      ),
    );

    setUp(() => engine.reply = (turn) => cachedReply());

    testWidgets('absente tant que rien n\'est en cache', (tester) async {
      await open(tester);
      expect(clock, findsNothing);

      engine.reply = (turn) => Stream.value(usage(0, input: 100, output: 10));
      await askAndWait(tester, 'Un');
      expect(clock, findsNothing);
    });

    testWidgets('compte les minutes entières qui restent, puis s\'éteint', (
      tester,
    ) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      expect(minutes(tester), '5m');

      await wait(tester, const Duration(seconds: 1));
      expect(minutes(tester), '4m');
      await wait(tester, const Duration(seconds: 59));
      expect(minutes(tester), '4m');
      await wait(tester, const Duration(seconds: 1));
      expect(minutes(tester), '3m');
      await wait(tester, const Duration(minutes: 2, seconds: 59));
      expect(minutes(tester), '1m');
      await wait(tester, const Duration(seconds: 1));
      expect(minutes(tester), '<1m');
      expect(tooltip(tester), isNot(expired));
      await wait(tester, const Duration(seconds: 58));
      expect(minutes(tester), '<1m');

      await wait(tester, const Duration(seconds: 1));
      expect(minutes(tester), isNull);
      expect(tooltip(tester), expired);
      expect(color(tester), AppColors.disabled);
    });

    testWidgets('reste discrète : même couleur et même graisse jusqu\'à la '
        'dernière minute', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      TextStyle? style() => tester
          .widget<Text>(
            find.descendant(
              of: find.byType(AssistantCacheTimer),
              matching: find.byType(Text),
            ),
          )
          .style;
      final atFirst = style();
      expect(atFirst?.color, AppColors.textMuted);

      await wait(tester, const Duration(minutes: 4, seconds: 30));

      expect(minutes(tester), '<1m');
      expect(style(), atFirst);
      expect(color(tester), AppColors.textMuted);
    });

    testWidgets('l\'infobulle donne l\'heure d\'expiration', (tester) async {
      now = DateTime(2026, 12, 1, 9, 3);
      await open(tester);
      await askAndWait(tester, 'Un');

      expect(
        tooltip(tester),
        'Cache actif jusqu\'à 9:08 : d\'ici là, le prochain message relit la '
        'conversation à prix réduit. Chaque requête repousse cette échéance.',
      );
    });

    testWidgets('à droite du sélecteur d\'effort, à gauche des tokens, sur la '
        'même ligne', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');

      final effort = tester.getRect(find.byTooltip('Effort'));
      final timer = tester.getRect(find.byType(AssistantCacheTimer));
      final tokens = tester.getRect(tokenButton);
      expect(timer.left, effort.right);
      expect(timer.right, lessThanOrEqualTo(tokens.left));
      expect(timer.center.dy, effort.center.dy);
      expect(tokens.center.dy, effort.center.dy);
    });

    testWidgets('chaque message la relance, même expirée', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      await wait(tester, const Duration(minutes: 3));
      expect(minutes(tester), '2m');

      await askAndWait(tester, 'Deux');
      expect(minutes(tester), isIn(['4m', '5m']));

      await wait(tester, const Duration(minutes: 6));
      expect(tooltip(tester), expired);
      await askAndWait(tester, 'Trois');
      expect(minutes(tester), isIn(['4m', '5m']));
      await wait(tester, const Duration(minutes: 2));
      expect(minutes(tester), isIn(['2m', '3m']));
    });

    testWidgets('chaque requête d\'une même réponse la relance', (
      tester,
    ) async {
      final mayGoOn = Completer<void>();
      engine.reply = (turn) async* {
        yield* cachedReply();
        await mayGoOn.future;
        yield usage(
          1,
          read: 7000,
          cacheExpiresAt: now.add(const Duration(minutes: 5)),
        );
      };
      await open(tester);
      await ask(tester, 'Un');
      await tester.pump();
      await wait(tester, const Duration(minutes: 3));
      expect(minutes(tester), '2m');

      mayGoOn.complete();
      await tester.pumpAndSettle();
      expect(minutes(tester), isIn(['4m', '5m']));
    });

    testWidgets('après une mise en veille, elle se remet à l\'heure', (
      tester,
    ) async {
      await open(tester);
      await askAndWait(tester, 'Un');

      // The time passed, but the timers were suspended with the computer.
      now = now.add(const Duration(hours: 1));
      await tester.pump(const Duration(seconds: 1));

      expect(tooltip(tester), expired);
    });

    testWidgets('un effort modifié l\'éteint ; y revenir la rallume, au temps '
        'qu\'il reste', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      await chooseEffort(tester, 'Maximal');
      expect(minutes(tester), isNull);
      expect(tooltip(tester), effortChanged);
      expect(color(tester), AppColors.disabled);

      await wait(tester, const Duration(minutes: 2));
      await chooseEffort(tester, 'Moyen (par défaut)');
      expect(minutes(tester), isIn(['2m', '3m']));
    });

    testWidgets('un message envoyé avec le nouvel effort la rallume', (
      tester,
    ) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      await chooseEffort(tester, 'Maximal');
      await askAndWait(tester, 'Deux');

      expect(minutes(tester), isIn(['4m', '5m']));
    });

    group('réponse arrêtée', () {
      DateTime inMinutes(int minutes) =>
          noon.add(Duration(minutes: minutes, seconds: 30));

      /// "Gardée" goes to its end, and leaves 7800 tokens in the cache for 2
      /// minutes. The first request of "Arrêtée" reads [readByTheFirst] tokens
      /// of it, its second request goes on, and it never ends.
      void replyWith({required int readByTheFirst, int firstExpiresIn = 3}) {
        final neverEnds = Completer<void>();
        engine.reply = (turn) async* {
          if (turn.userText == 'Gardée') {
            yield usage(0, written: 7000, cacheExpiresAt: inMinutes(1));
            yield usage(
              1,
              read: 7000,
              written: 800,
              cacheExpiresAt: inMinutes(2),
            );
            return;
          }
          yield usage(
            0,
            read: readByTheFirst,
            written: 9000 - readByTheFirst,
            cacheExpiresAt: inMinutes(firstExpiresIn),
          );
          yield usage(
            1,
            read: 9000,
            written: 100,
            cacheExpiresAt: inMinutes(4),
          );
          yield const AssistantTextDelta('Je commence.');
          await neverEnds.future;
        };
      }

      Future<void> startAndStop(
        WidgetTester tester, {
        required String? minutesBeforeStopping,
      }) async {
        await ask(tester, 'Arrêtée');
        await pumpUntilFound(tester, inAssistant('Je commence.'));
        expect(minutes(tester), minutesBeforeStopping);
        await tester.tap(find.byTooltip('Arrêter la réponse'));
        await tester.pumpAndSettle();
      }

      testWidgets('compte depuis sa première requête, si elle a relu toute la '
          'conversation dans le cache', (tester) async {
        replyWith(readByTheFirst: 7800);
        await open(tester);
        await askAndWait(tester, 'Gardée');
        expect(minutes(tester), '2m');

        await startAndStop(tester, minutesBeforeStopping: '4m');

        expect(minutes(tester), '3m');
      });

      for (final (what, read) in [
        ('rien relu', 0),
        ('relu que les outils et les consignes', 6400),
        ('pas tout relu', 7799),
      ]) {
        testWidgets('laisse l\'échéance d\'avant, si sa première requête n\'a '
            '$what', (tester) async {
          replyWith(readByTheFirst: read);
          await open(tester);
          await askAndWait(tester, 'Gardée');

          await startAndStop(tester, minutesBeforeStopping: '4m');

          expect(minutes(tester), '2m');
        });
      }

      for (final read in [0, 6400]) {
        testWidgets('la toute première n\'allume pas l\'horloge, même si elle '
            'a relu $read tokens d\'outils et de consignes', (tester) async {
          replyWith(readByTheFirst: read);
          await open(tester);

          await startAndStop(tester, minutesBeforeStopping: '4m');

          expect(clock, findsNothing);
        });
      }

      testWidgets('envoyée après l\'expiration, ne rallume pas '
          'l\'horloge', (tester) async {
        replyWith(readByTheFirst: 6400);
        await open(tester);
        await askAndWait(tester, 'Gardée');
        now = inMinutes(2).add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(tooltip(tester), expired);

        await startAndStop(tester, minutesBeforeStopping: '1m');

        expect(minutes(tester), isNull);
        expect(tooltip(tester), expired);
      });

      testWidgets('avec un autre effort, laisse ce que l\'ancien a en '
          'cache', (tester) async {
        replyWith(readByTheFirst: 0);
        await open(tester);
        await askAndWait(tester, 'Gardée');
        await chooseEffort(tester, 'Maximal');

        await startAndStop(tester, minutesBeforeStopping: '4m');

        expect(tooltip(tester), effortChanged);
        await chooseEffort(tester, 'Moyen (par défaut)');
        expect(minutes(tester), '2m');
      });

      testWidgets('deux de suite comptent depuis la dernière qui a tout '
          'relu', (tester) async {
        replyWith(readByTheFirst: 7800);
        await open(tester);
        await askAndWait(tester, 'Gardée');
        await startAndStop(tester, minutesBeforeStopping: '4m');
        replyWith(readByTheFirst: 6400, firstExpiresIn: 1);

        await ask(tester, 'Arrêtée aussi');
        await tester.pump();
        await tester.tap(find.byTooltip('Arrêter la réponse'));
        await tester.pumpAndSettle();

        expect(minutes(tester), '3m');
      });

      testWidgets('la réponse suivante, menée à son terme, remet l\'horloge à '
          'l\'heure', (tester) async {
        replyWith(readByTheFirst: 0);
        await open(tester);
        await startAndStop(tester, minutesBeforeStopping: '4m');
        expect(clock, findsNothing);

        await askAndWait(tester, 'Gardée');

        expect(minutes(tester), '2m');
      });

      for (final (what, read, expected) in [
        ('une fois rouverte, si elle a tout relu', 7800, '3m'),
        ('une fois rouverte, sinon', 6400, '2m'),
      ]) {
        testWidgets('se compte de même $what', (tester) async {
          replyWith(readByTheFirst: read);
          await open(tester);
          await askAndWait(tester, 'Gardée');
          await ask(tester, 'Arrêtée');
          await pumpUntilFound(tester, inAssistant('Je commence.'));
          // Leaving the conversation stops its reply.
          await startNewConversation(tester);

          await reopen(tester, 'Gardée');

          expect(minutes(tester), expected);
        });
      }
    });

    testWidgets('une réponse en échec garde l\'échéance de sa dernière '
        'requête', (tester) async {
      engine.reply = (turn) async* {
        yield usage(
          0,
          written: 7000,
          cacheExpiresAt: noon.add(const Duration(minutes: 2, seconds: 30)),
        );
        yield usage(
          1,
          read: 7000,
          cacheExpiresAt: noon.add(const Duration(minutes: 4, seconds: 30)),
        );
        throw const AssistantFailure(AssistantFailureKind.overloaded);
      };
      await open(tester);
      await askAndWait(tester, 'Un');

      expect(minutes(tester), '4m');
    });

    testWidgets('une réponse qui n\'a rien envoyé laisse l\'échéance de la '
        'précédente', (tester) async {
      engine.reply = (turn) => turn.userText == 'Un'
          ? cachedReply()
          : Stream.error(
              const AssistantFailure(AssistantFailureKind.unreachable),
            );
      await open(tester);
      await askAndWait(tester, 'Un');
      await wait(tester, const Duration(minutes: 2));
      await askAndWait(tester, 'Deux');

      expect(minutes(tester), isIn(['2m', '3m']));
    });

    testWidgets('disparaît avec une nouvelle conversation ou un autre '
        'modèle', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      await startNewConversation(tester);
      expect(clock, findsNothing);

      await askAndWait(tester, 'Deux');
      expect(clock, findsOneWidget);
      await chooseModel(tester, ScriptedAssistantEngine.sonnet);
      expect(clock, findsNothing);
    });

    testWidgets('rouverte dans une autre session, la conversation retrouve son '
        'échéance', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      now = now.add(const Duration(minutes: 2));
      await openInANewSession(tester);
      await reopen(tester, 'Un');
      expect(minutes(tester), '3m');

      now = now.add(const Duration(days: 1));
      await openInANewSession(tester);
      await reopen(tester, 'Un');
      expect(tooltip(tester), expired);
    });

    testWidgets('fermer le panneau arrête l\'horloge, le rouvrir la remet à '
        'l\'heure', (tester) async {
      await open(tester);
      await askAndWait(tester, 'Un');
      await tester.tap(find.byTooltip('Fermer l\'assistant'));
      await tester.pumpAndSettle();
      await wait(tester, const Duration(minutes: 2));

      await openAssistant(tester);

      expect(minutes(tester), isIn(['2m', '3m']));
    });
  });

  group('place', () {
    Stream<AssistantEvent> bigReply() => Stream.fromIterable([
      for (var index = 0; index < 8; index++)
        usage(
          index,
          input: 12345678,
          written: 12345678,
          read: 123456789,
          output: 1234567,
          thinking: 1234567,
          isComplete: index < 7,
          cacheExpiresAt: noon.add(const Duration(minutes: 4, seconds: 30)),
        ),
    ]);

    /// Whether the text of [button] is shown in full.
    bool isCut(WidgetTester tester, Finder button) => tester
        .renderObject<RenderParagraph>(
          find.descendant(of: button, matching: find.byType(RichText)).first,
        )
        .didExceedMaxLines;

    testWidgets('au plus étroit, le nom de l\'effort reste entier : il perd '
        'son préfixe', (tester) async {
      engine.reply = (turn) => bigReply();
      final container = await open(tester);
      await askAndWait(tester, 'Un');
      container.read(assistantPanelWidthProvider.notifier).choose(280);
      await tester.pumpAndSettle();

      for (final label in [
        'Faible',
        'Moyen (par défaut)',
        'Élevé',
        'Très élevé',
        'Maximal',
      ]) {
        await chooseEffort(tester, label);
        await askAndWait(tester, label);
        expect(
          shownOn(tester, find.byTooltip('Effort')),
          label.replaceAll(' (par défaut)', ''),
        );
        expect(isCut(tester, find.byTooltip('Effort')), isFalse, reason: label);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('à la largeur par défaut, l\'effort et les tokens restent '
        'entiers', (tester) async {
      engine.reply = (turn) => Stream.value(
        usage(
          0,
          input: 12345678,
          cacheExpiresAt: noon.add(const Duration(minutes: 4, seconds: 30)),
        ),
      );
      await open(tester);
      await chooseEffort(tester, 'Très élevé');
      await askAndWait(tester, 'Un');

      expect(shownOn(tester, find.byTooltip('Effort')), 'Effort : très élevé');
      expect(shownOn(tester, tokenButton), '12,34 M tokens');
      expect(isCut(tester, find.byTooltip('Effort')), isFalse);
      expect(isCut(tester, tokenButton), isFalse);
    });

    for (final size in const [
      Size(1600, 1000),
      Size(700, 560),
      Size(480, 560),
    ]) {
      testWidgets('dans une fenêtre de ${size.width.toInt()} × '
          '${size.height.toInt()}, le panneau des tokens et son détail '
          'restent dans la fenêtre et défilent jusqu\'au bout', (tester) async {
        engine.reply = (turn) => bigReply();
        await open(tester);
        await askAndWait(tester, 'Un');
        await askAndWait(tester, 'Deux');
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await toggleTokenPanel(tester);
        expect(tester.takeException(), isNull);

        final panel = tester.getRect(find.byKey(const Key('popover-panel')));
        expect(panel.left, greaterThanOrEqualTo(0));
        expect(panel.top, greaterThanOrEqualTo(0));
        expect(panel.right, lessThanOrEqualTo(size.width));
        expect(panel.bottom, lessThanOrEqualTo(size.height));
        final title = inPanel('TOKENS DE LA CONVERSATION');
        expect(panel.contains(tester.getCenter(title)), isTrue);

        final last = find.textContaining('≥ : requête en cours');
        await tester.ensureVisible(last);
        await tester.pumpAndSettle();
        expect(panel.contains(tester.getCenter(last)), isTrue);

        await tester.tap(inPanel('Détail par réponse'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final detail = tester.getRect(detailPanel);
        expect(detail.left, greaterThanOrEqualTo(0));
        expect(detail.top, greaterThanOrEqualTo(0));
        expect(detail.right, lessThanOrEqualTo(size.width));
        expect(detail.bottom, lessThanOrEqualTo(size.height));
        expect(
          detail.width,
          moreOrLessEquals(math.min(482, size.width - 16)),
          reason: 'Its table stays readable.',
        );

        final lastFigure = find
            .descendant(of: detailPanel, matching: find.byType(Text))
            .last;
        await tester.ensureVisible(lastFigure);
        await tester.pumpAndSettle();
        expect(detail.contains(tester.getCenter(lastFigure)), isTrue);
      });
    }

    testWidgets('aucun chiffre n\'est coupé dans le tableau, même par '
        'centaines de millions', (tester) async {
      engine.reply = (turn) => bigReply();
      await open(tester);
      await askAndWait(tester, 'Un');
      await toggleTokenPanel(tester);
      await tester.tap(inPanel('Détail par réponse'));
      await tester.pumpAndSettle();

      final panel = tester.getRect(detailPanel);
      final figures = find.descendant(
        of: find.byType(Table),
        matching: find.byType(Text),
      );
      expect(figures, findsNWidgets(10 * 6));
      for (final element in figures.evaluate()) {
        final text = (element.widget as Text).data!;
        final box = element.renderObject! as RenderBox;
        // Through the scale of the cell.
        final left = box.localToGlobal(Offset.zero).dx;
        final right = box.localToGlobal(box.size.topRight(Offset.zero)).dx;
        expect(left, greaterThan(panel.left), reason: text);
        expect(right, lessThan(panel.right), reason: text);
      }
    });
  });
}
