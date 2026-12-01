import 'dart:convert';

import 'package:excellium_assistant_genkit/src/prompt_caching_client.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  final messages = Uri.parse('https://api.anthropic.com/v1/messages');

  /// What actually leaves when [request] is sent.
  Future<http.Request> sent(http.Request request) async {
    final recorder = _Recorder();
    await PromptCachingClient(recorder).send(request);
    return recorder.sent.single as http.Request;
  }

  Future<Map<String, Object?>> sentBody(Map<String, Object?> body) async =>
      jsonDecode(
        (await sent(http.Request('POST', messages)..body = jsonEncode(body)))
            .body,
      ) as Map<String, Object?>;

  test('ajoute un point de cache aux consignes et à la requête, sans toucher '
      'au reste', () async {
    final body = {
      'model': 'claude-opus-5-5',
      'messages': [
        {
          'role': 'user',
          'content': [
            {'type': 'text', 'text': 'Où en est l\'été ? 🌞'},
          ],
        },
      ],
      'max_tokens': 64000,
      'system': 'Réponds en français.',
      'tools': [
        {'name': 'read', 'input_schema': <String, Object?>{}},
      ],
      'stream': true,
    };

    expect(await sentBody(body), {
      ...body,
      'system': [
        {
          'type': 'text',
          'text': 'Réponds en français.',
          'cache_control': {'type': 'ephemeral'},
        },
      ],
      'cache_control': {'type': 'ephemeral'},
    });
  });

  test('sans consignes, seule la requête reçoit un point de cache', () async {
    final body = await sentBody({'messages': <Object?>[]});

    expect(body.containsKey('system'), isFalse);
    expect(body['cache_control'], {'type': 'ephemeral'});
  });

  test(
    'des consignes déjà découpées en blocs restent telles quelles',
    () async {
      const blocks = [
        {'type': 'text', 'text': 'A'},
        {'type': 'text', 'text': 'B'},
      ];

      expect((await sentBody({'system': blocks}))['system'], blocks);
    },
  );

  test('une requête déjà complétée, envoyée une seconde fois, ne change '
      'plus', () async {
    final once = await sentBody({'system': 'A', 'messages': <Object?>[]});

    expect(await sentBody(once), once);
  });

  test('transmet la requête elle-même, avec ses en-têtes : une copie perdrait '
      'ce qui lui est attaché', () async {
    final request = http.Request('POST', messages)
      ..headers['content-type'] = 'application/json'
      ..headers['x-api-key'] = 'clef'
      ..body = '{"system":"A"}';
    final headersBefore = Map.of(request.headers);

    final left = await sent(request);

    expect(left, same(request));
    expect(left.headers, headersBefore);
    expect(left.contentLength, left.bodyBytes.length);
  });

  for (final (method, path) in [
    ('GET', '/v1/models'),
    ('POST', '/v1/messages/count_tokens'),
  ]) {
    test('laisse passer $method $path sans y toucher', () async {
      final request = http.Request(method, messages.replace(path: path))
        ..body = '{"system":"A"}';

      expect((await sent(request)).body, '{"system":"A"}');
    });
  }

  test('ferme le client qu\'il enveloppe', () {
    final recorder = _Recorder();

    PromptCachingClient(recorder).close();

    expect(recorder.isClosed, isTrue);
  });
}

final class _Recorder extends http.BaseClient {
  final List<http.BaseRequest> sent = [];
  bool isClosed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sent.add(request);
    return http.StreamedResponse(const Stream.empty(), 200);
  }

  @override
  void close() => isClosed = true;
}
