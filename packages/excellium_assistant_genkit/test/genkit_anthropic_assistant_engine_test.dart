import 'dart:async';
import 'dart:convert';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_assistant_genkit/excellium_assistant_genkit.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'fake_anthropic.dart';

void main() {
  late List<String> toolLog;

  AssistantTool tool(
    String name, {
    Future<Map<String, Object?>> Function(ToolInput input)? run,
    ToolConfirmation? confirmation,
  }) => AssistantTool(
    name: name,
    description: 'Tool $name.',
    inputSchema: ToolSchema.object(
      properties: {'value': ToolSchema.string('A value.')},
    ),
    activityLabel: 'Outil $name',
    confirmation: confirmation == null ? null : (_) async => confirmation,
    run:
        run ??
        (input) async {
          toolLog.add('$name(${input['value']})');
          return {'done': name};
        },
  );

  Future<bool> agree(AssistantTool tool, ToolConfirmation confirmation) async =>
      true;

  AssistantConversation converse(
    FakeAnthropic anthropic, {
    List<AssistantTool> tools = const [],
    bool runsInBrowser = false,
    String modelId = 'claude-opus-5-5',
    String? memory,
    DateTime Function()? clock,
  }) {
    final engine = GenkitAnthropicAssistantEngine(
      runsInBrowser: runsInBrowser,
      createHttpClient: anthropic.createClient,
      // A fixed date, rather than that of the machine: the test does not
      // depend on the day it runs.
      clock: clock ?? () => DateTime(2026, 12, 7, 10),
    );
    return engine.startConversation(
      model: engine.models.firstWhere((model) => model.id == modelId),
      instructions: 'You are the assistant.',
      tools: tools,
      memory: memory,
    );
  }

  /// The events of a reply, written as short texts.
  Future<List<String>> events(
    AssistantConversation conversation,
    String message, {
    String apiKey = 'sk-ant-test',
    ConfirmToolCall? confirm,
  }) async => [
    await for (final event in conversation.send(
      message,
      apiKey: apiKey,
      confirm: confirm ?? agree,
    ))
      ?switch (event) {
        AssistantTextDelta(:final text) => 'text: $text',
        AssistantToolStarted(:final tool) => 'started: ${tool.name}',
        AssistantToolFinished(:final tool, :final outcome) =>
          '${outcome.name}: ${tool.name}',
        AssistantUsageUpdated() => null,
      },
  ];

  Future<AssistantFailure> failure(
    AssistantConversation conversation, [
    String message = 'Bonjour',
  ]) async {
    try {
      await events(conversation, message);
    } on AssistantFailure catch (failure) {
      return failure;
    }
    fail('La réponse aurait dû échouer.');
  }

  setUp(() => toolLog = []);

  test('propose les modèles d\'Anthropic, Opus en premier', () {
    const engine = GenkitAnthropicAssistantEngine();

    expect(engine.models.map((model) => model.id), [
      'claude-opus-5-5',
      'claude-sonnet-5-5',
      'claude-haiku-5-5',
    ]);
    expect(engine.models.first.label, 'Claude Opus 5.5');
  });

  test('chaque modèle propose tous les efforts sauf le maximal, et annonce '
      'le sien par défaut', () {
    const engine = GenkitAnthropicAssistantEngine();

    for (final model in engine.models) {
      expect(model.efforts, [
        AssistantEffort.low,
        AssistantEffort.medium,
        AssistantEffort.high,
        AssistantEffort.veryHigh,
      ], reason: model.label);
    }
    expect(engine.models.map((model) => model.defaultEffort), [
      AssistantEffort.medium,
      AssistantEffort.high,
      AssistantEffort.medium,
    ]);
  });

  group('requête', () {
    test('envoie le modèle choisi, les consignes, les outils et le '
        'message', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);
      final conversation = converse(
        anthropic,
        tools: [tool('read'), tool('write')],
        modelId: 'claude-sonnet-5-5',
      );

      await events(conversation, 'Salut', apiKey: 'sk-ant-clef');

      final request = anthropic.requests.single;
      expect(request.body['model'], 'claude-sonnet-5-5');
      expect(request.body['stream'], isTrue);
      expect(request.instructions, 'You are the assistant.');
      expect(request.messages, [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': 'Salut'},
          ],
        },
      ]);
      final tools = (request.body['tools']! as List)
          .cast<Map<String, Object?>>();
      expect(tools.map((tool) => tool['name']), ['read', 'write']);
      expect(tools.first['description'], 'Tool read.');
      expect((tools.first['input_schema']! as Map)['properties'], {
        'value': {'type': 'string', 'description': 'A value.'},
      });
      expect(request.headers['x-api-key'], 'sk-ant-clef');
    });

    test('laisse au modèle sa réflexion et son échantillonnage par défaut, '
        'avec de la marge pour répondre', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);

      await events(converse(anthropic), 'Salut');

      final body = anthropic.requests.single.body;
      expect(body.containsKey('thinking'), isFalse);
      expect(body.containsKey('temperature'), isFalse);
      expect(body.containsKey('tool_choice'), isFalse);
      // At the highest efforts, thinking alone may take tens of thousands.
      expect(body['max_tokens'], greaterThanOrEqualTo(64000));
    });

    test('dans un navigateur, ajoute l\'en-tête qu\'Anthropic exige', () async {
      final desktop = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);
      final browser = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);

      await events(converse(desktop), 'Salut');
      await events(converse(browser, runsInBrowser: true), 'Salut');

      const header = 'anthropic-dangerous-direct-browser-access';
      expect(desktop.requests.single.headers.containsKey(header), isFalse);
      expect(browser.requests.single.headers[header], 'true');
    });

    test('ferme son client HTTP à la fin de chaque réponse', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);
      final conversation = converse(anthropic);

      await events(conversation, 'Un');
      await events(conversation, 'Deux');

      expect(anthropic.closedClientCount, 2);
    });
  });

  group('réponse', () {
    test('rend le texte par morceaux, dans l\'ordre', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour, que puis-je faire ?')]),
      ]);

      final received = await events(converse(anthropic), 'Salut');

      expect(received, hasLength(2));
      expect(
        received.map((event) => event.substring('text: '.length)).join(),
        'Bonjour, que puis-je faire ?',
      );
    });

    test('appelle les outils que le modèle demande, puis lui rend leur '
        'résultat', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([
          text('Je lis.'),
          toolUse('read', {'value': 'a'}),
        ], stopReason: 'tool_use'),
        (_) => reply([
          toolUse('write', {'value': 'b'}),
          toolUse('write', {'value': 'c'}),
        ], stopReason: 'tool_use'),
        (_) => reply([text('Fait.')]),
      ]);

      final received = await events(
        converse(anthropic, tools: [tool('read'), tool('write')]),
        'Vas-y',
      );

      expect(toolLog, ['read(a)', 'write(b)', 'write(c)']);
      expect(received.where((event) => !event.startsWith('text:')), [
        'started: read',
        'succeeded: read',
        'started: write',
        'succeeded: write',
        'started: write',
        'succeeded: write',
      ]);
      expect(received.last, startsWith('text: '));
      expect(anthropic.requests, hasLength(3));
      expect(anthropic.requests[1].toolResults, [
        {'done': 'read'},
      ]);
      expect(anthropic.requests[2].toolResults, [
        {'done': 'write'},
        {'done': 'write'},
      ]);
    });

    test('un appel refusé par l\'outil est expliqué au modèle, qui '
        'continue', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('strict')], stopReason: 'tool_use'),
        (_) => reply([text('Je n\'ai pas pu.')]),
      ]);

      final received = await events(
        converse(
          anthropic,
          tools: [
            tool(
              'strict',
              run: (_) async => throw const ToolRejection('No such sheet.'),
            ),
          ],
        ),
        'Vas-y',
      );

      expect(received.take(2), ['started: strict', 'rejected: strict']);
      expect(anthropic.requests[1].toolResults, [
        {'error': 'No such sheet.'},
      ]);
    });

    test('un outil que le modèle invente d\'appeler sans argument reçoit une '
        'entrée vide', () async {
      Map<String, Object?>? received;
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('read')], stopReason: 'tool_use'),
        (_) => reply([text('Fait.')]),
      ]);

      await events(
        converse(
          anthropic,
          tools: [
            tool(
              'read',
              run: (input) async {
                received = {'value': input['value']};
                return {};
              },
            ),
          ],
        ),
        'Vas-y',
      );

      expect(received, {'value': null});
    });
  });

  group('confirmation', () {
    const confirmation = ToolConfirmation(
      question: 'Supprimer la ligne 2 ?',
      confirmLabel: 'Supprimer',
    );

    FakeAnthropic deletingThenWriting() => FakeAnthropic([
      (_) => reply([
        toolUse('delete', {'value': 'ligne 2'}),
        toolUse('write', {'value': 'après'}),
      ], stopReason: 'tool_use'),
      (_) => reply([text('Terminé.')]),
    ]);

    test('demande l\'accord avant l\'outil, et les outils suivants '
        'attendent', () async {
      final anthropic = deletingThenWriting();
      final asked = <String>[];

      final received = await events(
        converse(
          anthropic,
          tools: [
            tool('delete', confirmation: confirmation),
            tool('write'),
          ],
        ),
        'Supprime',
        confirm: (tool, confirmation) async {
          asked.add('${tool.name}: ${confirmation.question}');
          // Nothing ran while the user was thinking.
          expect(toolLog, isEmpty);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          expect(toolLog, isEmpty);
          return true;
        },
      );

      expect(asked, ['delete: Supprimer la ligne 2 ?']);
      expect(toolLog, ['delete(ligne 2)', 'write(après)']);
      expect(received.take(4), [
        'started: delete',
        'succeeded: delete',
        'started: write',
        'succeeded: write',
      ]);
    });

    test(
      'sans accord, l\'outil ne tourne pas et le modèle l\'apprend',
      () async {
        final anthropic = deletingThenWriting();

        final received = await events(
          converse(
            anthropic,
            tools: [
              tool('delete', confirmation: confirmation),
              tool('write'),
            ],
          ),
          'Supprime',
          confirm: (tool, confirmation) async => false,
        );

        expect(toolLog, ['write(après)']);
        expect(received.take(2), ['started: delete', 'declined: delete']);
        expect(
          anthropic.requests[1].toolResults.first['error'],
          contains('The user declined this action'),
        );
        expect(anthropic.requests[1].toolResults.last, {'done': 'write'});
      },
    );
  });

  group('conversation', () {
    test('le message suivant reprend tout ce qui a été dit, outils '
        'compris', () async {
      final anthropic = FakeAnthropic([
        (_) =>
            reply([text('Je lis.'), toolUse('read')], stopReason: 'tool_use'),
        (_) => reply([text('Deux feuilles.')]),
        (_) => reply([text('De rien.')]),
      ]);
      final conversation = converse(anthropic, tools: [tool('read')]);

      await events(conversation, 'Que contient le classeur ?');
      await events(conversation, 'Merci');

      final messages = anthropic.requests.last.messages;
      expect(messages.map((message) => message['role']), [
        'user',
        'assistant',
        'user',
        'assistant',
        'user',
      ]);
      expect(
        ((messages[1]['content']! as List).last as Map)['type'],
        'tool_use',
      );
      expect(
        ((messages[2]['content']! as List).single as Map)['type'],
        'tool_result',
      );
      expect((messages.last['content']! as List).single, {
        'type': 'text',
        'text': 'Merci',
      });
      // The instructions travel apart from the conversation, once.
      expect(anthropic.requests.last.instructions, 'You are the assistant.');
    });

    test('la clé accompagne chaque message : on peut la remplacer en '
        'route', () async {
      final anthropic = FakeAnthropic([
        (_) => apiError(401, 'authentication_error', 'invalid x-api-key'),
        (_) => reply([text('Bonjour.')]),
      ]);
      final conversation = converse(anthropic);

      await expectLater(
        events(conversation, 'Salut', apiKey: 'mauvaise'),
        throwsA(isA<AssistantFailure>()),
      );
      final received = await events(conversation, 'Salut', apiKey: 'bonne');

      expect(
        anthropic.requests.map((request) => request.headers['x-api-key']),
        ['mauvaise', 'bonne'],
      );
      expect(received, isNotEmpty);
      // The unanswered message is still part of the conversation.
      expect(anthropic.requests.last.messages, hasLength(2));
    });

    test('deux conversations ne partagent rien', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);
      const engine = GenkitAnthropicAssistantEngine();
      AssistantConversation start() =>
          GenkitAnthropicAssistantEngine(
            createHttpClient: anthropic.createClient,
          ).startConversation(
            model: engine.models.first,
            instructions: 'x',
            tools: const [],
          );

      await events(start(), 'Un');
      await events(start(), 'Deux');

      expect(anthropic.requests.last.messages, hasLength(1));
    });
  });

  group('mémoire', () {
    /// What the second message of a conversation sends to Anthropic, the
    /// message going either through the conversation of the first one, or
    /// through another one started from its memory.
    Future<List<Map<String, Object?>>> secondRequest({
      required bool fromMemory,
    }) async {
      final anthropic = FakeAnthropic([
        (_) => reply([
          text('Je lis.'),
          toolUse('read', {'value': 'tout'}),
        ], stopReason: 'tool_use'),
        (_) => reply([text('Deux feuilles.')]),
        (_) => reply([text('De rien.')]),
      ]);
      final first = converse(anthropic, tools: [tool('read')]);
      await events(first, 'Que contient le classeur ?');

      final second = fromMemory
          ? converse(anthropic, tools: [tool('read')], memory: first.memory)
          : first;
      await events(second, 'Merci');
      return anthropic.requests.last.messages;
    }

    test('une conversation reprise de sa mémoire envoie ce que la première '
        'aurait envoyé, outils compris', () async {
      final resumed = await secondRequest(fromMemory: true);

      expect(resumed, await secondRequest(fromMemory: false));
      expect(resumed.map((message) => message['role']), [
        'user',
        'assistant',
        'user',
        'assistant',
        'user',
      ]);
      expect(
        ((resumed[2]['content']! as List).single as Map)['type'],
        'tool_result',
      );
      expect((resumed.last['content']! as List).single, {
        'type': 'text',
        'text': 'Merci',
      });
    });

    test('la mémoire ne grandit qu\'à la fin d\'une réponse', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
        (_) => reply([text('De rien.')]),
      ]);
      final conversation = converse(anthropic);
      expect(conversation.memory, '[]');

      await events(conversation, 'Salut');
      final afterOneExchange = conversation.memory;
      expect(afterOneExchange, contains('Salut'));
      expect(afterOneExchange, contains('Bonjour.'));

      final reply2 = conversation.send(
        'Merci',
        apiKey: 'sk-ant-test',
        confirm: agree,
      );
      expect(conversation.memory, afterOneExchange);
      await reply2.drain<void>();
      expect(conversation.memory, contains('De rien.'));
    });

    for (final unreadable in [
      '',
      'ceci n\'est pas du JSON',
      '{"role": "user"}',
      '[1, 2]',
    ]) {
      test('une mémoire illisible (« $unreadable ») est ignorée : la '
          'conversation repart de zéro', () async {
        final anthropic = FakeAnthropic([
          (_) => reply([text('Bonjour.')]),
        ]);
        final conversation = converse(anthropic, memory: unreadable);

        expect(await events(conversation, 'Salut'), isNotEmpty);
        expect(anthropic.requests.single.messages, hasLength(1));
      });
    }
  });

  group('échec', () {
    Future<AssistantFailure> failureFor(
      http.StreamedResponse Function() answer,
    ) => failure(converse(FakeAnthropic([(_) => answer()])));

    test('clé inconnue d\'Anthropic', () async {
      final failed = await failureFor(
        () => apiError(401, 'authentication_error', 'invalid x-api-key'),
      );

      expect(failed.kind, AssistantFailureKind.invalidApiKey);
      expect(failed.detail, 'invalid x-api-key');
    });

    test('clé sans accès au modèle, ou modèle inconnu', () async {
      expect(
        (await failureFor(
          () => apiError(403, 'permission_error', 'not allowed'),
        )).kind,
        AssistantFailureKind.accessDenied,
      );
      expect(
        (await failureFor(
          () => apiError(404, 'not_found_error', 'model: claude-opus-5-5'),
        )).kind,
        AssistantFailureKind.accessDenied,
      );
    });

    test('autre refus de l\'API : son message est gardé', () async {
      final failed = await failureFor(
        () => apiError(
          400,
          'invalid_request_error',
          'Your credit balance is too low',
        ),
      );

      expect(failed.kind, AssistantFailureKind.other);
      expect(failed.detail, 'Your credit balance is too low');
    });

    test('trop de demandes', () async {
      final failed = await failureFor(
        () => apiError(429, 'rate_limit_error', 'slow down'),
      );

      expect(failed.kind, AssistantFailureKind.rateLimited);
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('service surchargé', () async {
      final failed = await failureFor(
        () => apiError(529, 'overloaded_error', 'Overloaded'),
      );

      expect(failed.kind, AssistantFailureKind.overloaded);
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('Anthropic injoignable', () async {
      final engine = GenkitAnthropicAssistantEngine(
        createHttpClient: () => _UnreachableClient(),
      );
      final conversation = engine.startConversation(
        model: engine.models.first,
        instructions: 'x',
        tools: const [],
      );

      expect(
        (await failure(conversation)).kind,
        AssistantFailureKind.unreachable,
      );
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('le modèle refuse de répondre', () async {
      final failed = await failureFor(
        () => reply([text('Je ne peux pas.')], stopReason: 'refusal'),
      );

      expect(failed.kind, AssistantFailureKind.refused);
    });

    test('réponse coupée parce que trop longue : le début est rendu', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Un début de réponse')], stopReason: 'max_tokens'),
      ]);
      final received = <AssistantEvent>[];

      await expectLater(
        converse(anthropic)
            .send('Raconte', apiKey: 'k', confirm: agree)
            .forEach(received.add),
        throwsA(
          isA<AssistantFailure>().having(
            (failure) => failure.kind,
            'kind',
            AssistantFailureKind.truncated,
          ),
        ),
      );
      expect(received, isNotEmpty);
    });

    test('le modèle enchaîne les outils sans conclure', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('read')], stopReason: 'tool_use'),
      ]);

      final failed = await failure(converse(anthropic, tools: [tool('read')]));

      expect(failed.kind, AssistantFailureKind.tooManySteps);
      expect(toolLog.length, greaterThan(5));
    });

    test('une panne du client HTTP qui n\'est pas une erreur de réseau est '
        'rapportée telle quelle', () async {
      final engine = GenkitAnthropicAssistantEngine(
        createHttpClient: () => _BrokenClient(),
      );
      final conversation = engine.startConversation(
        model: engine.models.first,
        instructions: 'x',
        tools: const [],
      );

      final failed = await failure(conversation);

      expect(failed.kind, AssistantFailureKind.other);
      expect(failed.detail, contains('client cassé'));
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('un client HTTP impossible à créer est un échec de la réponse, pas '
        'une erreur perdue', () async {
      final engine = GenkitAnthropicAssistantEngine(
        createHttpClient: () => throw StateError('pas de client'),
      );
      final conversation = engine.startConversation(
        model: engine.models.first,
        instructions: 'x',
        tools: const [],
      );

      final failed = await failure(conversation);

      expect(failed.kind, AssistantFailureKind.other);
      expect(failed.detail, contains('pas de client'));
    });

    test('après un échec en cours de route, la conversation garde ce qui '
        'était acquis', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('read')], stopReason: 'tool_use'),
        (_) => apiError(400, 'invalid_request_error', 'oops'),
        (_) => reply([text('Me revoilà.')]),
      ]);
      final conversation = converse(anthropic, tools: [tool('read')]);

      await failure(conversation, 'Lis');
      await events(conversation, 'Encore');

      // The tool call and its result were kept, then the new message.
      expect(
        anthropic.requests.last.messages.map((message) => message['role']),
        ['user', 'assistant', 'user', 'user'],
      );
    });
  });

  group('effort', () {
    const namesForAnthropic = {
      AssistantEffort.low: 'low',
      AssistantEffort.medium: 'medium',
      AssistantEffort.high: 'high',
      AssistantEffort.veryHigh: 'xhigh',
      AssistantEffort.maximum: 'max',
    };

    test('tous les efforts ont un nom pour Anthropic', () {
      expect(namesForAnthropic.keys, AssistantEffort.values);
    });

    for (final MapEntry(key: effort, value: name)
        in namesForAnthropic.entries) {
      test('${effort.name} part sous le nom « $name »', () async {
        final anthropic = FakeAnthropic([
          (_) => reply([text('Bonjour.')]),
        ]);

        await converse(anthropic)
            .send('Salut', apiKey: 'k', confirm: agree, effort: effort)
            .drain<void>();

        expect(anthropic.requests.single.body['output_config'], {
          'effort': name,
        });
      });
    }

    test('sans effort, la requête laisse le modèle décider', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);

      await events(converse(anthropic), 'Salut');

      expect(
        anthropic.requests.single.body.containsKey('output_config'),
        isFalse,
      );
    });

    test('vaut pour toutes les requêtes du message, et change d\'un message '
        'à l\'autre sans toucher à ce qui a été dit', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('read')], stopReason: 'tool_use'),
        (_) => reply([text('Lu.')]),
        (_) => reply([text('Encore.')]),
      ]);
      final conversation = converse(anthropic, tools: [tool('read')]);
      Future<void> send(String message, AssistantEffort effort) => conversation
          .send(message, apiKey: 'k', confirm: agree, effort: effort)
          .drain<void>();

      await send('Lis', AssistantEffort.low);
      await send('Encore', AssistantEffort.maximum);

      expect(
        [
          for (final request in anthropic.requests)
            (request.body['output_config']! as Map)['effort'],
        ],
        ['low', 'low', 'max'],
      );
      expect(
        anthropic.requests.last.messages.take(3),
        anthropic.requests[1].messages,
      );
    });
  });

  group('cache', () {
    test('chaque requête le demande, sur les consignes et sur la '
        'conversation', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('read')], stopReason: 'tool_use'),
        (_) => reply([text('Lu.')]),
      ]);

      await events(converse(anthropic, tools: [tool('read')]), 'Lis');

      expect(anthropic.requests, hasLength(2));
      for (final request in anthropic.requests) {
        expect(request.body['cache_control'], {'type': 'ephemeral'});
        expect(request.body['system'], [
          {
            'type': 'text',
            'text': 'You are the assistant.',
            'cache_control': {'type': 'ephemeral'},
          },
        ]);
      }
    });

    test('d\'une requête à la suivante, rien de ce qui précède ne change : le '
        'cache y trouve tout ce qu\'il connaît', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('read')], stopReason: 'tool_use'),
        (_) => reply([text('Lu : été.')]),
        (_) => reply([toolUse('write')], stopReason: 'tool_use'),
        (_) => reply([text('Écrit.')]),
      ]);
      final conversation = converse(
        anthropic,
        tools: [tool('read'), tool('write')],
      );

      await events(conversation, 'Lis');
      await events(conversation, 'Écris');

      expect(anthropic.requests, hasLength(4));
      for (var index = 1; index < anthropic.requests.length; index++) {
        final before = anthropic.requests[index - 1];
        final after = anthropic.requests[index];
        expect(
          jsonEncode(after.body['tools']),
          jsonEncode(before.body['tools']),
        );
        expect(
          jsonEncode(after.body['system']),
          jsonEncode(before.body['system']),
        );
        expect(
          jsonEncode(after.messages.take(before.messages.length).toList()),
          jsonEncode(before.messages),
        );
      }
    });
  });

  group('consommation', () {
    final noon = DateTime(2026, 12, 1, 12);

    Future<List<AssistantUsageUpdated>> usages(
      AssistantConversation conversation,
    ) async => [
      for (final event
          in await conversation
              .send('Vas-y', apiKey: 'k', confirm: agree)
              .toList())
        if (event is AssistantUsageUpdated) event,
    ];

    test('chaque requête de la réponse est annoncée à son début, puis à sa '
        'fin, sous son rang', () async {
      final anthropic = FakeAnthropic([
        (_) => reply(
          [toolUse('read')],
          stopReason: 'tool_use',
          usage: {
            'input_tokens': 3,
            'cache_creation_input_tokens': 7000,
            'cache_read_input_tokens': 0,
            'output_tokens': 1,
          },
          finalUsage: {'output_tokens': 40},
        ),
        (_) => reply(
          [text('Lu.')],
          usage: {
            'input_tokens': 4,
            'cache_creation_input_tokens': 800,
            'cache_read_input_tokens': 7000,
            'output_tokens': 2,
          },
          finalUsage: {
            'output_tokens': 60,
            'output_tokens_details': {'thinking_tokens': 25},
          },
        ),
      ]);

      final received = await usages(
        converse(anthropic, tools: [tool('read')], clock: () => noon),
      );

      final expiresAt = noon.add(const Duration(minutes: 5));
      AssistantRequestUsage usage(
        int input,
        int written,
        int read,
        int output, {
        int? thinking,
        required bool isComplete,
      }) => AssistantRequestUsage(
        AssistantTokenUsage(
          uncachedInputTokens: input,
          cacheWriteTokens: written,
          cacheReadTokens: read,
          outputTokens: output,
          thinkingTokens: thinking,
        ),
        isComplete: isComplete,
        cacheExpiresAt: expiresAt,
      );
      expect(
        [for (final event in received) (event.requestIndex, event.usage)],
        [
          (0, usage(3, 7000, 0, 1, isComplete: false)),
          (0, usage(3, 7000, 0, 40, isComplete: true)),
          (1, usage(4, 800, 7000, 2, isComplete: false)),
          (1, usage(4, 800, 7000, 60, thinking: 25, isComplete: true)),
        ],
      );
    });

    test('chaque requête relance l\'échéance du cache, depuis son '
        'envoi', () async {
      var now = noon;
      final anthropic = FakeAnthropic([
        (_) => reply(
          [toolUse('slow')],
          stopReason: 'tool_use',
          usage: {
            'input_tokens': 3,
            'cache_creation_input_tokens': 7000,
            'output_tokens': 1,
          },
        ),
        (_) => reply(
          [text('Lu.')],
          usage: {
            'input_tokens': 3,
            'cache_read_input_tokens': 7000,
            'output_tokens': 1,
          },
        ),
      ]);

      final received = await usages(
        converse(
          anthropic,
          clock: () => now,
          tools: [
            tool(
              'slow',
              run: (_) async {
                now = noon.add(const Duration(minutes: 2));
                return {};
              },
            ),
          ],
        ),
      );

      expect(
        [for (final event in received) event.usage.cacheExpiresAt],
        [
          for (final minutes in [5, 5, 7, 7])
            noon.add(Duration(minutes: minutes)),
        ],
      );
    });

    test('le rang repart de zéro à chaque message', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([text('Bonjour.')]),
      ]);
      final conversation = converse(anthropic);

      final first = await usages(conversation);
      final second = await usages(conversation);

      expect(first.map((event) => event.requestIndex).toSet(), {0});
      expect(second.map((event) => event.requestIndex).toSet(), {0});
    });

    test('une requête refusée puis retentée ne compte qu\'une fois', () async {
      final anthropic = FakeAnthropic([
        (_) => apiError(529, 'overloaded_error', 'Overloaded'),
        (_) => reply([text('Bonjour.')]),
      ]);

      List<AssistantUsageUpdated> received;
      try {
        received = await usages(converse(anthropic));
      } on AssistantFailure {
        // Without a retry, nothing was consumed.
        received = [];
      }

      final answered = anthropic.requests.length - 1;
      expect(received, hasLength(2 * answered));
      expect(received.map((event) => event.requestIndex).toSet(), {
        if (answered > 0) 0,
      });
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('ce qui a été consommé avant un échec est annoncé', () async {
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('read')], stopReason: 'tool_use'),
        (_) => apiError(400, 'invalid_request_error', 'oops'),
      ]);
      final received = <AssistantEvent>[];

      await expectLater(
        converse(
          anthropic,
          tools: [tool('read')],
        ).send('Lis', apiKey: 'k', confirm: agree).forEach(received.add),
        throwsA(isA<AssistantFailure>()),
      );

      expect(
        received.whereType<AssistantUsageUpdated>().map(
          (event) => event.usage.isComplete,
        ),
        [false, true],
      );
    });
  });

  group('arrêt', () {
    test('se désabonner pendant que la réponse s\'écrit garde l\'entrée déjà '
        'comptée, et ignore la suite', () async {
      final answer = StreamController<List<int>>();
      addTearDown(answer.close);
      final anthropic = FakeAnthropic([
        (_) => http.StreamedResponse(
          answer.stream,
          200,
          headers: {'content-type': 'text/event-stream'},
        ),
      ]);
      answer.add(
        utf8.encode(
          'event: message_start\n'
          'data: {"type":"message_start","message":{"id":"m","type":"message",'
          '"role":"assistant","model":"claude-opus-5-5","content":[],'
          '"stop_reason":null,"stop_sequence":null,'
          '"usage":{"input_tokens":10,"output_tokens":1}}}\n\n',
        ),
      );
      final received = <AssistantUsageUpdated>[];
      final started = Completer<void>();

      final subscription = converse(anthropic)
          .send('Vas-y', apiKey: 'k', confirm: agree)
          .listen((event) {
            if (event is! AssistantUsageUpdated) return;
            received.add(event);
            started.complete();
          });
      await started.future;
      await subscription.cancel();
      answer.add(
        utf8.encode(
          'event: message_delta\n'
          'data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},'
          '"usage":{"output_tokens":5}}\n\n',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final usage = received.single.usage;
      expect(usage.isComplete, isFalse);
      expect(usage.tokens.inputTokens, 10);
    });

    test('se désabonner arrête la réponse : le modèle n\'est plus '
        'appelé', () async {
      final toolStarted = Completer<void>();
      final toolMayEnd = Completer<void>();
      final anthropic = FakeAnthropic([
        (_) => reply([toolUse('slow')], stopReason: 'tool_use'),
        (_) => reply([text('Fait.')]),
      ]);
      final conversation = converse(
        anthropic,
        tools: [
          tool(
            'slow',
            run: (_) async {
              toolStarted.complete();
              await toolMayEnd.future;
              return {};
            },
          ),
        ],
      );

      final received = <AssistantEvent>[];
      final subscription = conversation
          .send('Vas-y', apiKey: 'k', confirm: agree)
          .listen(received.add);
      await toolStarted.future;
      await subscription.cancel();
      toolMayEnd.complete();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(anthropic.requests, hasLength(1));
      expect(received.whereType<AssistantToolFinished>(), isEmpty);
      expect(anthropic.closedClientCount, 1);
    });
  });
}

final class _UnreachableClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      throw http.ClientException('Connection refused', request.url);
}

final class _BrokenClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      throw StateError('client cassé');
}
