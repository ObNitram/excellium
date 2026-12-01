import 'dart:async';
import 'dart:convert';

import 'package:excellium_assistant/excellium_assistant.dart';
import 'package:excellium_assistant_genkit/src/usage_metering_client.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  final noon = DateTime(2026, 12, 1, 12);
  final messages = Uri.parse('https://api.anthropic.com/v1/messages');

  late List<AssistantUsageUpdated> received;
  late DateTime now;

  setUp(() {
    received = [];
    now = noon;
  });

  UsageMeteringClient metering(http.Client inner) =>
      UsageMeteringClient(inner, onUsage: received.add, clock: () => now);

  http.Request request([String path = '/v1/messages']) =>
      http.Request('POST', messages.replace(path: path));

  String event(Map<String, Object?> data) =>
      'event: ${data['type']}\ndata: ${jsonEncode(data)}\n\n';

  String start(Map<String, Object?> usage) => event({
    'type': 'message_start',
    'message': {'usage': usage},
  });

  String end(Map<String, Object?> usage) =>
      event({'type': 'message_delta', 'usage': usage});

  String delta(String text) => event({
    'type': 'content_block_delta',
    'delta': {'type': 'text_delta', 'text': text},
  });

  /// Sends one request, answered by [answer] in pieces of [pieceLength] bytes,
  /// and returns what the caller reads of it.
  Future<String> exchange(
    String answer, {
    int? pieceLength,
    int status = 200,
    String path = '/v1/messages',
  }) async {
    final bytes = utf8.encode(answer);
    final length = pieceLength ?? bytes.length;
    final client = metering(
      _Answering(
        () => http.StreamedResponse(
          Stream.fromIterable([
            for (var at = 0; at < bytes.length; at += length)
              bytes.sublist(
                at,
                at + length < bytes.length ? at + length : bytes.length,
              ),
          ]),
          status,
        ),
      ),
    );
    final response = await client.send(request(path));
    return response.stream.bytesToString();
  }

  const counted = AssistantTokenUsage(
    uncachedInputTokens: 3,
    cacheWriteTokens: 800,
    cacheReadTokens: 7000,
    outputTokens: 60,
    thinkingTokens: 25,
  );
  final answer = [
    start({
      'input_tokens': 3,
      'cache_creation_input_tokens': 800,
      'cache_read_input_tokens': 7000,
      'output_tokens': 1,
    }),
    delta('Déjà « été » 🌞, avec "usage" dans le texte'),
    end({
      'output_tokens': 60,
      'output_tokens_details': {'thinking_tokens': 25},
    }),
  ].join();

  test('annonce l\'entrée dès le début, puis la sortie à la fin', () async {
    await exchange(answer);

    expect(received.map((event) => event.requestIndex), [0, 0]);
    expect(received.map((event) => event.usage.isComplete), [false, true]);
    expect(received.first.usage.tokens.inputTokens, 7803);
    expect(received.first.usage.tokens.outputTokens, 1);
    expect(received.last.usage.tokens, counted);
  });

  for (final pieceLength in [1, 2, 3, 7, 64]) {
    test('compte de même quand la réponse arrive par morceaux de $pieceLength '
        'octets, et la rend intacte', () async {
      expect(await exchange(answer, pieceLength: pieceLength), answer);

      expect(received, hasLength(2));
      expect(received.last.usage.tokens, counted);
    });
  }

  test('un dernier événement qui répète l\'entrée ne la compte pas deux '
      'fois', () async {
    await exchange(
      start({'input_tokens': 3, 'cache_read_input_tokens': 7000}) +
          end({
            'input_tokens': 3,
            'cache_read_input_tokens': 7000,
            'output_tokens': 60,
          }),
    );

    expect(received.last.usage.tokens.inputTokens, 7003);
  });

  test('un compte absent ou nul du dernier événement garde celui du '
      'premier', () async {
    await exchange(
      start({'input_tokens': 3, 'cache_read_input_tokens': 7000}) +
          end({'cache_read_input_tokens': null, 'output_tokens': 60}),
    );

    expect(received.last.usage.tokens.cacheReadTokens, 7000);
    expect(received.last.usage.tokens.uncachedInputTokens, 3);
  });

  test('sans détail de la sortie, la réflexion reste inconnue plutôt que '
      'nulle', () async {
    await exchange(start({'input_tokens': 3}) + end({'output_tokens': 60}));

    expect(received.last.usage.tokens.thinkingTokens, isNull);
  });

  test('une réponse coupée avant sa fin reste incomplète', () async {
    await exchange(start({'input_tokens': 3}) + delta('Je commence'));

    expect(received.single.usage.isComplete, isFalse);
  });

  test('ce qui est illisible est ignoré, sans rien changer à la '
      'réponse', () async {
    final strange = [
      'data: {"usage": pas du JSON\n\n',
      'data: {"type":"message_start","usage":"?"}\n\n',
      'data: {"type":"message_start","message":{"usage":[1]}}\n\n',
      ': "usage"\n\n',
      start({'input_tokens': 'trois', 'output_tokens': 1.5}),
      end({'output_tokens': 60}),
    ].join();

    expect(await exchange(strange), strange);
    expect(
      received.last.usage.tokens,
      const AssistantTokenUsage(outputTokens: 60),
    );
  });

  test('des octets qui ne sont pas de l\'UTF-8 passent tels quels', () async {
    const bytes = [0xff, 0xfe, 0x0a];
    final client = metering(
      _Answering(() => http.StreamedResponse(Stream.value(bytes), 200)),
    );

    final response = await client.send(request());

    expect(await response.stream.toBytes(), bytes);
    expect(received, isEmpty);
  });

  test('numérote les requêtes répondues, sans compter celles qui sont '
      'refusées', () async {
    final answers = [
      (200, answer),
      (529, '{"error":{}}'),
      (200, answer),
    ].iterator;
    final client = metering(
      _Answering(() {
        answers.moveNext();
        final (status, body) = answers.current;
        return http.StreamedResponse(Stream.value(utf8.encode(body)), status);
      }),
    );

    for (var sent = 0; sent < 3; sent++) {
      await (await client.send(request())).stream.drain<void>();
    }

    expect(received.map((event) => event.requestIndex), [0, 0, 1, 1]);
  });

  test('ne lit que les réponses de l\'API Messages', () async {
    expect(await exchange(answer, path: '/v1/models'), answer);

    expect(received, isEmpty);
  });

  test('garde ce que la réponse a d\'autre que son contenu', () async {
    final sent = request();
    final client = metering(
      _Answering(
        () => http.StreamedResponse(
          const Stream.empty(),
          200,
          contentLength: 0,
          request: sent,
          headers: {'request-id': 'req_1'},
          isRedirect: true,
          persistentConnection: false,
          reasonPhrase: 'OK',
        ),
      ),
    );

    final response = await client.send(sent);

    expect(response.contentLength, 0);
    expect(response.request, same(sent));
    expect(response.headers, {'request-id': 'req_1'});
    expect(response.isRedirect, isTrue);
    expect(response.persistentConnection, isFalse);
    expect(response.reasonPhrase, 'OK');
  });

  test('se désabonner de la réponse la coupe aussitôt, même si rien '
      'n\'arrive', () async {
    var isCancelled = false;
    final silent = StreamController<List<int>>(
      onCancel: () => isCancelled = true,
    );
    final client = metering(
      _Answering(() => http.StreamedResponse(silent.stream, 200)),
    );

    final response = await client.send(request());
    await response.stream.listen((_) {}).cancel();

    expect(isCancelled, isTrue);
  });

  test('ferme le client qu\'il enveloppe', () {
    final inner = _Answering(
      () => http.StreamedResponse(const Stream.empty(), 200),
    );

    metering(inner).close();

    expect(inner.isClosed, isTrue);
  });

  group('échéance du cache', () {
    test('cinq minutes après l\'envoi : le temps de la réponse en fait '
        'partie', () async {
      final client = metering(
        _Answering(() {
          now = noon.add(const Duration(minutes: 2));
          return http.StreamedResponse(Stream.value(utf8.encode(answer)), 200);
        }),
      );

      await (await client.send(request())).stream.drain<void>();

      expect(received.map((event) => event.usage.cacheExpiresAt).toSet(), {
        noon.add(const Duration(minutes: 5)),
      });
    });

    for (final (what, usage) in [
      ('écrit', {'cache_creation_input_tokens': 800}),
      ('lit', {'cache_read_input_tokens': 800}),
    ]) {
      test('connue dès que la requête $what dans le cache', () async {
        await exchange(start(usage));

        expect(received.single.usage.cacheExpiresAt, isNotNull);
      });
    }

    test('aucune quand la requête n\'a rien mis ni trouvé en cache', () async {
      await exchange(
        start({
          'input_tokens': 300,
          'cache_creation_input_tokens': 0,
          'cache_read_input_tokens': 0,
        }),
      );

      expect(received.single.usage.cacheExpiresAt, isNull);
    });
  });
}

final class _Answering extends http.BaseClient {
  _Answering(this._answer);

  final http.StreamedResponse Function() _answer;
  bool isClosed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      _answer();

  @override
  void close() => isClosed = true;
}
