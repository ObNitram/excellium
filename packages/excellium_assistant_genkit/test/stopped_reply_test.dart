import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_assistant_genkit/excellium_assistant_genkit.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'fake_anthropic.dart';

/// What becomes of a reply the user stops.
void main() {
  Future<bool> agree(AssistantTool tool, ToolConfirmation confirmation) async =>
      true;

  AssistantTool tool(
    Future<Map<String, Object?>> Function(ToolInput input) run,
  ) => AssistantTool(
    name: 'slow',
    description: 'Slow.',
    inputSchema: ToolSchema.object(),
    activityLabel: 'Outil lent',
    run: run,
  );

  AssistantConversation converse(
    http.Client Function() createHttpClient, {
    List<AssistantTool> tools = const [],
  }) {
    final engine = GenkitAnthropicAssistantEngine(
      createHttpClient: createHttpClient,
    );
    return engine.startConversation(
      model: engine.models.first,
      instructions: 'You are the assistant.',
      tools: tools,
    );
  }

  Future<void> say(AssistantConversation conversation, String message) =>
      conversation.send(message, apiKey: 'k', confirm: agree).drain<void>();

  /// Lets what was started run to its end.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  group('requête en cours', () {
    late _TalkativeServer server;

    setUp(() async => server = await _TalkativeServer.start());
    tearDown(() => server.close());

    Iterable<String> textsOf(List<Object> received) =>
        received.whereType<AssistantTextDelta>().map((event) => event.text);

    /// Sends a message, stops the reply once [isTime] completes, and tells what
    /// was received.
    Future<List<Object>> stopWhen(
      AssistantConversation conversation,
      Future<void> Function(List<Object> received) isTime,
    ) async {
      final received = <Object>[];
      final subscription = conversation
          .send('Vas-y', apiKey: 'k', confirm: agree)
          .listen(received.add, onError: received.add);
      await isTime(received);
      await subscription.cancel();
      return received;
    }

    test('pendant que le texte s\'écrit, la connexion est coupée '
        'aussitôt', () async {
      final conversation = converse(server.createClient);

      final received = await stopWhen(conversation, (received) async {
        while (textsOf(received).isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
      final countWhenStopped = received.length;

      await server.clientHasLeft.timeout(const Duration(seconds: 2));
      await settle();
      expect(received.whereType<AssistantFailure>(), isEmpty);
      expect(received, hasLength(countWhenStopped));
      expect(server.requestCount, 1);
    });

    test('même si le modèle se tait, par exemple pendant qu\'il '
        'réfléchit', () async {
      server.behavior = _Behavior.silentAfterTheStart;
      final conversation = converse(server.createClient);

      final received = await stopWhen(conversation, (_) => server.hasAnswered);

      await server.clientHasLeft.timeout(const Duration(seconds: 2));
      await settle();
      expect(textsOf(received), isEmpty);
      expect(received.whereType<AssistantFailure>(), isEmpty);
    });

    test('même si la réponse n\'a pas commencé, et sans nouvel '
        'essai', () async {
      server.behavior = _Behavior.neverAnswers;
      final conversation = converse(server.createClient);

      final received = await stopWhen(conversation, (_) => server.hasBeenAsked);

      await server.clientHasLeft.timeout(const Duration(seconds: 2));
      await settle();
      expect(textsOf(received), isEmpty);
      expect(received.whereType<AssistantFailure>(), isEmpty);
      expect(server.requestCount, 1);
    });

    test('le client est fermé, et la mémoire reste celle d\'avant le '
        'message', () async {
      final conversation = converse(server.createClient);
      final memoryBefore = conversation.memory;

      await stopWhen(conversation, (_) => server.hasAnswered);
      await server.clientHasLeft.timeout(const Duration(seconds: 2));
      await settle();

      expect(server.closedClientCount, 1);
      expect(conversation.memory, memoryBefore);
    });

    test('une réponse qu\'on n\'arrête pas va à son terme', () async {
      server.behavior = _Behavior.answersAndEnds;
      final conversation = converse(server.createClient);

      final events = await conversation
          .send('Vas-y', apiKey: 'k', confirm: agree)
          .toList();

      expect(textsOf(events), ['Bonjour.']);
      expect(conversation.memory, contains('Bonjour.'));
    });
  });

  group('mémoire', () {
    late Completer<void> toolStarted;
    late Completer<void> toolMayEnd;
    late int toolCallCount;

    setUp(() {
      toolStarted = Completer();
      toolMayEnd = Completer();
      toolCallCount = 0;
    });

    /// The tool call number [callToHold] lasts until [toolMayEnd].
    List<AssistantTool> slowTool({int callToHold = 1}) => [
      tool((_) async {
        if (++toolCallCount == callToHold) {
          toolStarted.complete();
          await toolMayEnd.future;
        }
        return {'done': toolCallCount};
      }),
    ];

    http.StreamedResponse callsTool(SentRequest request) =>
        reply([toolUse('slow')], stopReason: 'tool_use');

    http.StreamedResponse Function(SentRequest request) answers(String words) =>
        (_) => reply([text(words)]);

    Future<void> stopDuringTheTool(AssistantConversation conversation) async {
      final subscription = conversation
          .send('Arrêtée', apiKey: 'k', confirm: agree)
          .listen((_) {});
      await toolStarted.future;
      await subscription.cancel();
    }

    for (final callToHold in [1, 2]) {
      test('arrêtée pendant son outil n° $callToHold, une réponse est oubliée, '
          'même une fois l\'outil terminé', () async {
        final anthropic = FakeAnthropic([
          answers('Bonjour.'),
          callsTool,
          callsTool,
          answers('Trop tard.'),
        ]);
        final conversation = converse(
          anthropic.createClient,
          tools: slowTool(callToHold: callToHold),
        );
        await say(conversation, 'Première');
        final memoryBefore = conversation.memory;

        await stopDuringTheTool(conversation);
        expect(conversation.memory, memoryBefore);
        toolMayEnd.complete();
        await settle();

        expect(conversation.memory, memoryBefore);
        expect(anthropic.requests, hasLength(1 + callToHold));
      });
    }

    test('arrêter la toute première réponse laisse la conversation '
        'vierge', () async {
      final conversation = converse(
        FakeAnthropic([callsTool, answers('Trop tard.')]).createClient,
        tools: slowTool(),
      );

      await stopDuringTheTool(conversation);
      toolMayEnd.complete();
      await settle();

      expect(conversation.memory, '[]');
    });

    test('le message suivant part sans rien de la réponse arrêtée', () async {
      final anthropic = FakeAnthropic([
        answers('Bonjour.'),
        callsTool,
        answers('Suite.'),
      ]);
      final conversation = converse(anthropic.createClient, tools: slowTool());
      await say(conversation, 'Première');
      await stopDuringTheTool(conversation);
      toolMayEnd.complete();
      await settle();

      await say(conversation, 'Suivante');

      final messages = jsonEncode(anthropic.requests.last.messages);
      expect(messages, contains('Première'));
      expect(messages, contains('Suivante'));
      expect(messages, isNot(contains('Arrêtée')));
      expect(messages, isNot(contains('tool_use')));
    });

    test('un échange terminé avant que l\'outil de la réponse arrêtée ne rende '
        'la main n\'est pas oublié', () async {
      final anthropic = FakeAnthropic([
        answers('Bonjour.'),
        callsTool,
        answers('Deuxième réponse.'),
        answers('Troisième réponse.'),
      ]);
      final conversation = converse(anthropic.createClient, tools: slowTool());
      await say(conversation, 'Première');
      await stopDuringTheTool(conversation);

      await say(conversation, 'Deuxième');
      final memoryAfterTheSecond = conversation.memory;
      toolMayEnd.complete();
      await settle();

      expect(memoryAfterTheSecond, contains('Deuxième réponse.'));
      expect(conversation.memory, memoryAfterTheSecond);
      await say(conversation, 'Troisième');
      expect(
        jsonEncode(anthropic.requests.last.messages),
        contains('Deuxième réponse.'),
      );
    });

    test('un échange terminé reste en mémoire, même si l\'on se désabonne '
        'aussitôt après', () async {
      final conversation = converse(
        FakeAnthropic([answers('Bonjour.')]).createClient,
      );

      final ended = Completer<void>();
      final subscription = conversation
          .send('Première', apiKey: 'k', confirm: agree)
          .listen((_) {}, onDone: ended.complete);
      await ended.future;
      await subscription.cancel();
      await settle();

      expect(conversation.memory, contains('Bonjour.'));
    });

    test('un échec, lui, laisse ce qui était acquis, même lu par un « await '
        'for » qui se désabonne à l\'erreur', () async {
      toolMayEnd.complete();
      final conversation = converse(
        FakeAnthropic([
          callsTool,
          (_) => apiError(400, 'invalid_request_error', 'oops'),
        ]).createClient,
        tools: slowTool(),
      );

      try {
        await for (final _ in conversation.send(
          'Première',
          apiKey: 'k',
          confirm: agree,
        )) {}
        fail('La réponse aurait dû échouer.');
      } on AssistantFailure {
        await settle();
      }

      expect(conversation.memory, contains('Première'));
      expect(conversation.memory, contains('toolResponse'));
    });
  });
}

enum _Behavior {
  keepsWriting,
  silentAfterTheStart,
  neverAnswers,
  answersAndEnds,
}

/// A real server in place of Anthropic: only a real connection tells whether
/// the application hung up.
final class _TalkativeServer {
  _TalkativeServer._(this._server);

  static Future<_TalkativeServer> start() async {
    final server = _TalkativeServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    server._server.listen(server._answer);
    return server;
  }

  final HttpServer _server;
  _Behavior behavior = _Behavior.keepsWriting;
  int requestCount = 0;
  int closedClientCount = 0;

  final _asked = Completer<void>();
  final _answered = Completer<void>();
  final _left = Completer<void>();

  Future<void> get hasBeenAsked => _asked.future;
  Future<void> get hasAnswered => _answered.future;
  Future<void> get clientHasLeft => _left.future;

  http.Client createClient() =>
      _LocalClient(_server.port, onClose: () => closedClientCount++);

  Future<void> close() => _server.close(force: true);

  static String _event(Map<String, Object?> data) =>
      'event: ${data['type']}\ndata: ${jsonEncode(data)}\n\n';

  static final _start =
      _event({
        'type': 'message_start',
        'message': {
          'id': 'msg_1',
          'type': 'message',
          'role': 'assistant',
          'model': 'claude-opus-5-5',
          'content': <Object?>[],
          'stop_reason': null,
          'stop_sequence': null,
          'usage': {'input_tokens': 10, 'output_tokens': 1},
        },
      }) +
      _event({
        'type': 'content_block_start',
        'index': 0,
        'content_block': {'type': 'text', 'text': ''},
      });

  static final _piece = _event({
    'type': 'content_block_delta',
    'index': 0,
    'delta': {'type': 'text_delta', 'text': 'Bonjour.'},
  });

  static final _end =
      _event({'type': 'content_block_stop', 'index': 0}) +
      _event({
        'type': 'message_delta',
        'delta': {'stop_reason': 'end_turn', 'stop_sequence': null},
        'usage': {'output_tokens': 5},
      }) +
      _event({'type': 'message_stop'});

  Future<void> _answer(HttpRequest request) async {
    requestCount++;
    await request.drain<void>();
    final socket = await request.response.detachSocket(writeHeaders: false);
    void leave() {
      if (!_left.isCompleted) _left.complete();
    }

    socket.listen((_) {}, onDone: leave, onError: (Object _) => leave());
    socket.done.ignore();
    if (!_asked.isCompleted) _asked.complete();
    if (behavior == _Behavior.neverAnswers) return;

    socket
      ..write(
        'HTTP/1.1 200 OK\r\n'
        'content-type: text/event-stream\r\n'
        'connection: close\r\n\r\n',
      )
      ..write(_start);
    await socket.flush();
    if (!_answered.isCompleted) _answered.complete();
    switch (behavior) {
      case _Behavior.silentAfterTheStart || _Behavior.neverAnswers:
        return;
      case _Behavior.answersAndEnds:
        socket
          ..write(_piece)
          ..write(_end);
        await socket.close();
      case _Behavior.keepsWriting:
        Timer.periodic(const Duration(milliseconds: 10), (timer) {
          _left.isCompleted ? timer.cancel() : socket.write(_piece);
        });
    }
  }
}

/// Sends to the local server what is meant for Anthropic.
final class _LocalClient extends http.BaseClient {
  _LocalClient(this._port, {required this.onClose});

  final int _port;
  final void Function() onClose;
  final _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => _inner.send(
    http.AbortableRequest(
        request.method,
        Uri.parse('http://127.0.0.1:$_port${request.url.path}'),
        abortTrigger: request is http.Abortable ? request.abortTrigger : null,
      )
      ..headers.addAll(request.headers)
      ..bodyBytes = (request as http.Request).bodyBytes,
  );

  @override
  void close() {
    onClose();
    _inner.close();
  }
}
