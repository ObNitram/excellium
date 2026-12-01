import 'dart:async';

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
  }) {
    final engine = GenkitAnthropicAssistantEngine(
      runsInBrowser: runsInBrowser,
      createHttpClient: anthropic.createClient,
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
      expect(request.body['system'], 'You are the assistant.');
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
      expect(body['max_tokens'], greaterThanOrEqualTo(16000));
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
      expect(anthropic.requests.last.body['system'], 'You are the assistant.');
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

  group('arrêt', () {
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
