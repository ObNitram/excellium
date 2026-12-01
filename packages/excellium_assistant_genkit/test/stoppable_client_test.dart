import 'dart:async';

import 'package:excellium_assistant_genkit/src/stoppable_client.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  final url = Uri.parse('https://api.anthropic.com/v1/messages');

  test(
    'transmet la requête telle quelle, avec de quoi l\'interrompre',
    () async {
      final stop = Completer<void>();
      final recorder = _Recorder();
      final request = http.Request('POST', url)
        ..headers['content-type'] = 'application/json'
        ..headers['x-api-key'] = 'clef'
        ..body = '{"texte":"été 🌞"}'
        ..followRedirects = false
        ..maxRedirects = 2
        ..persistentConnection = false;

      await StoppableClient(recorder, stopped: stop.future).send(request);

      final sent = recorder.sent.single as http.AbortableRequest;
      expect(sent.method, 'POST');
      expect(sent.url, url);
      expect(sent.headers, request.headers);
      expect(sent.bodyBytes, request.bodyBytes);
      expect(sent.followRedirects, isFalse);
      expect(sent.maxRedirects, 2);
      expect(sent.persistentConnection, isFalse);
      expect(sent.abortTrigger, same(stop.future));
    },
  );

  test('laisse passer une requête qu\'elle ne sait pas copier', () async {
    final recorder = _Recorder();
    final request = http.StreamedRequest('POST', url);

    await StoppableClient(
      recorder,
      stopped: Completer<void>().future,
    ).send(request);

    expect(recorder.sent.single, same(request));
  });

  test('ferme le client qu\'elle enveloppe', () {
    final recorder = _Recorder();

    StoppableClient(recorder, stopped: Completer<void>().future).close();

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
